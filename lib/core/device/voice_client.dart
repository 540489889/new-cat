import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

/// 语音对讲连接状态
enum VoiceCallState {
  idle,
  requesting,
  connecting,
  connected,
}

/// WebRTC 单向语音喊话客户端（对齐《JoliPaw 家庭设备接口前端对接文档》3.5）。
///
/// 协议与参考项目 aipet-debug-app 的 VoiceProtocol / CloudVoiceClient 一致：
/// - 固定 profile `opus-48k-mono-20ms-v1`；
/// - 麦克风 SEND_ONLY，SDP 仅保留 Opus 48k 单声道、ptime=20；
/// - 等 ICE gathering 完成后把 offer POST 到 3.5 返回的 [webrtcUrl]（含票据），
///   取回 answer 完成协商；
/// - 只发送音频到设备出声，不接收设备音频。
class VoiceClient {
  VoiceClient({required this.onState});

  final void Function(VoiceCallState state, String? message) onState;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  int _epoch = 0;
  bool _signalled = false;
  Timer? _deadline;

  bool get isActive => _pc != null;

  Future<void> start(String webrtcUrl) async {
    await stop();
    final attempt = ++_epoch;
    onState(VoiceCallState.requesting, null);

    if (webrtcUrl.isEmpty) {
      _fail(attempt, '语音连接地址为空');
      return;
    }
    final uri = Uri.tryParse(webrtcUrl);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      _fail(attempt, '语音连接地址无效');
      return;
    }
    final status = await Permission.microphone.request();
    if (attempt != _epoch || status != PermissionStatus.granted) {
      _fail(attempt, '需要麦克风权限才能语音对讲');
      return;
    }

    _deadline?.cancel();
    _deadline = Timer(const Duration(seconds: 25), () {
      _fail(attempt, '语音连接超时，请检查设备和网络后重试');
    });

    try {
      final pc = await createPeerConnection({'iceServers': []});
      if (attempt != _epoch) {
        await pc.close();
        return;
      }
      _pc = pc;
      pc.onIceGatheringState = (state) {
        if (attempt != _epoch || _signalled) return;
        if (state == RTCIceGatheringState.RTCIceGatheringStateComplete) {
          _sendOffer(attempt, uri);
        }
      };
      pc.onIceConnectionState = (state) {
        if (attempt != _epoch) return;
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _deadline?.cancel();
          _deadline = null;
          onState(VoiceCallState.connected, null);
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
            state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateClosed) {
          _fail(attempt, '语音连接中断，请重试');
        }
      };
      pc.onConnectionState = (state) {
        if (attempt != _epoch) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _fail(attempt, '语音连接失败，请重试');
        }
      };

      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'channelCount': 1,
        },
        'video': false,
      });
      if (attempt != _epoch) {
        await stream.dispose();
        await pc.close();
        return;
      }
      _localStream = stream;
      final audioTrack = stream.getAudioTracks().isNotEmpty
          ? stream.getAudioTracks().first
          : null;
      if (audioTrack == null) {
        _fail(attempt, '无法打开麦克风');
        return;
      }
      // 清理 peerConnection 默认预建的 transceiver，避免 SDP 出现重复 m 段
      for (final t in await pc.getTransceivers()) {
        if (t.sender.track != null) await pc.removeTrack(t.sender);
        await t.stop();
      }
      await pc.addTransceiver(
        track: audioTrack,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendOnly,
          streams: [stream],
        ),
      );
      // 不自动补 recvonly audio/video 段，offer 仅含单个 audio sendonly 段
      final offer = await pc.createOffer(const {
        'offerToReceiveAudio': false,
        'offerToReceiveVideo': false,
      });
      if (attempt != _epoch) return;
      await pc.setLocalDescription(offer);
      if (attempt != _epoch) return;
      onState(VoiceCallState.connecting, null);
      // 无 STUN/TURN 时 gather 可能已完成，避免错过事件
      if (pc.iceGatheringState ==
              RTCIceGatheringState.RTCIceGatheringStateComplete ||
          await pc.getIceGatheringState() ==
              RTCIceGatheringState.RTCIceGatheringStateComplete) {
        _sendOffer(attempt, uri);
      }
    } catch (e) {
      _fail(attempt, '语音连接失败：${_safeMessage(e)}');
    }
  }

  Future<void> _sendOffer(int attempt, Uri endpoint) async {
    if (attempt != _epoch || _signalled) return;
    _signalled = true;
    final pc = _pc;
    if (pc == null) return;
    final local = await pc.getLocalDescription();
    final sdp = local?.sdp;
    if (attempt != _epoch || sdp == null || sdp.isEmpty) return;
    String offerSdp;
    try {
      offerSdp = opusOffer(sdp);
    } catch (e) {
      _fail(attempt, '无法生成 Opus 喊话参数');
      return;
    }
    try {
      // 网关要求精确 application/json（不带 charset），SDP 仅保留 Opus 48k mono 20ms
      final response = await http
          .post(
            endpoint,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'type': 'offer', 'sdp': offerSdp}),
          )
          .timeout(const Duration(seconds: 15));
      if (attempt != _epoch) return;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final msg = response.statusCode == 409
            ? '设备正在喊话，请稍后再试'
            : '语音网关拒绝连接（HTTP ${response.statusCode}）';
        _fail(attempt, msg);
        return;
      }
      final answer = jsonDecode(response.body) as Map<String, dynamic>;
      if (answer['type'] != 'answer') {
        _fail(attempt, '语音网关返回的应答类型无效');
        return;
      }
      final answerSdp = answer['sdp'] as String? ?? '';
      if (answerSdp.trim().isEmpty) {
        _fail(attempt, '语音网关返回的 SDP 为空');
        return;
      }
      await pc.setRemoteDescription(
        RTCSessionDescription(answerSdp, 'answer'),
      );
    } catch (e) {
      _fail(attempt, '语音协商失败：${_safeMessage(e)}');
    }
  }

  void _fail(int attempt, String message) {
    if (attempt != _epoch) return;
    stop();
    onState(VoiceCallState.idle, message);
  }

  Future<void> stop() async {
    _epoch++;
    _signalled = false;
    _deadline?.cancel();
    _deadline = null;
    final stream = _localStream;
    _localStream = null;
    final pc = _pc;
    _pc = null;
    try {
      await stream?.dispose();
    } catch (_) {}
    try {
      await pc?.close();
    } catch (_) {}
  }
}

