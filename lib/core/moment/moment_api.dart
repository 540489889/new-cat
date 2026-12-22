import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'moment_models.dart';

/// 精彩瞬间接口。
///
/// - 列表：GET /app/moment/list
///   参数（对齐后端 MomentQueryForm）：
///   - `petId`：宠物 ID，缺省取当前默认宠物
///   - `mediaType`：ALL / PHOTO / VIDEO（缺省 ALL）
///   - `timeRange`：TODAY / DAYS7 / DAYS30 / ALL（缺省 ALL）；
///     除 TODAY 外的范围只返回往期数据，今日数据在 today 分组单独呈现
///   - `cursor`：分页游标（首页传空）
///   - `pageSize`：每页条数（缺省 20）
class MomentApiService {
  MomentApiService._();

  /// 查询一页精彩瞬间；失败返回 null（页面保留现状/走空态，不抛异常）
  static Future<MomentPage?> query({
    int? petId,
    String mediaType = 'ALL',
    String timeRange = 'ALL',
    String? cursor,
    int pageSize = 20,
  }) async {
    final params = <String, dynamic>{
      'mediaType': mediaType,
      'timeRange': timeRange,
      'pageSize': pageSize,
    };
    if (petId != null && petId > 0) params['petId'] = petId;
    if (cursor != null && cursor.trim().isNotEmpty) {
      params['cursor'] = cursor.trim();
    }
    final res = await ApiClient.instance.get(
      '/app/moment/list',
      queryParams: params,
    );
    debugPrint(
      '[Moment] /app/moment/list params=$params isSuccess=${res.isSuccess} '
      'msg=${res.message} data=${res.data}',
    );
    if (!res.isSuccess) return null;
    return _parsePage(res.data);
  }

  /// 新增一条精彩瞬间：POST /app/moment/create
  ///
  /// 媒体先用 `/app/user/file/upload` 上传拿 URL 再提交；
  /// 参数命名对齐截图查询表单：`petId`、`mediaType`（PHOTO / VIDEO）。
  /// 请求体与返回都会打日志，字段名如有出入以真实后端为准调整。
  static Future<ApiResponse> create({
    int? petId,
    required String mediaType,
    required String url,
    String? coverUrl,
    String? content,
    String? tag,
  }) {
    final body = <String, dynamic>{
      'mediaType': mediaType,
      'url': url,
    };
    if (petId != null && petId > 0) body['petId'] = petId;
    if (coverUrl != null && coverUrl.isNotEmpty) body['coverUrl'] = coverUrl;
    final text = (content ?? '').trim();
    if (text.isNotEmpty) body['content'] = text;
    final tagText = (tag ?? '').trim();
    if (tagText.isNotEmpty) body['tag'] = tagText;
    debugPrint('[Moment] create body=$body');
    return ApiClient.instance.post('/app/moment/create', body: body);
  }

  static MomentPage _parsePage(dynamic data) {
    if (data is List) {
      return MomentPage(today: const [], earlier: _toItems(data));
    }
    if (data is! Map) {
      return const MomentPage();
    }
    final map = Map<String, dynamic>.from(data);

    final todayRaw = map['today'] ?? map['todayList'] ?? map['todayMoments'];
    dynamic earlierRaw =
        map['earlier'] ?? map['earlierList'] ?? map['earlierMoments'];
    if (earlierRaw == null) {
      for (final k in const ['list', 'rows', 'records', 'items', 'content']) {
        if (map[k] is List) {
          earlierRaw = map[k];
          break;
        }
      }
    }

    // 分页字段可能在顶层，也可能在 earlier 对象内
    dynamic cursorRaw = map['cursor'] ?? map['nextCursor'] ?? map['cursorId'] ??
        map['next'];
    dynamic hasMoreRaw = map['hasMore'] ?? map['hasNext'] ?? map['has_next'];

    List<MomentItem> earlier;
    if (earlierRaw is Map) {
      final m = Map<String, dynamic>.from(earlierRaw);
      earlier = _toItems(
        m['list'] ?? m['rows'] ?? m['records'] ?? m['items'] ??
            m['content'] ?? m['moments'] ?? m['data'],
      );
      cursorRaw ??= m['cursor'] ?? m['nextCursor'] ?? m['cursorId'] ?? m['next'];
      hasMoreRaw ??= m['hasMore'] ?? m['hasNext'];
    } else {
      earlier = _toItems(earlierRaw);
    }

    final cursor = cursorRaw == null ? '' : '$cursorRaw'.trim();
    final hasMore = hasMoreRaw == null
        ? cursor.isNotEmpty
        : (hasMoreRaw == true ||
            hasMoreRaw == 1 ||
            '$hasMoreRaw'.toLowerCase() == 'true');

    return MomentPage(
      today: _toItems(todayRaw),
      earlier: earlier,
      cursor: cursor.isEmpty ? null : cursor,
      hasMore: hasMore,
    );
  }

  static List<MomentItem> _toItems(dynamic raw) {
    if (raw is! List) return const [];
    final items = <MomentItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        final m = MomentItem.fromJson(Map<String, dynamic>.from(e));
        // 没有任何可用内容的条目直接丢弃
        if (m.imageUrl.isEmpty && m.title.isEmpty && m.tag.isEmpty) continue;
        items.add(m);
      } catch (err) {
        debugPrint('[Moment] parse error: $err item=$e');
      }
    }
    return items;
  }
}
