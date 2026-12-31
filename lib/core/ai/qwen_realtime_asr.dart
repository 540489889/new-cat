import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../config/api_config.dart';
import '../http/api_client.dart';

/// 阿里云百炼 Qwen-Audio-ASR-Streaming 实时语音识别（WebSocket 直连）。
///
/// 协议（与 Flutter SDK 文档同源）：
/// - 地址：`wss://dashscope.aliyuncs.com/api-ws/v1/inference`（北京地域）
/// - 鉴权：建连请求头 `Authorization: Bearer <API Key>`，
///   Key 由后端 `POST /app/common/bailian/tempApiKey` 下发临时 Key（更安全）
/// - 流程：`run-task` → 收到 `task-started` → 持续发送 16kHz/16bit/单声道 PCM
///   二进制帧 → `finish-task` → 收到 `task-finished`
/// - 结果：`result-generated` 中 `payload.output.sentence.text` 为识别文本，
///   `sentence_end=true` 为该句最终结果，`heartbeat=true` 心跳包跳过
///
/// 使用 [record] 采集 PCM 流，不依赖原生语音 SDK 包。
class QwenRealtimeAsr {
  QwenRealtimeAsr({
    required this.onPartial,
    required this.onFinal,
    this.onError,
    this.model = ApiConfig.dashscopeAsrModel,
    this.sampleRate = 16000,
  });

  /// 当前句的中间识别结果（会被后续结果覆盖）
  final void Function(String text) onPartial;

  /// 当前句的最终识别结果（sentence_end=true）
  final void Function(String text) onFinal;

  /// 错误提示（网络/鉴权/录音等）
  final void Function(String message)? onError;

  /// 模型名
  final String model;

  /// 采样率（默认 16000，需与录音参数一致）
  final int sampleRate;

  AudioRecorder? _recorder;
  WebSocket? _ws;
  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<dynamic>? _wsSub;
  String _taskId = '';
  bool _started = false;
  bool _closed = false;

  Completer<void>? _startedCompleter;
  Completer<void>? _finishedCompleter;

  final BytesBuilder _audioBuf = BytesBuilder(copy: false);
  final List<String> _finalSentences = [];
  String _partialText = '';

  // 调试统计
  int _receivedAudioBytes = 0;
  int _sentAudioBytes = 0;
  int _sentFrames = 0;

  /// 每次发送的音频块大小：100ms 的 16bit PCM（16000Hz × 2 字节 × 0.1s = 3200B）
  int get _chunkBytes => (sampleRate * 2 / 10).round();

  /// 本次会话已确认的完整识别文本
  String get transcript => _finalSentences.join();

  /// 获取临时 Key 失败时的错误文案
  String? _keyError;

  /// 获取百炼临时 API Key：优先后端下发 `POST /app/common/bailian/tempApiKey`，
  /// 失败时回退 ApiConfig.dashscopeApiKey（仅本地调试兜底）。
  Future<String> _resolveApiKey() async {
    _keyError = null;
    try {
      final res = await ApiClient.instance.post(
        '/app/common/bailian/tempApiKey',
        body: const <String, dynamic>{},
      );
      debugPrint(
        '[QwenAsr] /app/common/bailian/tempApiKey isSuccess=${res.isSuccess} '
        'msg=${res.message} data=${res.data}',
      );
      if (res.isSuccess) {
        final key = _extractApiKey(res.data);
        if (key.isNotEmpty) return key;
      } else if (res.message.trim().isNotEmpty) {
        _keyError = res.message.trim();
      }
    } catch (e) {
      debugPrint('[QwenAsr] fetch tempApiKey error: $e');
    }
    return ApiConfig.dashscopeApiKey.trim();
  }

  /// 兼容 data 为字符串或对象（apiKey / key / tempApiKey / token 等字段）
  static String _extractApiKey(dynamic data) {
    if (data is String) return data.trim();
    if (data is Map) {
      for (final k in const [
        'apiKey',
        'apikey',
        'tempApiKey',
        'key',
        'token',
        'api_key',
      ]) {
        final v = data[k];
        if (v == null) continue;
        final s = v.toString().trim();
        if (s.isNotEmpty) return s;
      }
      final inner = data['data'];
      if (inner != null) return _extractApiKey(inner);
    }
    return '';
  }

