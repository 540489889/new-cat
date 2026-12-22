import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'memory_models.dart';

/// 创建真实回忆时的单条媒体（后端 TimeCapsuleMediaForm：mediaType + url）。
class MemoryMediaForm {
  /// 是否视频（false = 图片）
  final bool video;
  final String url;

  const MemoryMediaForm({required this.url, this.video = false});

  Map<String, dynamic> toJson() => {
    'mediaType': video ? 'video' : 'image',
    'url': url,
  };
}

/// 真实回忆接口。
///
/// - 列表：GET /app/memory/list
/// - 创建：POST /app/memory/create（petId 可空、content ≤500 字、
///   mediaList 必填：照片 1~9 张 或 视频 1 个，不可混排）
class MemoryApiService {
  MemoryApiService._();

  /// 拉取真实回忆列表；失败或未登录时返回空列表（页面走空态，不抛异常）
  static Future<List<MemoryItem>> list() async {
    final res = await ApiClient.instance.get('/app/memory/list');
    debugPrint(
      '[Memory] /app/memory/list isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return const [];

    // 后端返回 { rows: [...], total: "0" }，同时兼容直接返回数组
    final data = res.data;
    final List raw;
    if (data is List) {
      raw = data;
    } else if (data is Map && data['rows'] is List) {
      raw = data['rows'] as List;
    } else {
      debugPrint('[Memory] unexpected data type: ${data.runtimeType}');
      return const [];
    }
    debugPrint('[Memory] raw[0]=${raw.isNotEmpty ? raw.first : null}');

    final items = <MemoryItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        items.add(MemoryItem.fromJson(Map<String, dynamic>.from(e)));
      } catch (err) {
        debugPrint('[Memory] parse error: $err item=$e');
      }
    }
    // 新的在前；没有时间的排在最后
    items.sort((a, b) {
      final ta = a.time, tb = b.time;
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });
    return items;
  }

  /// 创建一条真实回忆。
  ///
  /// - [petId] 可空（关联 app_pet_user.id）
  /// - [content] 可空，最多 500 字
  /// - [mediaList] 必填：照片 1~9 张，或视频 1 个（二者不可混排）
  static Future<ApiResponse> create({
    int? petId,
    String? content,
    required List<MemoryMediaForm> mediaList,
  }) {
    final body = <String, dynamic>{
      'mediaList': mediaList.map((e) => e.toJson()).toList(),
    };
    if (petId != null && petId > 0) body['petId'] = petId;
    final text = (content ?? '').trim();
    if (text.isNotEmpty) body['content'] = text;
    debugPrint('[Memory] create body=$body');
    return ApiClient.instance.post('/app/memory/create', body: body);
  }

  /// 删除一条真实回忆：DELETE /app/memory/delete/{capsuleId}
  static Future<ApiResponse> delete(int capsuleId) async {
    final res =
        await ApiClient.instance.delete('/app/memory/delete/$capsuleId');
    debugPrint(
      '[Memory] delete id=$capsuleId isSuccess=${res.isSuccess} '
      'msg=${res.message} code=${res.code}',
    );
    return res;
  }
}
