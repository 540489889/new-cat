import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'moment_models.dart';

/// 精彩瞬间接口。
///
/// - 列表：GET /app/moment/list
///   参数：petId（可空=家庭内全部视频）、timeRange（TODAY/DAYS7/DAYS30/ALL，
///   缺省 ALL）、pageNum（从 1 开始）、pageSize（1~100，缺省 20）
///   响应：data = { rows: [MomentVo], total }（平铺视频列表，仅 VIDEO）
/// - 播放地址：GET /app/moment/{momentId}/url
///   返回 { url, expiresAt }，最长有效 5 分钟，播放与下载共用
/// - 删除：DELETE /app/moment/{momentId}（重复删除幂等）
class MomentApiService {
  MomentApiService._();

  /// 查询一页精彩瞬间视频（GET /app/moment/list）。
  ///
  /// 失败返回 [MomentQueryResult.success] = false 且带 message（如未找到所属家庭）；
  /// 成功但无数据时 items 为空、message 可能为空态文案（如宠物未同步 IoT）。
  static Future<MomentQueryResult> query({
    int? petId,
    String timeRange = 'ALL',
    int pageNum = 1,
    int pageSize = 20,
  }) async {
    final params = <String, dynamic>{
      'timeRange': timeRange,
      'pageNum': pageNum,
      'pageSize': pageSize,
    };
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/moment/list',
      queryParams: params,
    );
    debugPrint(
      '[Moment] /app/moment/list params=$params isSuccess=${res.isSuccess} '
      'msg=${res.message} data=${res.data}',
    );
    final msg = res.message.trim();
    if (!res.isSuccess) {
      return MomentQueryResult(success: false, message: msg);
    }
    final data = res.data;
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : const <String, dynamic>{};
    final items = _toItems(_extractRows(data));
    final totalRaw = map['total'];
    var total = totalRaw is num
        ? totalRaw.toInt()
        : int.tryParse('${totalRaw ?? ''}') ?? items.length;
    if (total < items.length) total = items.length;
    return MomentQueryResult(
      success: true,
      // ApiClient 在 msg 为空时统一回落「成功」，不能当空态文案用
      message: _isGenericSuccess(msg) ? '' : msg,
      items: items,
      total: total,
    );
  }

  /// 解析列表数据：优先新结构 `{rows, total}`，同时兼容旧结构
  /// `{today: [...], earlier: [...]}` / 直接数组 / 单层嵌套，避免旧版后端
  /// 未升级时前端误判为空数据。
  static List<dynamic> _extractRows(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      if (map['rows'] is List) return map['rows'] as List;
      final out = <dynamic>[];
      void addRaw(dynamic raw) {
        if (raw is List) {
          out.addAll(raw);
          return;
        }
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          for (final k in const [
            'list',
            'rows',
            'records',
            'items',
            'content',
            'moments',
            'data',
          ]) {
            final v = m[k];
            if (v is List) {
              out.addAll(v);
              break;
            }
          }
        }
      }

      addRaw(map['today'] ?? map['todayList'] ?? map['todayMoments']);
      addRaw(map['earlier'] ?? map['earlierList'] ?? map['earlierMoments']);
      if (out.isNotEmpty) return out;
      for (final k in const ['list', 'records', 'items', 'content']) {
        final v = map[k];
        if (v is List) return v;
      }
      final inner = map['data'];
      if (inner != null) return _extractRows(inner);
    }
    return const [];
  }

  /// 通用成功提示（非业务文案）：ApiResponse.ok 兜底「成功」等
  static bool _isGenericSuccess(String msg) {
    final s = msg.trim().toLowerCase();
    return s.isEmpty || s == '成功' || s == 'ok' || s == 'success';
  }

  /// 获取视频临时播放地址（GET /app/moment/{momentId}/url）。
  ///
  /// 成功返回 `data`；失败返回 `error`（服务端映射好的中文提示，
  /// 如「视频不存在」「无权访问该视频」「视频未就绪或已过期」）。
  static Future<({MomentMediaUrl? data, String? error})> fetchPlayUrl(
    String momentId,
  ) async {
    final res = await ApiClient.instance.get('/app/moment/$momentId/url');
    debugPrint(
      '[Moment] /app/moment/$momentId/url isSuccess=${res.isSuccess} '
      'msg=${res.message} data=${res.data}',
    );
    final fallback = res.message.trim().isEmpty
        ? '获取视频播放地址失败，请稍后重试'
        : res.message.trim();
    if (!res.isSuccess) return (data: null, error: fallback);
    final data = res.data;
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : const <String, dynamic>{};
    final media = MomentMediaUrl.fromJson(map);
    if (media.url.isEmpty) return (data: null, error: fallback);
    return (data: media, error: null);
  }

  /// 删除视频（DELETE /app/moment/{momentId}）。
  ///
  /// 重复删除幂等成功；失败返回 `error`（如「无权删除该视频」「视频未就绪，无法删除」）。
  static Future<({bool ok, String? error})> delete(String momentId) async {
    final res = await ApiClient.instance.delete('/app/moment/$momentId');
    debugPrint(
      '[Moment] DELETE /app/moment/$momentId isSuccess=${res.isSuccess} '
      'msg=${res.message}',
    );
    if (res.isSuccess) return (ok: true, error: null);
    final msg = res.message.trim().isEmpty
        ? '删除视频失败，请稍后重试'
        : res.message.trim();
    return (ok: false, error: msg);
  }

  /// 【已下线】手动新增精彩瞬间：POST /app/moment/create
  ///
  /// 服务端已移除该接口（当前不支持手动上传精彩瞬间），仅保留历史代码引用，
  /// 新功能请勿调用。
  static Future<ApiResponse> create({
    int? petId,
    required String mediaType,
    required String url,
    String? coverUrl,
    String? content,
    String? tag,
  }) {
    final body = <String, dynamic>{'mediaType': mediaType, 'url': url};
    if (petId != null && petId > 0) body['petId'] = petId;
    if (coverUrl != null && coverUrl.isNotEmpty) body['coverUrl'] = coverUrl;
    final text = (content ?? '').trim();
    if (text.isNotEmpty) body['content'] = text;
    final tagText = (tag ?? '').trim();
    if (tagText.isNotEmpty) body['tag'] = tagText;
    debugPrint('[Moment] create body=$body');
    return ApiClient.instance.post('/app/moment/create', body: body);
  }

  static List<MomentItem> _toItems(dynamic raw) {
    if (raw is! List) return const [];
    final items = <MomentItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        final m = MomentItem.fromJson(Map<String, dynamic>.from(e));
        if (m.momentId.isEmpty) continue;
        items.add(m);
      } catch (err) {
        debugPrint('[Moment] parse error: $err item=$e');
      }
    }
    return items;
  }
}
