import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'agent_activity.dart';

/// 首页 Agent 动态流接口。
///
/// `GET /app/agent/feed`：无查询参数，返回当前用户所属家庭的动态列表
/// （按发生时间倒序、不分页全量返回）；请求失败返回 null。
class AgentFeedApi {
  AgentFeedApi._();

  static Future<List<AgentActivity>?> list() async {
    final res = await ApiClient.instance.get('/app/agent/feed');
    debugPrint(
      '[AgentFeed] success=${res.isSuccess} code=${res.code} '
      'msg=${res.message} raw=${jsonEncode(res.data)}',
    );
    if (!res.isSuccess) return null;

    final raw = _extractList(res.data);
    final items = <AgentActivity>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        items.add(AgentActivity.fromJson(Map<String, dynamic>.from(e)));
      } catch (err) {
        debugPrint('[AgentFeed] parse error: $err item=$e');
      }
    }
    return items;
  }

  /// data 约定是数组，同时兼容 {rows/list/...: []} 包裹写法
  static List<dynamic> _extractList(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in const ['rows', 'list', 'records', 'items', 'content']) {
        final v = data[key];
        if (v is List) return v;
      }
      final inner = data['data'];
      if (inner is List) return inner;
      if (inner is Map) {
        for (final key in const ['rows', 'list', 'records', 'items']) {
          final v = inner[key];
          if (v is List) return v;
        }
      }
    }
    return const [];
  }
}
