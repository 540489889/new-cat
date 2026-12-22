import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../config/api_config.dart';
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
/// 3) 历史记录存 SharedPreferences（最多 100 条，仅 isUser + content）。
///
/// 设计稿中的「拍照识别 / 饮食查询 / 麦克风语音」当前没有对应能力，未接入。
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
  static const String _welcomeText =
      '你好！我是 AI 宠物健康助手\n有什么关于宠物健康的问题可以问我哦~';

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
          .where((m) =>
              !m.isLoading && (m.content.trim().isNotEmpty || m.chartInfo != null))
          .take(100)
          .map((m) => {
                'isUser': m.isUser,
                'content': m.content,
                if (m.chartInfo != null) 'chart': aiChartToJson(m.chartInfo!),
              })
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
              colors: [
                Color(0xFFC3A6B2),
                Color(0xFFF1E4E9),
                Colors.white,
              ],
              stops: [0, 0.26, 0.5],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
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
            const Text(
              '正在思考',
              style: TextStyle(fontSize: 13, color: _sub),
            ),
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

  Widget _buildInputBar(Color brand, double bottomInset) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 10 + bottomInset),
      color: Colors.transparent,
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(23),
                border: Border.all(
                  color: brand.withValues(alpha: 0.45),
                  width: 1.2,
                ),
              ),
              alignment: Alignment.center,
              child: TextField(
                controller: _textCtrl,
                focusNode: _inputFocus,
                textInputAction: TextInputAction.send,
                maxLines: 1,
                // 已聚焦时再次点击输入框也滚到最新
                onTap: _scrollToBottom,
                onSubmitted: (_) => _send(),
                style: const TextStyle(fontSize: 14, color: _ink),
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
          ),
          const SizedBox(width: 12),
          // 用 ValueListenableBuilder 跟随输入实时切换发送按钮的可用态
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _textCtrl,
            builder: (_, value, _) {
              final enabled = value.text.trim().isNotEmpty && !_isStreaming;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? () => _send() : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: enabled
                        ? brand
                        : brand.withValues(alpha: 0.45),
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
