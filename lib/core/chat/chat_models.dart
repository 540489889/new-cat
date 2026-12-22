/// 在线客服（人工客服留言对话）模型，对齐 2026-12-20 接口文档：
///
/// - `GET  /app/chat/session`            获取/创建人工客服留言会话（CS-01）
/// - `POST /app/chat/sendMsg`            发送留言（CS-02）
/// - `POST /app/chat/messages`           消息历史分页（CS-03，倒序）
/// - `POST /app/chat/read`               标记已读（CS-04）
/// - `GET  /app/chat/unread/{sessionId}` 会员侧未读数（CS-05）
/// - `POST /app/chat/close/{sessionId}`  关闭会话（CS-06）
/// - `GET  /app/chat/sessions`           会话历史列表（CS-07，游标分页）
class ChatSession {
  const ChatSession({
    required this.id,
    this.memberId,
    this.agentId,
    this.sessionType = 'manual',
    this.status = 'active',
    this.lastMessage,
    this.unreadCount = 0,
    this.createTime,
    this.updateTime,
  });

  final int id;
  final int? memberId;
  final int? agentId;

  /// `manual` 人工客服（历史数据可能为 `ai`）。
  final String sessionType;

  /// `active` 进行中 / `closed` 已关闭。
  final String status;

  /// 最后一条消息内容。
  final String? lastMessage;

  /// 客服侧未读数（会员侧未读请看 CS-05）。
  final int unreadCount;

  final DateTime? createTime;
  final DateTime? updateTime;

  bool get isActive => status == 'active';

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    return ChatSession(
      id: chatToInt(json['id'] ?? json['sessionId']) ?? 0,
      memberId: chatToInt(json['memberId']),
      agentId: chatToInt(json['agentId']),
      sessionType: (json['sessionType'] ?? 'manual').toString(),
      status: (json['status'] ?? 'active').toString(),
      lastMessage: json['lastMessage']?.toString(),
      unreadCount: chatToInt(json['unreadCount']) ?? 0,
      createTime: chatToTime(json['createTime']),
      updateTime: chatToTime(json['updateTime']),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    this.id = 0,
    this.sessionId = 0,
    required this.senderType,
    this.senderId,
    this.senderName = '',
    this.messageType = 'text',
    required this.content,
    this.source = 'manual',
    this.isRead = 0,
    this.createTime,
  });

  final int id;
  final int sessionId;

  /// `member` 会员本人 / `agent` 人工客服 / `system` 系统消息。
  final String senderType;
  final int? senderId;
  final String senderName;

  /// `text` / `image` / `voice`。
  final String messageType;
  final String content;
  final String source;

  /// 0 未读 / 1 已读。
  final int isRead;
  final DateTime? createTime;

  bool get isMine => senderType == 'member';
  bool get isSystem => senderType == 'system';
  bool get isImage => messageType == 'image';
  bool get isVoice => messageType == 'voice';

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: chatToInt(json['id']) ?? 0,
      sessionId: chatToInt(json['sessionId']) ?? 0,
      senderType: (json['senderType'] ?? 'agent').toString(),
      senderId: chatToInt(json['senderId']),
      senderName: (json['senderName'] ?? '').toString(),
      messageType: (json['messageType'] ?? 'text').toString(),
      content: (json['content'] ?? '').toString(),
      source: (json['source'] ?? 'manual').toString(),
      isRead: chatToInt(json['isRead']) ?? 0,
      createTime: chatToTime(json['createTime']),
    );
  }
}

/// 会话历史条目：`ChatSessionItemVo`。
class ChatSessionItem {
  const ChatSessionItem({
    required this.sessionId,
    this.title = '在线客服',
    this.lastMsgAt,
    this.msgCount = 0,
  });

  /// 字符串数字，如 `"3001"`；调用消息接口时转 int。
  final String sessionId;
  final String title;
  final DateTime? lastMsgAt;
  final int msgCount;

  int get idInt => int.tryParse(sessionId) ?? 0;

  factory ChatSessionItem.fromJson(Map<String, dynamic> json) {
    return ChatSessionItem(
      sessionId: (json['sessionId'] ?? '').toString(),
      title: normalizeServiceName((json['title'] ?? '').toString()),
      lastMsgAt: chatToTime(json['lastMsgAt']),
      msgCount: chatToInt(json['msgCount']) ?? 0,
    );
  }
}

/// 客服显示名归一化：后端历史数据里客服昵称 / 会话标题仍可能是「AI客服」，
/// 前端统一展示为「在线客服」，避免界面继续出现 AI 客服字样。
String normalizeServiceName(String raw, {String fallback = '在线客服'}) {
  final s = raw.trim();
  if (s.isEmpty) return fallback;
  final upper = s.toUpperCase();
  if (upper.contains('AI') || s.contains('智能客服') || s.contains('机器人')) {
    return fallback;
  }
  return s;
}

/// 会话历史游标分页结果：`CursorPageVo<ChatSessionItemVo>`。
class ChatSessionsPage {
  const ChatSessionsPage({
    this.list = const [],
    this.nextCursor,
    this.hasMore = false,
  });

  final List<ChatSessionItem> list;
  final String? nextCursor;
  final bool hasMore;

  factory ChatSessionsPage.fromJson(dynamic raw) {
    if (raw is! Map) return const ChatSessionsPage();
    final map = Map<String, dynamic>.from(raw);
    final listRaw = map['list'];
    final list = (listRaw is List ? listRaw : const [])
        .whereType<Map>()
        .map((e) => ChatSessionItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final next = map['nextCursor']?.toString();
    return ChatSessionsPage(
      list: list,
      nextCursor: (next == null || next.isEmpty) ? null : next,
      hasMore: map['hasMore'] == true,
    );
  }
}

int? chatToInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

/// 解析东八区 `yyyy-MM-dd HH:mm:ss`（也兼容时间戳）。
DateTime? chatToTime(dynamic v) {
  if (v == null) return null;
  if (v is num) {
    final ms = v > 100000000000 ? v.toInt() : v.toInt() * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  final s = v.toString().trim();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s.replaceFirst(' ', 'T'));
}

/// 将 DateTime 格式化为 `yyyy-MM-dd HH:mm:ss`。
String chatFmtDateTime(DateTime dt) {
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} '
      '${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}';
}
