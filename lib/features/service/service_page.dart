import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/auth/auth_service.dart';
import '../../core/chat/chat_api.dart';
import '../../core/chat/chat_models.dart';
import '../../core/user/user_state.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 在线客服页（人工客服留言对话，2026-12-20 新版接口）。
///
/// 进入页面即直接进入人工客服留言会话：
/// 1. CS-01 `GET /app/chat/session` 获取/创建会话；
/// 2. CS-03 `POST /app/chat/messages` 拉取消息（接口倒序数组，页面内翻转成正序、顶部起始展示）；
/// 3. CS-04 `POST /app/chat/read` 标记客服/系统消息已读；
/// 4. CS-02 `POST /app/chat/sendMsg` 发送留言（仅保存，不返回客服回复）；
/// 5. 停留期间每 4 秒轮询 CS-03 增量拉取客服回复并标记已读；
/// 6. CS-06 `POST /app/chat/close/{id}` 结束会话，CS-07 `GET /app/chat/sessions` 历史回溯。
class ServicePage extends StatefulWidget {
  const ServicePage({super.key});

  @override
  State<ServicePage> createState() => _ServicePageState();
}

class _ServicePageState extends State<ServicePage> {
  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF7F6370);
  static const Color _accent = Color(0xFFB48CA3);
  static const Color _tagBg = Color(0xFFF6ECEF);
  static const Color _pinkText = Color(0xFFB08CA0);
  static const Color _divider = Color(0x66F1EAE4);
  static const int _pageSize = 20;
  static const Duration _pollInterval = Duration(seconds: 4);

  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  int? _sessionId;
  String _sessionStatus = 'active';
  final List<ChatMessage> _messages = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _initializing = true;
  String? _initError;
  bool _sending = false;
  bool _closing = false;
  Timer? _pollTimer;

  bool get _closed => _sessionStatus == 'closed';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrap();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ 数据

  Future<void> _bootstrap() async {
    _pollTimer?.cancel();
    setState(() {
      _initializing = true;
      _initError = null;
      _sessionId = null;
      _sessionStatus = 'active';
    });
    if (!AuthService.instance.loggedIn) {
      setState(() {
        _initializing = false;
        _initError = '登录后才能咨询在线客服';
      });
      return;
    }
    final res = await ChatApi.getSession();
    if (!mounted) return;
    if (!res.isSuccess || !res.isMap || res.asMap.isEmpty) {
      setState(() {
        _initializing = false;
        _initError =
            res.message.isEmpty ? '客服连接失败，请稍后重试' : res.message;
      });
      return;
    }
    final session = ChatSession.fromJson(res.asMap);
    if (session.id <= 0) {
      setState(() {
        _initializing = false;
        _initError = '客服会话创建失败，请稍后重试';
      });
      return;
    }
    setState(() {
      _sessionId = session.id;
      _sessionStatus = session.status;
      _messages.clear();
      _page = 1;
      _hasMore = true;
      _initializing = false;
    });
    await _loadMessages();
    if (!mounted || _sessionId != session.id) return;
    if (!_closed) _startPolling();
    // CS-01 复用会话时未读会自动置已读，仍调用一次 CS-04 保证状态同步
    if (_messages.any((m) => !m.isMine)) _markRead();
  }

  Future<void> _loadMessages({bool loadMore = false}) async {
    final sid = _sessionId;
    if (sid == null) return;
    if (loadMore && (!_hasMore || _loadingMore || _messages.isEmpty)) return;
    double oldMaxExtent = 0;
    if (loadMore) {
      setState(() => _loadingMore = true);
      // 等顶部加载指示器完成布局后再记录滚动锚点，避免指示器高度导致跳动
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _sessionId != sid) return;
      if (_scrollCtrl.hasClients) {
        oldMaxExtent = _scrollCtrl.position.maxScrollExtent;
      }
    }

    final page = loadMore ? _page + 1 : 1;
    final res = await ChatApi.getMessages(
      sessionId: sid,
      page: page,
      size: _pageSize,
    );
    if (!mounted || _sessionId != sid) return;
    if (loadMore) setState(() => _loadingMore = false);

    if (!res.isSuccess) {
      if (!loadMore && _messages.isEmpty) {
        setState(() => _initError =
            res.message.isEmpty ? '消息加载失败，请重试' : res.message);
      }
      return;
    }
    final list = res.data is List
        ? (res.data as List)
            .whereType<Map>()
            .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ChatMessage>[];
    if (!mounted || _sessionId != sid) return;
    setState(() {
      if (loadMore) {
        _messages.addAll(list);
      } else {
        _messages
          ..clear()
          ..addAll(list);
        _initError = null;
      }
      _page = page;
      // 接口无 total：返回满页视为可能还有更早消息
      _hasMore = list.length >= _pageSize;
    });
    if (loadMore) _keepScrollAfterPrepend(oldMaxExtent);
  }

  /// 顶部追加更早消息后，保持当前可视位置不跳变（正序列表）。
  void _keepScrollAfterPrepend(double oldMaxExtent) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final position = _scrollCtrl.position;
      final delta = position.maxScrollExtent - oldMaxExtent;
      if (delta <= 0) return;
      final target = (position.pixels + delta)
          .clamp(0.0, position.maxScrollExtent);
      _scrollCtrl.jumpTo(target);
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) => _pollNewMessages());
  }

  /// 轮询 CS-03（page=1）增量拉取新消息（客服回复/系统消息）。
  Future<void> _pollNewMessages() async {
    final sid = _sessionId;
    if (sid == null || _closed || _initializing || _closing) return;
    final res = await ChatApi.getMessages(
      sessionId: sid,
      page: 1,
      size: _pageSize,
    );
    if (!mounted || _sessionId != sid || !res.isSuccess) return;
    final latest = res.data is List
        ? (res.data as List)
            .whereType<Map>()
            .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ChatMessage>[];
    if (latest.isEmpty) return;
    final knownIds = _messages.map((m) => m.id).where((id) => id > 0).toSet();
    final maxKnownId = knownIds.isEmpty
        ? 0
        : knownIds.reduce((a, b) => a > b ? a : b);
    // 过滤已存在的消息：按 id 比对（第 1 页可能同时包含刚发送的留言）
    final fresh = latest
        .where((m) => m.id > 0 && !knownIds.contains(m.id) && m.id > maxKnownId)
        .toList();
    if (fresh.isEmpty) return;
    setState(() => _messages.insertAll(0, fresh));
    final hasNewReply = fresh.any((m) => !m.isMine);
    if (hasNewReply) {
      _markRead();
      _toBottom();
    }
  }

  /// CS-04 标记会话消息已读（客服/系统下发消息）。
  Future<void> _markRead() async {
    final sid = _sessionId;
    if (sid == null) return;
    await ChatApi.markRead(sid);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    // 正序列表：更早的消息在顶部，滚到顶部附近时加载更多
    if (_scrollCtrl.position.pixels <= 80) {
      _loadMessages(loadMore: true);
    }
  }

  Future<void> _send() async {
    final sid = _sessionId;
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    if (sid == null) {
      TToast.showText('客服连接中，请稍候', context: context);
      return;
    }
    if (_closed) {
      TToast.showText('会话已关闭，请重新开始会话', context: context);
      return;
    }
    setState(() => _sending = true);
    final res = await ChatApi.sendMessage(sessionId: sid, content: text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!res.isSuccess) {
      final msg = res.message.isEmpty ? '发送失败，请重试' : res.message;
      TToast.showText(msg, context: context);
      if (msg.contains('已关闭')) {
        _pollTimer?.cancel();
        setState(() => _sessionStatus = 'closed');
      } else if (msg.contains('会话不存在')) {
        _bootstrap();
      }
      return;
    }
    _inputCtrl.clear();
    if (res.isMap && res.asMap.isNotEmpty) {
      final msg = ChatMessage.fromJson(res.asMap);
      if (msg.id <= 0 || !_messages.any((m) => m.id == msg.id)) {
        setState(() => _messages.insert(0, msg));
      }
    } else {
      // 响应体异常时兜底插入本地气泡，等待轮询补齐
      setState(() {
        _messages.insert(
          0,
          ChatMessage(
            senderType: 'member',
            content: text,
            createTime: DateTime.now(),
          ),
        );
      });
    }
    _toBottom();
  }

  Future<void> _closeSession() async {
    final sid = _sessionId;
    if (sid == null || _closed || _closing) return;
    final ok = await showConfirmDialog(
      context,
      content: '确认结束当前客服会话吗？结束后需重新进入才能继续留言。',
      confirmText: '结束会话',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _closing = true);
    final res = await ChatApi.closeSession(sid);
    if (!mounted) return;
    setState(() => _closing = false);
    if (res.isSuccess) {
      _pollTimer?.cancel();
      setState(() => _sessionStatus = 'closed');
      TToast.showText('会话已结束', context: context);
    } else {
      TToast.showText(
        res.message.isEmpty ? '结束会话失败，请重试' : res.message,
        context: context,
      );
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final position = _scrollCtrl.position;
      // 消息不足一屏时 maxScrollExtent 为 0，保持从顶部开始排列，不强制贴底
      if ((position.maxScrollExtent - position.pixels).abs() < 1) return;
      _scrollCtrl.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _openHistory() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _SessionHistorySheet(),
    );
  }

  // ------------------------------------------------------------ UI

  /// 右上角「…」菜单：历史记录 / 结束会话
  Future<void> _showMoreMenu(BuildContext context) async {
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.sizeOf(context).width - 68,
        MediaQuery.paddingOf(context).top + 52,
        16,
        0,
      ),
      items: [
        const PopupMenuItem<String>(
          value: 'history',
          child: Row(
            children: [
              Icon(Icons.history, size: 18, color: _pinkText),
              SizedBox(width: 10),
              Text('历史记录'),
            ],
          ),
        ),
        if (!_closed)
          PopupMenuItem<String>(
            value: 'close',
            enabled: !_closing,
            child: Row(
              children: [
                Icon(Icons.headset_mic_outlined, size: 18, color: _pinkText),
                const SizedBox(width: 10),
                Text(_closing ? '结束中…' : '结束会话'),
              ],
            ),
          ),
      ],
    );
    if (action == 'history') {
      _openHistory();
    } else if (action == 'close') {
      _closeSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final userState = context.watch<UserState>();
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: CircleTopBar(
          title: '在线客服',
          inAppBar: true,
          // 右上角统一为一个圆形「…」按钮，历史/结束会话收进菜单，
          // 避免与居中标题重叠，也与全 App 圆形按钮风格一致
          trailing: (!_initializing && _initError == null && _sessionId != null)
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showMoreMenu(context),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 10,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.more_horiz,
                        size: 20, color: Color(0xFF2C2C2E)),
                  ),
                )
              : null,
        ),
        // 点消息区域收起键盘；输入栏放到手势区域之外，
        // 否则外层的 onTap 会抢走 TextField 的点击，导致输入框无法聚焦
        body: Column(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusScope.of(context).unfocus(),
                child: _buildBody(userState),
              ),
            ),
            if (!_initializing && _initError == null && _sessionId != null)
              _buildInputBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(UserState userState) {
    if (_initializing) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: 12),
            Text('正在接入人工客服…', style: TextStyle(fontSize: 13, color: _sub)),
          ],
        ),
      );
    }
    if (_initError != null && _messages.isEmpty) {
      return _buildError(_initError!);
    }
    if (_messages.isEmpty) {
      return const Center(
        child: Text(
          '暂无消息，请留言描述您的问题，客服会尽快回复',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: _sub),
        ),
      );
    }

    // 正序展示（从顶部开始排）：顶部为加载更早消息指示器，消息由旧到新排列
    final leading = _loadingMore ? 1 : 0;
    final total = _messages.length + leading;
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      itemCount: total,
      itemBuilder: (context, index) {
        if (leading == 1 && index == 0) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        // _messages 为倒序存储（0 最新）：显示时反转为旧 → 新
        final msgIndex = _messages.length - 1 - (index - leading);
        final msg = _messages[msgIndex];
        // 更早的一条在 msgIndex+1，用于判断是否连续同一发送方
        final prev =
            msgIndex + 1 < _messages.length ? _messages[msgIndex + 1] : null;
        final continuous = prev != null &&
            prev.senderType == msg.senderType &&
            prev.isImage == msg.isImage &&
            prev.isVoice == msg.isVoice;
        return _MessageItem(
          message: msg,
          continuous: continuous,
          avatarUrl: userState.avatarUrl,
          userName: userState.username,
        );
      },
    );
  }

  Widget _buildError(String message) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: _tagBg,
            ),
            alignment: Alignment.center,
            child: const Icon(Icons.wifi_off_rounded,
                size: 28, color: _pinkText),
          ),
          const SizedBox(height: 14),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: _sub)),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _bootstrap,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_brand, _accent]),
                borderRadius: BorderRadius.circular(20),
              ),
              // 用 Center(widthFactor: 1) 而不是 Container.alignment，
              // 避免按钮被撑到整行宽
              child: const Center(
                widthFactor: 1,
                child: Text('重新连接',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    if (_closed) {
      return Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: _divider)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '会话已结束，客服将无法继续收到您的留言',
                  style: TextStyle(fontSize: 13, color: _sub),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _bootstrap,
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [_brand, _accent]),
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: const Center(
                    widthFactor: 1,
                    child: Text(
                      '重新开始会话',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _divider)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              // 高度由 TextField 自己撑：isCollapsed + 上下各 10 内边距，
              // 单行正好 40 与发送按钮等高。
              child: Container(
                constraints: const BoxConstraints(minHeight: 40, maxHeight: 104),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F1EF),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: TextField(
                  controller: _inputCtrl,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: const TextStyle(fontSize: 14, height: 1.4, color: _ink),
                  decoration: InputDecoration(
                    hintText: '请描述您遇到的问题，客服会尽快回复',
                    hintStyle: const TextStyle(fontSize: 13, color: _sub),
                    // TDesign 主题默认给输入框加了下划线，需逐状态关掉
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _sending ? null : () => _send(),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [_brand, _accent]),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.arrow_upward_rounded,
                        size: 20, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单条消息：客服/系统/自己气泡、时间、头像；支持 text / image / voice。
class _MessageItem extends StatelessWidget {
  const _MessageItem({
    required this.message,
    required this.continuous,
    this.avatarUrl,
    this.userName = '我',
  });

  final ChatMessage message;
  final bool continuous;
  final String? avatarUrl;
  final String userName;

  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF7F6370);
  static const Color _accent = Color(0xFFB48CA3);

  @override
  Widget build(BuildContext context) {
    final isMine = message.isMine;
    final time = _formatTime(message.createTime);
    // 客服消息的发送方昵称统一展示为「在线客服」（后端历史数据可能仍返回「AI客服」）；
    // 系统消息保留原样（如「系统消息」）。
    final senderLabel = message.isSystem
        ? message.senderName
        : normalizeServiceName(message.senderName);

    final content = _buildContent();
    final bubble = Column(
      crossAxisAlignment:
          isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (!isMine && !continuous && senderLabel.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              senderLabel,
              style: const TextStyle(fontSize: 10, color: _sub),
            ),
          ),
        _bubble(isMine: isMine, continuous: continuous, child: content),
        if (time.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
            child: Text(time,
                style: const TextStyle(fontSize: 10, color: _sub)),
          ),
      ],
    );

    // 气泡最大占屏宽 72%，靠 Row 的对齐控制左右，避免被 Spacer 挤成半宽
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.72;
    return Padding(
      padding: EdgeInsets.only(top: continuous ? 4 : 10, bottom: 2),
      child: Row(
        mainAxisAlignment:
            isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isMine) ...[
            _AgentAvatar(isSystem: message.isSystem),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBubbleWidth),
              child: bubble,
            ),
          ),
          if (isMine) ...[
            const SizedBox(width: 10),
            _MyAvatar(url: avatarUrl, name: userName),
          ],
        ],
      ),
    );
  }

  Widget _buildContent() {
    final isMine = message.isMine;
    if (message.isImage) {
      if (message.content.startsWith('http')) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            message.content,
            width: 160,
            height: 160,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox(
              width: 120,
              height: 60,
              child: Center(
                child: Icon(Icons.broken_image_outlined,
                    size: 22, color: _sub),
              ),
            ),
          ),
        );
      }
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.image_outlined, size: 16, color: _sub),
          SizedBox(width: 6),
          Text('图片消息', style: TextStyle(fontSize: 14, color: _sub)),
        ],
      );
    }
    if (message.isVoice) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.graphic_eq_rounded,
              size: 16, color: isMine ? Colors.white : _brand),
          const SizedBox(width: 6),
          Text(
            '语音消息',
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: isMine ? Colors.white : _ink,
            ),
          ),
        ],
      );
    }
    return Text(
      message.content,
      style: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: isMine ? Colors.white : _ink,
      ),
    );
  }

  Widget _bubble({
    required bool isMine,
    required bool continuous,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: isMine ? null : Colors.white,
        gradient:
            isMine ? const LinearGradient(colors: [_brand, _accent]) : null,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(!isMine && !continuous ? 4 : 16),
          bottomRight: Radius.circular(isMine && !continuous ? 4 : 16),
        ),
        boxShadow: isMine
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF8E6B84).withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: child,
    );
  }

  String _formatTime(DateTime? time) {
    if (time == null) return '';
    final dt = time.toLocal();
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final sameDay = dt.year == now.year &&
        dt.month == now.month &&
        dt.day == now.day;
    return sameDay ? '$hh:$mm' : '${dt.month}/${dt.day} $hh:$mm';
  }
}

