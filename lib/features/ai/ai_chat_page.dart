import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../config/api_config.dart';
import '../../core/ai/qwen_realtime_asr.dart';
import '../../core/auth/auth_service.dart';
import '../../core/http/api_client.dart';
import '../../core/user/user_state.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/status_bar_style.dart';
import 'ai_chart.dart';

/// JOLPAW 智能管家（AI 对话）：视觉参考设计稿，逻辑移植自 f-cat 的 `pages/AI/index.dart`。
///
/// 协议：
/// 1) `GET /app/member/getLLmToken` 用主后端 JWT 换取 LLM 专用 token；
/// 2) `POST {llmBaseUrl}/api/agent/chat`，SSE 流式返回，事件 `text` / `done` / `error`；
/// 3) 历史记录存 SharedPreferences（最多 100 条，仅 isUser + content）；
/// 4) 语音输入走阿里云百炼 Qwen-Audio-ASR-Streaming 实时识别（见 QwenRealtimeAsr），
///    采用微信式「按住说话」：按住采集、松开发送、上滑取消，
///    识别结果回填输入框，用户再手动发送。
///
/// 设计稿中的「拍照识别 / 饮食查询」当前没有对应能力，未接入。
class AiChatPage extends StatefulWidget {
  const AiChatPage({
    super.key,
    this.contextType,
    this.contextId,
    this.initialQuestion,
  });

  /// 上下文类型（如 `ANOMALY`），透传给 Agent 接口。
  final String? contextType;

  /// 上下文 ID（如异常 `anomalyId`）。
  final String? contextId;

  /// 进入页面后自动发送的问题文案（如「问问AI」带入的异常信息）。
  final String? initialQuestion;

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _headerInk = Color(0xFF4A3A42);
  static const String _historyKey = 'ai_messages';
  static const String _welcomeText = '你好！我是 AI 宠物健康助手\n有什么关于宠物健康的问题可以问我哦~';

  final _messages = <_ChatMessage>[];
  final _textCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _inputFocus = FocusNode();
  final _aiContent = StringBuffer();

  Timer? _flushTimer;
  String? _llmToken;
  bool _isStreaming = false;
  bool _loaded = false;

  /// 当前这轮 AI 回复是否已收到 chart 事件（纯图表回复不展示兜底文案）
  bool _hasChart = false;

  /// 入口带入的问题是否已自动发送，避免重复发送。
  bool _autoAsked = false;

  // ---------------- 实时语音识别（Qwen-Audio-ASR-Streaming） ----------------

  QwenRealtimeAsr? _asr;
  bool _asrStarting = false;
  bool _asrListening = false;

  /// 开始录音前输入框已有文本：识别结果追加在其后
  String _asrBaseText = '';
  String _asrFinalText = '';
  String _asrPartialText = '';

  // ---------------- 按住说话（微信式语音输入） ----------------

  /// 输入栏是否处于「按住说话」模式（false = 键盘输入）
  bool _voiceMode = false;

  /// 手指是否正按在「按住说话」按钮上
  bool _holdActive = false;

  /// 手指是否已上滑进入取消区
  bool _holdCancel = false;

  /// 手指按下时的全局坐标，用于计算上滑距离
  Offset? _holdStartPos;

  /// 本次按压开始时间（区分误触点击与真实按住）
  DateTime? _holdStartAt;

  /// 录音时长定时刷新（浮层显示「正在聆听 Ns」）
  Timer? _holdTimer;
  int _holdSeconds = 0;

  /// 连接尚未完成时松手/取消：等 start 完成后统一取消，避免半连接状态
  bool _asrDiscard = false;