/// 裁剪 SDP：只保留协商的 Opus 48k 单声道编码，固定 20ms 打包。
/// 移植自参考项目 VoiceProtocol.opusOffer。
String opusOffer(String sdp) {
  final allLines = sdp.split('\r\n');
  String payloadOf(String line) {
    final colon = line.indexOf(':');
    if (colon < 0) return '';
    final rest = line.substring(colon + 1);
    final space = rest.indexOf(' ');
    return space < 0 ? rest : rest.substring(0, space);
  }

  // 会话级头部（首个 m= 之前）+ 仅第一个 m=audio 段，彻底剔除重复/视频段
  final header = <String>[];
  final audioSection = <String>[];
  var section = 0;
  for (final line in allLines) {
    if (line.startsWith('m=')) {
      section++;
      if (section == 1 && line.startsWith('m=audio ')) {
        audioSection.add(line);
      }
      continue;
    }
    if (section == 0) {
      header.add(line);
    } else if (section == 1 && audioSection.isNotEmpty) {
      audioSection.add(line);
    }
  }
  final opusLine = audioSection.firstWhere(
    (l) => RegExp(r'^a=rtpmap:\d+ opus/48000/2$', caseSensitive: false)
        .hasMatch(l.trim()),
    orElse: () => '',
  );
  if (opusLine.isEmpty) {
    throw StateError('设备未提供 Opus 编码器');
  }
  final opus = payloadOf(opusLine);
  String? audioMid;
  for (final line in audioSection) {
    if (line.startsWith('a=mid:')) {
      audioMid = line.substring('a=mid:'.length).trim();
      break;
    }
  }
  final result = <String>[];
  for (final line in header) {
    if (line.startsWith('a=group:BUNDLE') && audioMid != null) {
      result.add('a=group:BUNDLE $audioMid');
    } else {
      result.add(line);
    }
  }
  for (final line in audioSection) {
    if ((line.startsWith('a=rtpmap:') ||
            line.startsWith('a=fmtp:') ||
            line.startsWith('a=rtcp-fb:')) &&
        payloadOf(line) != opus &&
        payloadOf(line) != '*') {
      continue;
    }
    if (line.startsWith('a=ptime:') || line.startsWith('a=maxptime:')) {
      continue;
    }
    // SEND_ONLY 无需 ssrc 级 msid 绑定，且 libwebrtc SDP 解析器对此行严格
    if (line.startsWith('a=ssrc:') && line.contains(' msid:')) {
      continue;
    }
    if (line.startsWith('m=audio ')) {
      result.add('${line.split(' ').take(3).join(' ')} $opus');
      result.add('a=ptime:20');
      result.add('a=maxptime:20');
    } else if (line.startsWith('a=fmtp:$opus ')) {
      result.add(
          'a=fmtp:$opus minptime=20;useinbandfec=0;stereo=0;sprop-stereo=0;usedtx=0');
    } else {
      result.add(line);
    }
  }
  return '${result.join('\r\n')}\r\n';
}

String _safeMessage(Object e) {
  final text = e.toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
  return text.length > 80 ? '${text.substring(0, 80)}…' : text;
}