/// 客服/系统头像：品牌渐变圆 + 图标。
class _AgentAvatar extends StatelessWidget {
  const _AgentAvatar({this.isSystem = false});

  final bool isSystem;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isSystem
            ? null
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7F6370), Color(0xFFB48CA3)],
              ),
        color: isSystem ? const Color(0xFFEFE6EA) : null,
      ),
      alignment: Alignment.center,
      child: Icon(
        isSystem ? Icons.campaign_outlined : Icons.support_agent,
        size: 19,
        color: isSystem ? const Color(0xFF8F7A83) : Colors.white,
      ),
    );
  }
}

/// 自己的头像：网络头像优先，否则品牌色圆 + 昵称首字。
class _MyAvatar extends StatelessWidget {
  const _MyAvatar({this.url, this.name = '我'});

  final String? url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final u = url;
    final first = name.runes.isEmpty
        ? '我'
        : String.fromCharCode(name.runes.first);
    return Container(
      width: 34,
      height: 34,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFF1E7EA),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: (u != null && u.startsWith('http'))
          ? Image.network(
              u,
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _initial(first),
            )
          : _initial(first),
    );
  }

  Widget _initial(String first) {
    return Text(first,
        style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF7F6370)));
  }
}

/// 对话历史底部弹层（P08）：CS-07 游标分页列出历史会话，点击查看该会话消息。
class _SessionHistorySheet extends StatefulWidget {
  const _SessionHistorySheet();

