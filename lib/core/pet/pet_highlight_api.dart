import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'pet_highlight.dart';

/// 宠物高光时刻（视频集锦）接口。
///
/// - 列表：GET /app/highlight/list
///   参数：petId（缺省默认宠物）、start/end（yyyy-MM-dd，可空）、pageNum、pageSize
///   响应：data = { rows: [HighlightVo], total }
class PetHighlightApi {
  PetHighlightApi._();

  /// 拉取集锦列表（按创建时间倒序）；请求失败返回 null。
  static Future<List<PetHighlight>?> list({
    int? petId,
    String? start,
    String? end,
    int pageNum = 1,
    int pageSize = 20,
  }) async {
    final query = <String, dynamic>{
      'pageNum': pageNum,
      'pageSize': pageSize,
      if (petId != null && petId > 0) 'petId': petId,
      if (start != null && start.isNotEmpty) 'start': start,
      if (end != null && end.isNotEmpty) 'end': end,
    };
    final res = await ApiClient.instance.get(
      '/app/highlight/list',
      queryParams: query,
    );
    debugPrint(
      '[PetHighlight] list isSuccess=${res.isSuccess} msg=${res.message} '
      'data=${res.data}',
    );
    if (!res.isSuccess) return null;

    final raw = _extractList(res.data);
    final items = <PetHighlight>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        items.add(PetHighlight.fromJson(Map<String, dynamic>.from(e)));
      } catch (err) {
        debugPrint('[PetHighlight] list parse error: $err item=$e');
      }
    }
    return items;
  }

  /// data 约定是 {rows: [], total: n}，同时兼容数组 / 其它分页包裹写法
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