  /// 启动识别：申请麦克风权限 → 建连 → run-task → 等 task-started → 开始采集
  ///
  /// 成功返回 true；失败返回 false（已通过 [onError] 提示原因）。
  Future<bool> start() async {
    if (_ws != null) return true;
    final apiKey = await _resolveApiKey();
    if (apiKey.isEmpty) {
      onError?.call(_keyError ?? '获取语音识别凭证失败，请稍后重试');
      return false;
    }
    final perm = await Permission.microphone.request();
    if (!perm.isGranted) {
      onError?.call('需要麦克风权限才能使用语音输入');
      return false;
    }
    _closed = false;
    _started = false;
    _finalSentences.clear();
    _partialText = '';
    _audioBuf.clear();
    _taskId = _genTaskId();

    try {
      final ws = await WebSocket.connect(
        ApiConfig.dashscopeAsrWsUrl,
        headers: {
          'Authorization': 'Bearer $apiKey',
          'user-agent': 'jolipaw-flutter',
        },
      ).timeout(const Duration(seconds: 10));
      _ws = ws;
      _startedCompleter = Completer<void>();
      _finishedCompleter = Completer<void>();
      debugPrint(
        '[QwenAsr] ws connected, keyLen=${apiKey.length} model=$model',
      );
      _wsSub = ws.listen(
        _onMessage,
        onError: (Object e) {
          if (!_closed) _emitError('语音识别连接异常：$e');
        },
        onDone: _onWsDone,
        cancelOnError: false,
      );

      // 任务参数：音频格式 pcm + 采样率；3.1 默认返回中间结果，4 需显式开启
      final params = <String, dynamic>{
        'format': 'pcm',
        'sample_rate': sampleRate,
        'language_hints': <String>['zh'],
      };
      // vad_model 仅 4-asr-streaming / 3.1-asr-flash-streaming 支持；手机为近场输入
      if (model.contains('4-asr') || model.contains('3.1')) {
        params['vad_model'] = 'near_meeting_16k';
      }
      if (model.contains('4-asr')) {
        params['intermediate_result_enabled'] = true;
      }
      ws.add(
        jsonEncode({
          'header': {
            'action': 'run-task',
            'task_id': _taskId,
            'streaming': 'duplex',
          },
          'payload': {
            'task_group': 'audio',
            'task': 'asr',
            'function': 'recognition',
            'model': model,
            'parameters': params,
            'input': {},
          },
        }),
      );

      // 等 task-started 后才能发送音频
      await _startedCompleter!.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw TimeoutException('wait task-started timeout'),
      );
      if (_closed) {
        await dispose();
        return false;
      }

      debugPrint('[QwenAsr] task-started received, starting recorder');
      // 采集 16kHz/16bit/单声道 PCM，累积成 100ms 块后以二进制帧发送
      final recorder = AudioRecorder();
      _recorder = recorder;
      final stream = await recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          streamBufferSize: _chunkBytes,
        ),
      );
      debugPrint('[QwenAsr] recorder stream started');
      _audioSub = stream.listen(
        (chunk) {
          if (_closed || !_started || _ws == null || chunk.isEmpty) return;
          _audioBuf.add(chunk);
          _receivedAudioBytes += chunk.length;
          if (_audioBuf.length >= _chunkBytes) {
            final bytes = _audioBuf.takeBytes();
            _sentAudioBytes += bytes.length;
            _ws?.add(bytes);
            _sentFrames++;
            if (_sentFrames == 1 || _sentFrames % 20 == 0) {
              debugPrint(
                '[QwenAsr] audio sent frames=$_sentFrames '
                'bytes=$_sentAudioBytes lastChunk=${chunk.length}',
              );
            }
          }
        },
        onError: (Object e) {
          debugPrint('[QwenAsr] recorder stream error: $e');
          if (!_closed) _emitError('录音采集异常：$e');
        },
        onDone: () {
          debugPrint(
            '[QwenAsr] recorder stream done closed=$_closed '
            'receivedBytes=$_receivedAudioBytes',
          );
        },
      );
      return true;
    } catch (e) {
      // task-failed 已在 _onMessage 中回调 onError，避免重复提示
      if (e is! _AsrException) {
        if (e is TimeoutException) {
          _emitError('语音识别连接超时，请稍后重试');
        } else {
          _emitError('语音识别启动失败：$e');
        }
      }
      await dispose();
      return false;
    }
  }

  /// 结束录音并等待最终识别结果（task-finished），返回本次完整转写文本
  Future<String> stop() async {
    if (_closed) return transcript;
    _closed = true;
    debugPrint(
      '[QwenAsr] stop called receivedBytes=$_receivedAudioBytes '
      'sentBytes=$_sentAudioBytes frames=$_sentFrames ',
    );
    // 先停采集，避免音频继续发送
    await _audioSub?.cancel();
    _audioSub = null;
    try {
      await _recorder?.stop();
    } catch (e) {
      debugPrint('[QwenAsr] recorder stop failed: $e');
    }
    // 发送缓冲区剩余音频
    if (_audioBuf.isNotEmpty && _started && _ws != null) {
      _ws?.add(_audioBuf.takeBytes());
    }
    final ws = _ws;
    if (ws != null && _started) {
      try {
        ws.add(
          jsonEncode({
            'header': {
              'action': 'finish-task',
              'task_id': _taskId,
              'streaming': 'duplex',
            },
            'payload': {'input': {}},
          }),
        );
        final fin = _finishedCompleter;
        if (fin != null && !fin.isCompleted) {
          try {
            await fin.future.timeout(const Duration(seconds: 5));
          } catch (_) {
            // 等待最终结果超时：直接用已收到的最终句返回
          }
        }
      } catch (e) {
        debugPrint('[QwenAsr] finish-task failed: $e');
      }
    }
    final result = transcript;
    await _teardown();
    return result;
  }

  /// 取消本次识别（不发 finish-task，直接释放）
  Future<void> cancel() async {
    _closed = true;
    await _audioSub?.cancel();
    _audioSub = null;
    try {
      await _recorder?.cancel();
    } catch (_) {}
    await _teardown();
  }

  /// 释放全部资源（连接、录音、订阅）
  Future<void> dispose() => cancel();

  void _onMessage(dynamic data) {
    if (data is! String) {
      debugPrint(
        '[QwenAsr] binary frame from server len=${data is List ? data.length : -1}',
      );
      return; // 忽略二进制帧
    }
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map) return;
      msg = Map<String, dynamic>.from(decoded);
    } catch (_) {
      debugPrint(
        '[QwenAsr] non-JSON message: ${data.length > 200 ? '${data.substring(0, 200)}...' : data}',
      );
      return;
    }
    final header = msg['header'];
    if (header is! Map) return;
    final event = header['event']?.toString() ?? '';
    debugPrint('[QwenAsr] <- event=$event');
    switch (event) {
      case 'task-started':
        _started = true;
        final sc = _startedCompleter;
        if (sc != null && !sc.isCompleted) sc.complete();
      case 'result-generated':
        _handleResult(msg);
      case 'task-finished':
        debugPrint('[QwenAsr] <- task-finished');
        final fc = _finishedCompleter;
        if (fc != null && !fc.isCompleted) fc.complete();
      case 'task-failed':
        final code = header['error_code']?.toString() ?? '';
        final message = header['error_message']?.toString() ?? '';
        debugPrint('[QwenAsr] <- task-failed code=$code message=$message');
        final friendly = _friendlyError(code, message);
        _emitError(friendly);
        final sc = _startedCompleter;
        if (sc != null && !sc.isCompleted) {
          sc.completeError(_AsrException(friendly));
        }
        final fc = _finishedCompleter;
        if (fc != null && !fc.isCompleted) fc.complete();
      default:
        break;
    }
  }

  void _handleResult(Map<String, dynamic> msg) {
    final payload = msg['payload'];
    if (payload is! Map) return;
    final output = payload['output'];
    if (output is! Map) return;
    final sentence = output['sentence'];
    if (sentence is! Map) return;
    if (sentence['heartbeat'] == true) return; // 心跳包跳过
    final text = (sentence['text'] ?? '').toString();
    final ended = sentence['sentence_end'] == true;
    debugPrint(
      '[QwenAsr] <- sentence id=${sentence['sentence_id']} '
      'end=$ended begin=${sentence['sentence_begin']} text="$text"',
    );
    if (text.trim().isEmpty) return;
    if (ended) {
      _partialText = '';
      _finalSentences.add(text);
      onFinal(text);
    } else {
      if (text == _partialText) return;
      _partialText = text;
      onPartial(text);
    }
  }

  void _onWsDone() {
    debugPrint(
      '[QwenAsr] ws closed closed=$_closed started=$_started '
      'finalSentences=${_finalSentences.length}',
    );
    final sc = _startedCompleter;
    if (sc != null && !sc.isCompleted) {
      sc.completeError(const _AsrException('语音识别连接已断开'));
    }
    final fc = _finishedCompleter;
    if (fc != null && !fc.isCompleted) fc.complete();
    if (!_closed) _emitError('语音识别连接已断开');
  }

  void _emitError(String message) {
    if (_closed && message == '语音识别连接已断开') return;
    onError?.call(message);
  }

  Future<void> _teardown() async {
    try {
      await _wsSub?.cancel();
    } catch (_) {}
    _wsSub = null;
    final ws = _ws;
    _ws = null;
    try {
      await ws?.close();
    } catch (_) {}
    final rec = _recorder;
    _recorder = null;
    try {
      await rec?.dispose();
    } catch (_) {}
    _started = false;
    _audioBuf.clear();
  }

  static String _friendlyError(String code, String message) {
    final c = code.toLowerCase();
    if (c.contains('invalidapikey') ||
        c.contains('unauthorized') ||
        message.contains('api key') ||
        message.contains('API key')) {
      return '语音识别鉴权失败，请检查 API Key';
    }
    if (c.contains('throttling') || c.contains('ratequota')) {
      return '语音识别请求过于频繁，请稍后重试';
    }
    if (message.isNotEmpty) return message;
    if (code.isNotEmpty) return '语音识别失败（$code）';
    return '语音识别失败，请稍后重试';
  }

  static String _genTaskId() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }
}

class _AsrException implements Exception {
  final String message;
  const _AsrException(this.message);

  @override
  String toString() => message;
}