  @override
  State<_SessionHistorySheet> createState() => _SessionHistorySheetState();
}

class _SessionHistorySheetState extends State<_SessionHistorySheet> {
  final List<ChatSessionItem> _items = [];
  String? _cursor;
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = true}) async {
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
        _cursor = null;
        _hasMore = true;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    final res = await ChatApi.getSessions(
      cursor: refresh ? null : _cursor,
      pageSize: 20,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res.isSuccess) {
        final page = ChatSessionsPage.fromJson(res.data);
        if (refresh) {
          _items
            ..clear()
            ..addAll(page.list);
        } else {
          _items.addAll(page.list);
        }
        _cursor = page.nextCursor;
        _hasMore = page.hasMore && page.nextCursor != null;
        _error = null;
      } else if (refresh) {
        _error = res.message.isEmpty ? '会话历史加载失败' : res.message;
      }
    });
  }

  void _openItem(ChatSessionItem item) {
    final id = item.idInt;
    if (id <= 0) return;
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SessionHistoryViewPage(
          sessionId: id,
          title: item.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.72;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '对话历史',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF3D2E33),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: Color(0xFFA89EA2),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1EAE4)),
            Flexible(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_error != null && _items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!,
                  style: const TextStyle(
                      fontSize: 13, color: Color(0xFFA89EA2))),
              const SizedBox(height: 10),
              TextButton(onPressed: _load, child: const Text('重新加载')),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Text(
            '暂无历史会话',
            style: TextStyle(fontSize: 13, color: Color(0xFFA89EA2)),
          ),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      itemCount: _items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          if (_hasMore) {
            return Center(
              child: TextButton(
                onPressed: _loadingMore ? null : () => _load(refresh: false),
                child: Text(_loadingMore ? '加载中…' : '加载更多'),
              ),
            );
          }
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: Text(
                '没有更多了',
                style: TextStyle(fontSize: 11, color: Color(0xFFA89EA2)),
              ),
            ),
          );
        }
        final item = _items[index];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openItem(item),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9F5F3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        normalizeServiceName(item.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF3D2E33),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: Color(0xFFA89EA2),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      item.lastMsgAt != null
                          ? _fmtHistoryTime(item.lastMsgAt!)
                          : '',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFA89EA2),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${item.msgCount} 条消息',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFA89EA2),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _fmtHistoryTime(DateTime t) {
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${p2(t.month)}-${p2(t.day)} '
        '${p2(t.hour)}:${p2(t.minute)}';
  }
}

