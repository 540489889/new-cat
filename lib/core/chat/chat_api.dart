import '../http/api_client.dart';

/// 在线客服（人工客服留言对话）接口，对接 2026-12-20 新版文档 CS-01 ~ CS-07。
class ChatApi {
  ChatApi._();

  static final ApiClient _api = ApiClient.instance;

  /// CS-01 获取/创建人工客服留言会话：`GET /app/chat/session`。
  static Future<ApiResponse> getSession() {
    return _api.get('/app/chat/session');
  }

  /// CS-02 发送留言消息：`POST /app/chat/sendMsg`。
  ///
  /// body 仅含 `sessionId`、`content`、`messageType`（type/contextType/contextId 已移除）。
  static Future<ApiResponse> sendMessage({
    required int sessionId,
    required String content,
    String messageType = 'text',
  }) {
    return _api.post('/app/chat/sendMsg', body: {
      'sessionId': sessionId,
      'content': content,
      'messageType': messageType,
    });
  }

  /// CS-03 获取会话消息历史：`POST /app/chat/messages`（倒序，最新在前）。
  static Future<ApiResponse> getMessages({
    required int sessionId,
    int page = 1,
    int size = 20,
  }) {
    return _api.post('/app/chat/messages', body: {
      'sessionId': sessionId,
      'page': page,
      'size': size,
    });
  }

  /// CS-04 标记会话消息已读：`POST /app/chat/read`。
  static Future<ApiResponse> markRead(int sessionId) {
    return _api.post('/app/chat/read', body: {'sessionId': sessionId});
  }

  /// CS-05 获取会员侧未读客服回复数：`GET /app/chat/unread/{sessionId}`。
  ///
  /// 返回 `data` 为数字字符串（如 `"2"`）。
  static Future<ApiResponse> getUnread(int sessionId) {
    return _api.get('/app/chat/unread/$sessionId');
  }

  /// CS-06 关闭会话：`POST /app/chat/close/{sessionId}`（无 body）。
  static Future<ApiResponse> closeSession(int sessionId) {
    return _api.post('/app/chat/close/$sessionId');
  }

  /// CS-07 会话历史列表：`GET /app/chat/sessions`（游标分页）。
  static Future<ApiResponse> getSessions({
    String? cursor,
    int pageSize = 20,
  }) {
    final params = <String, dynamic>{'pageSize': pageSize};
    if (cursor != null && cursor.isNotEmpty) params['cursor'] = cursor;
    return _api.get('/app/chat/sessions', queryParams: params);
  }

  /// 解析 CS-05 返回的未读数字字符串。
  static int parseUnread(dynamic data) {
    if (data == null) return 0;
    if (data is int) return data;
    if (data is num) return data.toInt();
    return int.tryParse(data.toString().trim()) ?? 0;
  }
}