  /// 上滑取消的判定距离（向上滑动超过该值即进入取消区）
  static const double _holdCancelDistance = 60;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(_onInputFocusChanged);
    _bootstrap();
    _preloadLlmToken();
  }

  Future<void> _bootstrap() async {
    await _restoreHistory();
    final question = widget.initialQuestion?.trim();
    if (!_autoAsked && question != null && question.isNotEmpty) {
      _autoAsked = true;
      await _send(question);
    }
  }

  /// 聚焦输入框（键盘弹出）后把消息列表滚到最新，
  /// 键盘弹出会压缩列表高度，所以等布局稳定后再滚一次。
  void _onInputFocusChanged() {
    if (!_inputFocus.hasFocus) return;
    _scrollToBottom();
    Future.delayed(const Duration(milliseconds: 320), () {
      if (mounted) _scrollToBottom();
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _asr?.cancel();
    _asr = null;
    _flushTimer?.cancel();
    _inputFocus
      ..removeListener(_onInputFocusChanged)
      ..dispose();
    _textCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// 热重载会保留 State 里的旧列表（改造前是「最新在前」），
  /// 这里就地纠正一次，避免开发期看到 AI 回复排在提问上方。
  @override
  void reassemble() {
    super.reassemble();
    if (_messages.isNotEmpty && !_messages.first.isUser) {
      final fixed = _messages.reversed.toList();
      setState(() {
        _messages
          ..clear()
          ..addAll(fixed);
      });
    }
  }

  // ---------------- 本地历史 ----------------

  Future<void> _restoreHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyKey);
      if (raw != null && raw.isNotEmpty) {
        final list = (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(
              (e) => _ChatMessage(
                isUser: e['isUser'] == true,
                content: e['content']?.toString() ?? '',
                chartInfo: aiChartFromJson(e['chart']),
              ),
            )
            .toList();
        // 存的是旧→新，与列表顺序一致，直接追加；
        // 兼容老版本「最新在前」的缓存：若首条是 AI 回复，说明顺序颠倒，翻转一次
        final normalized = (list.isNotEmpty && !list.first.isUser)
            ? list.reversed.toList()
            : list;
        _messages
          ..clear()
          ..addAll(normalized);
      }
    } catch (_) {
      // 缓存损坏直接忽略，视为无历史
    }
    if (mounted) {
      setState(() => _loaded = true);
      // 有历史时打开页面直接看到最新一条
      if (_messages.isNotEmpty) _scrollToBottom();
    }
  }

  Future<void> _persistHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _messages
          .where(
            (m) =>
                !m.isLoading &&
                (m.content.trim().isNotEmpty || m.chartInfo != null),
          )
          .take(100)
          .map(
            (m) => {
              'isUser': m.isUser,
              'content': m.content,
              if (m.chartInfo != null) 'chart': aiChartToJson(m.chartInfo!),
            },
          )
          .toList();
      await prefs.setString(_historyKey, jsonEncode(list));
    } catch (_) {
      // 写入失败不影响对话
    }
  }

  /// 新建对话：清空当前列表与本地历史
  Future<void> _newChat() async {
    if (_isStreaming) {
      TToast.showText('正在回复中，请稍候', context: context);
      return;
    }
    final ok = await showConfirmDialog(
      context,
      content: '开启新对话将清空当前对话记录，确定吗？',
      confirmText: '新对话',
    );
    if (!ok || !mounted) return;
    setState(() {
      _messages.clear();
      _aiContent.clear();
      _hasChart = false;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyKey);
    } catch (_) {}
  }

  // ---------------- LLM Token ----------------

  Future<String?> _preloadLlmToken() async {
    try {
      final res = await ApiClient.instance.get('/app/member/getLLmToken');
      if (res.isSuccess && res.data != null) {
        _llmToken = res.data is String
            ? res.data as String
            : res.asMap['token']?.toString();
      }
    } catch (e) {
      debugPrint('获取 LLM token 失败: $e');
    }
    return _llmToken;
  }

  // ---------------- 发送 ----------------

  int? get _userId {
    final raw = context.read<UserState>().userInfo?['id'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _textCtrl.text).trim();
    if (text.isEmpty || _isStreaming) return;
    _textCtrl.clear();
    FocusScope.of(context).unfocus();
    _aiContent.clear();

    setState(() {
      _hasChart = false;
      // 正序：用户问题在前，AI 占位在后（列表末尾 = 最新）
      _messages.add(_ChatMessage(isUser: true, content: text));
      _messages.add(_ChatMessage(isUser: false, isLoading: true));
      _isStreaming = true;
    });
    _scrollToBottom();

    final userId = _userId;
    final client = http.Client();
    try {
      final token = _llmToken ?? await _preloadLlmToken();
      final auth = (token != null && token.isNotEmpty)
          ? token
          : await AuthService.getAccessToken();

      final request = http.Request(
        'POST',
        Uri.parse('${ApiConfig.llmBaseUrl}/api/agent/chat'),
      );
      request.headers['Content-Type'] = 'application/json';
      request.headers['Accept'] = 'text/event-stream';
      if (auth != null && auth.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $auth';
      }
      request.body = jsonEncode({
        'message': text,
        'user_id': ?userId,
        // 「问问AI」入口带入的上下文（如异常详情：ANOMALY + anomalyId）
        if ((widget.contextType ?? '').isNotEmpty)
          'context_type': widget.contextType,
        if ((widget.contextId ?? '').isNotEmpty) 'context_id': widget.contextId,
      });

      final response = await client
          .send(request)
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      if (response.statusCode != 200) {
        _failAi('服务暂时不可用（${response.statusCode}），请稍后重试');
        return;
      }

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          // 长时间无数据视为断流，避免 _isStreaming 永久卡死
          .timeout(
            const Duration(seconds: 60),
            onTimeout: (sink) => sink.close(),
          );

      var event = '';
      final dataBuffer = StringBuffer();
      await for (final line in lines) {
        if (line.isEmpty) {
          final currentEvent = event;
          final payload = dataBuffer.toString();
          if (currentEvent.isNotEmpty || payload.isNotEmpty) {
            _handleEvent(currentEvent, payload);
          }
          event = '';
          dataBuffer.clear();
          // done 是本次对话的终止事件，收完就不必等连接关闭
          if (currentEvent == 'done') break;
          continue;
        }
        if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          if (dataBuffer.isNotEmpty) dataBuffer.write('\n');
          dataBuffer.write(line.substring(5).trim());
        }
      }
      // 流结束但最后一个事件没有以空行收尾
      if (event.isNotEmpty || dataBuffer.isNotEmpty) {
        _handleEvent(event, dataBuffer.toString());
      }
      _flushContent();
      if (_aiContent.toString().trim().isEmpty && !_hasChart) {
        _setAiContent('服务暂时不可用，请稍后重试');
      }
    } catch (e) {
      debugPrint('AI 对话失败: $e');
      _failAi('网络连接失败，请稍后重试');
    } finally {
      client.close();
      _flushTimer?.cancel();
      _flushTimer = null;
      if (mounted) setState(() => _isStreaming = false);
      await _persistHistory();
    }
  }

  void _handleEvent(String event, String raw) {
    Map<String, dynamic>? body;
    if (raw.isNotEmpty) {
      try {
        body = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {
        body = null;
      }
    }
    switch (event) {
      case 'text':
        final chunk = body?['content']?.toString() ?? '';
        if (chunk.isNotEmpty) _appendContent(chunk);
      case 'chart':
        final chart = parseAiChartEvent(body);
        if (chart != null && mounted) {
          _hasChart = true;
          setState(() {
            if (_messages.isNotEmpty && !_messages.last.isUser) {
              final last = _messages.last;
              _messages[_messages.length - 1] = _ChatMessage(
                isUser: false,
                content: last.content,
                chartInfo: chart,
              );
            }
          });
          _scrollToBottom();
        }
      case 'done':
        _flushContent();
        final reason =
            (body?['data'] is Map
                ? (body!['data'] as Map)['context_reason']?.toString()
                : null) ??
            '';
        if (reason == 'rebuilt') {
          _toast('上次上下文已过期，已基于历史记录继续为你服务');
        } else if (reason == 'rebuild_failed') {
          _toast('上下文加载失败，仅基于当前消息回答');
        }
        if (_aiContent.toString().trim().isEmpty && !_hasChart) {
          _setAiContent('操作已完成');
        }
      case 'error':
        _flushContent();
        if (_aiContent.toString().trim().isEmpty && !_hasChart) {
          _setAiContent('服务暂时不可用，请稍后重试');
        }
      default:
        // thinking / data 等事件目前只用于调试，忽略
        break;
    }
  }

  /// 文本分片节流：50ms 合并一次，避免每个 token 都重建整棵树
  void _appendContent(String chunk) {
    _aiContent.write(chunk);
    _flushTimer ??= Timer(const Duration(milliseconds: 50), _flushContent);
  }

  void _flushContent() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!mounted) return;
    final text = _aiContent.toString();
    if (text.isEmpty) return;
    setState(() {
      if (_messages.isNotEmpty) {
        _messages[_messages.length - 1] = _ChatMessage(
          isUser: false,
          content: text,
          chartInfo: _messages.last.chartInfo,
        );
      }
    });
    _scrollToBottom();
  }

  void _setAiContent(String text) {
    if (!mounted) return;
    setState(() {
      if (_messages.isNotEmpty) {
        _messages[_messages.length - 1] = _ChatMessage(
          isUser: false,
          content: text,
          chartInfo: _messages.last.chartInfo,
        );
      }
    });
    _scrollToBottom();
  }

  void _failAi(String message) {
    _flushTimer?.cancel();
    _flushTimer = null;
    final existing = _aiContent.toString().trim();
    _setAiContent(existing.isEmpty ? message : '$existing\n\n$message');
  }

  void _toast(String message) {
    if (!mounted) return;
    TToast.showText(message, context: context);
  }

  void _scrollToBottom() {
    // 正序列表：滚到 maxScrollExtent 才是最新一条；
    // 内容刚插入时还没完成布局，放到下一帧再滚。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    });
  }

  // ---------------- 按住说话（微信式语音输入） ----------------

  /// 切换「键盘输入 / 按住说话」模式
  void _toggleVoiceMode() {
    if (_holdActive || _asrStarting || _asrListening) return;
    final next = !_voiceMode;
    setState(() => _voiceMode = next);
    if (next) {
      // 进入语音模式：收起键盘
      FocusScope.of(context).unfocus();
    } else {
      // 切回键盘输入：聚焦输入框弹出键盘
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocus.requestFocus();
      });
    }
  }

  /// 手指按下：立刻开始建连采集（不等松手，避免开头几个字丢失）
  void _onHoldDown(PointerDownEvent e) {
    if (_asrStarting || _asrListening || _holdActive) return;
    if (_isStreaming) {
      _toast('AI 正在回复中，请稍候再试');
      return;
    }
    _holdStartPos = e.position;
    _holdStartAt = DateTime.now();
    _asrDiscard = false;
    _holdSeconds = 0;
    setState(() {
      _holdActive = true;
      _holdCancel = false;
    });
    _holdTimer?.cancel();
    _holdTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _holdSeconds++);
    });
    _startAsr();
  }

  /// 手指移动：上滑超过阈值进入「取消」区
  void _onHoldMove(PointerMoveEvent e) {
    if (!_holdActive || _holdStartPos == null) return;
    final cancel = _holdStartPos!.dy - e.position.dy > _holdCancelDistance;
    if (cancel != _holdCancel) {
      setState(() => _holdCancel = cancel);
    }
  }

  /// 手指抬起：松开发送 / 上滑取消 / 切换为取消
  void _onHoldUp() {
    if (!_holdActive) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    final cancel = _holdCancel;
    final heldMs = _holdStartAt == null
        ? 0
        : DateTime.now().difference(_holdStartAt!).inMilliseconds;
    setState(() {
      _holdActive = false;
      _holdCancel = false;
    });
    if (cancel) {
      _discardAsr();
      return;
    }
    // 过短的按压视为误触：提示按住说话并丢弃本次识别
    if (heldMs < 350) {
      _toast('按住说话，说完再松开');
      _discardAsr();
      return;
    }
    // 连接尚未建立就松手：此时还没开始采集，直接丢弃并提示重按
    if (_asrStarting) {
      _toast('语音连接中，请按住说完再松开');
      _discardAsr();
      return;
    }
    if (_asrListening) {
      _stopAsr();
    }
  }

  /// 系统打断（来电/手势等）：取消本次识别
  void _onHoldCancel() {
    if (!_holdActive) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    setState(() {
      _holdActive = false;
      _holdCancel = false;
    });
    _discardAsr();
  }

  Future<void> _startAsr() async {
    if (_isStreaming) {
      _toast('AI 正在回复中，请稍候再试');
      return;
    }
    if (_asr != null || _asrStarting) return;
    setState(() {
      _asrStarting = true;
      _asrListening = false;
    });
    _asrDiscard = false;
    _asrBaseText = _textCtrl.text;
    _asrFinalText = '';
    _asrPartialText = '';
    final asr = QwenRealtimeAsr(
      onPartial: (text) {
        if (!mounted) return;
        _asrPartialText = text;
        _syncAsrInput();
      },
      onFinal: (text) {
        if (!mounted) return;
        _asrFinalText += text;
        _asrPartialText = '';
        _syncAsrInput();
      },
      onError: (message) {
        if (!mounted) return;
        _toast(message);
      },
    );
    _asr = asr;
    final ok = await asr.start();
    if (!mounted) {
      await asr.cancel();
      return;
    }
    if (!ok) {
      if (_asr == asr) _asr = null;
      await asr.cancel();
      if (mounted) {
        setState(() {
          _asrStarting = false;
          _asrListening = false;
          _asrDiscard = false;
        });
      }
      return;
    }
    // 连接期间手指已松开取消：此时才走到这里，统一丢弃
    if (_asrDiscard) {
      _asrDiscard = false;
      if (_asr == asr) _asr = null;
      await asr.cancel();
      if (mounted) {
        setState(() {
          _asrStarting = false;
          _asrListening = false;
        });
      }
      return;
    }
    setState(() {
      _asrStarting = false;
      _asrListening = true;
    });
  }

  /// 放弃本次识别：取消会话并还原说话前的输入内容
  void _discardAsr() {
    final asr = _asr;
    _resetAsrText();
    if (asr == null) {
      _asrDiscard = false;
      if (mounted) {
        setState(() {
          _asrStarting = false;
          _asrListening = false;
        });
      }
      return;
    }
    if (_asrStarting) {
      // 连接仍在进行：标记丢弃，start 完成后在 _startAsr 内统一取消
      _asrDiscard = true;
      return;
    }
    _asr = null;
    _asrDiscard = false;
    if (mounted) {
      setState(() {
        _asrStarting = false;
        _asrListening = false;
      });
    }
    asr.cancel();
  }

  /// 清掉本次识别临时写入输入框的内容，回到说话前的文本
  void _resetAsrText() {
    _asrFinalText = '';
    _asrPartialText = '';
    if (_textCtrl.text != _asrBaseText) {
      _textCtrl.value = TextEditingValue(
        text: _asrBaseText,
        selection: TextSelection.collapsed(offset: _asrBaseText.length),
      );
    }
  }

  /// 把「原有输入 + 已确认句子 + 当前句中间结果」同步到输入框
  void _syncAsrInput() {
    final text = '$_asrBaseText$_asrFinalText$_asrPartialText';
    _textCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _scrollToBottom();
  }

  Future<void> _stopAsr() async {
    final asr = _asr;
    if (asr == null) return;
    setState(() {
      _asrListening = false;
      _asrStarting = true; // 收尾中：等待最终结果，避免重复操作
    });
    final transcript = (await asr.stop()).trim();
    if (_asr == asr) _asr = null;
    if (!mounted) return;
    if (transcript.isNotEmpty) {
      _asrFinalText = transcript;
      _asrPartialText = '';
      _syncAsrInput();
    } else {
      // 没识别到内容：还原说话前的输入
      _resetAsrText();
    }
    setState(() {
      _asrStarting = false;
      _asrListening = false;
      // 语音模式下拿到文字后自动切回键盘态，方便直接查看/发送
      if (transcript.isNotEmpty && _voiceMode) _voiceMode = false;
    });
    if (transcript.isEmpty) {
      _toast('没有识别到语音内容');
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: Colors.white,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFC3A6B2), Color(0xFFF1E4E9), Colors.white],
              stops: [0, 0.26, 0.5],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildHeader(),
                    Expanded(
                      child: !_loaded
                          ? const Center(child: CircularProgressIndicator())
                          : _messages.isEmpty
                          ? _buildWelcome()
                          : ListView.builder(
                              controller: _scrollCtrl,
                              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                              itemCount: _messages.length,
                              itemBuilder: (_, i) =>
                                  _buildBubble(_messages[i], brand),
                            ),
                    ),
                    _buildInputBar(brand, bottomInset),
                  ],
                ),
                // 「按住说话」浮层：压在输入栏上方、不挤压消息列表
                if (_holdActive)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: bottomInset + 78,
                    child: Center(child: _buildHoldOverlay()),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 顶部：返回 + 居中标题 + 新建对话
  Widget _buildHeader() {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            _CircleIconButton(
              icon: Icons.arrow_back_ios_new_rounded,
              onTap: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Center(
                child: Text(
                  'JOLPAW 智能管家',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: _headerInk,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
            _CircleIconButton(icon: Icons.add_rounded, onTap: _newChat),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcome() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      children: [_buildAiCard(_welcomeText)],
    );
  }

  Widget _buildBubble(_ChatMessage message, Color brand) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: brand,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(5),
            ),
          ),
          child: Text(
            message.content,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Colors.white,
            ),
          ),
        ),
      );
    }
    if (message.isLoading) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ThinkingDots(color: brand),
            const SizedBox(width: 8),
            const Text('正在思考', style: TextStyle(fontSize: 13, color: _sub)),
          ],
        ),
      );
    }
    return _buildAiCard(message.content, chart: message.chartInfo);
  }

  /// AI 消息：通栏白色圆角卡（与设计稿一致，无气泡尾巴），可内联图表
  Widget _buildAiCard(String text, {AiChartInfo? chart}) {
    final hasText = text.trim().isNotEmpty;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasText)
            Text(
              text,
              style: const TextStyle(fontSize: 14.5, height: 1.6, color: _ink),
            ),
          if (chart != null) ...[
            if (hasText) const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F7FB),
                borderRadius: BorderRadius.circular(8),
              ),
              child: AiChartView(info: chart),
            ),
          ],
        ],
      ),
    );
  }

  /// 按住说话时的悬浮提示框（压在输入栏上方，不挤压消息列表）
  Widget _buildHoldOverlay() {
    final listening = _asrListening;
    final live = '$_asrFinalText$_asrPartialText'.trim();
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      margin: const EdgeInsets.symmetric(horizontal: 32),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: _holdCancel ? const Color(0xE8D9534F) : const Color(0xD9332A2E),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (listening)
                const _VoiceWave(color: Colors.white)
              else
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              const SizedBox(width: 10),
              Text(
                listening ? '正在聆听 ${_holdSeconds}s' : '正在连接…',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (live.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              live,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            _holdCancel ? '松开手指，取消发送' : '松开发送 · 上滑取消',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar(Color brand, double bottomInset) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 10 + bottomInset),
      color: Colors.transparent,
      child: Row(
        // 输入框长高时，发送按钮沉到底部（与微信一致）
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              // 单行时保持 46 高；输入内容变多时随文本行数自动长高（最多 4 行）
              constraints: const BoxConstraints(minHeight: 46),
              // 单行内容高度 30（语音图标）+ 上下各 8 = 46，与改造前一致
              padding: _voiceMode
                  ? const EdgeInsets.only(left: 6, right: 4)
                  : const EdgeInsets.fromLTRB(18, 8, 14, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(23),
                border: Border.all(
                  color: brand.withValues(alpha: 0.45),
                  width: 1.2,
                ),
              ),
              alignment: Alignment.center,
              child: _voiceMode
                  ? _buildVoiceHoldBar(brand)
                  : _buildTextInputRow(brand),
            ),
          ),
          const SizedBox(width: 12),
          // 用 ValueListenableBuilder 跟随输入实时切换发送按钮的可用态
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _textCtrl,
            builder: (_, value, _) {
              final enabled =
                  value.text.trim().isNotEmpty &&
                  !_isStreaming &&
                  !_asrListening &&
                  !_asrStarting &&
                  !_holdActive;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? () => _send() : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: enabled ? brand : brand.withValues(alpha: 0.45),
                    boxShadow: enabled
                        ? [
                            BoxShadow(
                              color: brand.withValues(alpha: 0.35),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: _isStreaming
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      // 与首页 AI 浮条同一个发送图标资源
                      : Image.asset(
                          'assets/images/icon/send-ico.png',
                          width: 20,
                          height: 20,
                        ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// 键盘输入态：输入框 + 右侧语音图标（点击切到「按住说话」）
  Widget _buildTextInputRow(Color brand) {
    // 垂直居中：单行时文字与图标都居中，上下留白对称
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _textCtrl,
            focusNode: _inputFocus,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.send,
            // 微信式多行输入：默认单行，内容多时自动长高，最多 4 行后框内滚动
            minLines: 1,
            maxLines: 4,
            // 已聚焦时再次点击输入框也滚到最新
            onTap: _scrollToBottom,
            onSubmitted: (_) => _send(),
            style: const TextStyle(fontSize: 14, height: 1.35, color: _ink),
            // TDesign 主题会给 TextField 注入下划线边框，
            // 这里把所有状态的下划线都去掉，只保留外层胶囊描边
            decoration: const InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              hintText: '有什么问题都可以问我哦~',
              hintStyle: TextStyle(fontSize: 14, color: _sub),
            ),
          ),
        ),
        const SizedBox(width: 8),
        // 语音输入：切到「按住说话」模式（Qwen-Audio-ASR-Streaming）
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleVoiceMode,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Center(
              child: Image.asset(
                'assets/images/icon/voice-ico.png',
                width: 20,
                height: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 按住说话态：左侧大按钮按住采集，右侧键盘图标切回输入
  Widget _buildVoiceHoldBar(Color brand) {
    final String label;
    if (_holdCancel) {
      label = '松开手指，取消发送';
    } else if (_holdActive) {
      label = _asrListening ? '松开 发送' : '正在连接…';
    } else if (_asrStarting) {
      label = '识别中…';
    } else {
      label = '按住 说话';
    }
    final highlight = _holdActive && !_holdCancel;
    return Row(
      children: [
        Expanded(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onHoldDown,
            onPointerMove: _onHoldMove,
            onPointerUp: (_) => _onHoldUp(),
            onPointerCancel: (_) => _onHoldCancel(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _holdCancel
                    ? const Color(0xFFF6DADA)
                    : highlight
                    ? brand.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_asrStarting)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: brand,
                        ),
                      ),
                    ),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _holdCancel
                          ? const Color(0xFFD9534F)
                          : highlight
                          ? brand
                          : _ink.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 切回键盘输入
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleVoiceMode,
          child: SizedBox(
            width: 40,
            height: 46,
            child: Center(
              child: Icon(
                Icons.keyboard_alt_outlined,
                size: 22,
                color: brand.withValues(alpha: 0.85),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 白色半透明圆形图标按钮（顶部返回 / 新建对话）
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.72),
          border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x143D2E33),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: _AiChatPageState._headerInk),
      ),
    );
  }
}

/// 单条消息（不可变，更新时整体替换列表元素以触发刷新）
class _ChatMessage {
  const _ChatMessage({
    required this.isUser,
    this.content = '',
    this.isLoading = false,
    this.chartInfo,
  });

  final bool isUser;
  final String content;
  final bool isLoading;

  /// SSE `chart` 事件附带的内联图表数据
  final AiChartInfo? chartInfo;
}

/// 三个点依次缩放，作为「正在思考」的加载态
class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots({required this.color});

  final Color color;

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final t = (_controller.value + i * 0.2) % 1.0;
            // 0.5~1.4 之间往返，做出呼吸效果
            final scale = 0.5 + (t < 0.5 ? t : 1 - t) * 0.9;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: 0.75),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// 按住说话浮层里的跳动音柱（4 根竖条按正弦相位高低起伏）
class _VoiceWave extends StatefulWidget {
  const _VoiceWave({this.color = Colors.white});

  final Color color;
  static const double _size = 18;

  @override
  State<_VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<_VoiceWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const size = _VoiceWave._size;
    return SizedBox(
      width: size * 1.7,
      height: size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(4, (i) {
              final phase = _controller.value * 2 * math.pi + i * 1.1;
              final h = size * (0.3 + 0.7 * (0.5 + 0.5 * math.sin(phase)));
              return Container(
                width: 3,
                height: h,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