/// 历史会话消息回溯页：CS-03 拉取该会话消息，仅查看（不提供输入栏）。
class _SessionHistoryViewPage extends StatefulWidget {
  const _SessionHistoryViewPage({
    required this.sessionId,
    required this.title,
  });

  final int sessionId;
  final String title;

  @override
  State<_SessionHistoryViewPage> createState() =>
      _SessionHistoryViewPageState();
}

class _SessionHistoryViewPageState extends State<_SessionHistoryViewPage> {
  static const Color _bg = Color(0xFFF7F2ED);
  final ScrollController _scrollCtrl = ScrollController();
  final List<ChatMessage> _messages = [];
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      // 正序列表：更早的消息在顶部，滚到顶部附近时加载更多
      if (_scrollCtrl.hasClients &&
          _scrollCtrl.position.pixels <= 80 &&
          _hasMore &&
          !_loadingMore &&
          _messages.isNotEmpty) {
        _load(loadMore: true);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool loadMore = false}) async {
    double oldMaxExtent = 0;
    if (loadMore) {
      setState(() => _loadingMore = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (_scrollCtrl.hasClients) {
        oldMaxExtent = _scrollCtrl.position.maxScrollExtent;
      }
    }
    final page = loadMore ? _page + 1 : 1;
    final res = await ChatApi.getMessages(
      sessionId: widget.sessionId,
      page: page,
      size: 20,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res.isSuccess) {
        final list = res.data is List
            ? (res.data as List)
                .whereType<Map>()
                .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : <ChatMessage>[];
        if (loadMore) {
          _messages.addAll(list);
        } else {
          _messages
            ..clear()
            ..addAll(list);
        }
        _page = page;
        _hasMore = list.length >= 20;
        _error = null;
      } else if (!loadMore) {
        _error = res.message.isEmpty ? '消息加载失败' : res.message;
      }
    });
    if (loadMore) _keepScrollAfterPrepend(oldMaxExtent);
    if (!loadMore && _messages.isNotEmpty) {
      // 打开历史会话后标记已读
      ChatApi.markRead(widget.sessionId);
    }
  }

  /// 顶部追加更早消息后，保持当前可视位置不跳变（正序列表）。
  void _keepScrollAfterPrepend(double oldMaxExtent) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final position = _scrollCtrl.position;
      final delta = position.maxScrollExtent - oldMaxExtent;
      if (delta <= 0) return;
      final target =
          (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
      _scrollCtrl.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final userState = context.watch<UserState>();
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: CircleTopBar(
          title: normalizeServiceName(widget.title),
          inAppBar: true,
        ),
        body: _buildBody(userState),
      ),
    );
  }

  Widget _buildBody(UserState userState) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_error != null && _messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!,
                style: const TextStyle(
                    fontSize: 13, color: Color(0xFFA89EA2))),
            TextButton(onPressed: _load, child: const Text('重新加载')),
          ],
        ),
      );
    }
    if (_messages.isEmpty) {
      return const Center(
        child: Text(
          '暂无消息',
          style: TextStyle(fontSize: 13, color: Color(0xFFA89EA2)),
        ),
      );
    }
    // 正序展示（从顶部开始排）：顶部为加载更早消息指示器，消息由旧到新排列
    final leading = _loadingMore ? 1 : 0;
    final total = _messages.length + leading;
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      itemCount: total,
      itemBuilder: (context, index) {
        if (leading == 1 && index == 0) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        // _messages 为倒序存储（0 最新）：显示时反转为旧 → 新
        final msgIndex = _messages.length - 1 - (index - leading);
        final msg = _messages[msgIndex];
        // 更早的一条在 msgIndex+1，用于判断是否连续同一发送方
        final prev =
            msgIndex + 1 < _messages.length ? _messages[msgIndex + 1] : null;
        final continuous = prev != null &&
            prev.senderType == msg.senderType &&
            prev.isImage == msg.isImage &&
            prev.isVoice == msg.isVoice;
        return _MessageItem(
          message: msg,
          continuous: continuous,
          avatarUrl: userState.avatarUrl,
          userName: userState.username,
        );
      },
    );
  }
}
