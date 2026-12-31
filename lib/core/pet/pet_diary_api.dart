import 'package:flutter/foundation.dart';

import '../http/api_client.dart';
import 'pet_diary.dart';

/// 宠物冒险日记接口。
///
/// - 今日日记：GET /app/pet/diaries/latest（可带 petId）
/// - 日记列表：GET /app/pet/diaries/list（可带 petId）
class PetDiaryApi {
  PetDiaryApi._();

  /// 拉取最新一篇日记；没有日记 / 请求失败返回 null（页面据此隐藏卡片）
  static Future<PetDiary?> latest({int? petId}) async {
    final res = await ApiClient.instance.get(
      '/app/pet/diaries/latest',
      queryParams: petId != null && petId > 0 ? {'petId': petId} : null,
    );
    debugPrint(
      '[PetDiary] latest isSuccess=${res.isSuccess} msg=${res.message} '
      'data=${res.data}',
    );
    if (!res.isSuccess) return null;

    final data = res.data;
    Map<String, dynamic>? item;
    if (data is Map) {
      item = Map<String, dynamic>.from(data);
    } else if (data is List && data.isNotEmpty && data.first is Map) {
      item = Map<String, dynamic>.from(data.first as Map);
    }
    if (item == null || item.isEmpty) return null;

    try {
      final diary = PetDiary.fromJson(item);
      // 标题和正文都为空视为无日记
      if (diary.title.isEmpty && diary.summary.isEmpty) return null;
      return diary;
    } catch (err) {
      debugPrint('[PetDiary] parse error: $err item=$item');
      return null;
    }
  }

  /// 日记列表；请求失败返回空列表（页面显示空态）
  static Future<List<PetDiary>> list({int? petId}) async {
    final res = await ApiClient.instance.get(
      '/app/pet/diaries/list',
      queryParams: petId != null && petId > 0 ? {'petId': petId} : null,
    );
    debugPrint(
      '[PetDiary] list isSuccess=${res.isSuccess} msg=${res.message} '
      'data=${res.data}',
    );
    if (!res.isSuccess) return const [];

    final raw = _extractList(res.data);
    final items = <PetDiary>[];
    for (final e in raw) {
      if (e is! Map) continue;
      try {
        final diary = PetDiary.fromJson(Map<String, dynamic>.from(e));
        if (diary.title.isEmpty && diary.summary.isEmpty) continue;
        items.add(diary);
      } catch (err) {
        debugPrint('[PetDiary] list parse error: $err item=$e');
      }
    }
    return items;
  }

  /// 日记详情：`GET /app/pet/diaries/detail/{diaryId}`
  ///
  /// 请求失败 / 无内容返回 null。兼容 data 直接是日记对象，
  /// 或包在 `diary` / `data` 里的结构。
  static Future<PetDiary?> detail(String diaryId) async {
    final id = diaryId.trim();
    if (id.isEmpty) return null;
    final res = await ApiClient.instance.get('/app/pet/diaries/detail/$id');
    debugPrint(
      '[PetDiary] detail id=$id isSuccess=${res.isSuccess} '
      'msg=${res.message} data=${res.data}',
    );
    if (!res.isSuccess) return null;

    dynamic data = res.data;
    if (data is List && data.isNotEmpty) data = data.first;
    if (data is Map) {
      final inner = data['diary'] ?? data['detail'] ?? data['data'];
      // 外层缺正文时向内解包（兼容 { diary: {...} } / { data: {...} }）
      final hasBody =
          data['content'] != null ||
          data['summary'] != null ||
          data['title'] != null;
      if (!hasBody && inner is Map) data = inner;
    }
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    if (map.isEmpty) return null;

    try {
      final diary = PetDiary.fromJson(map);
      if (diary.title.isEmpty && diary.summary.isEmpty) return null;
      return diary;
    } catch (err) {
      debugPrint('[PetDiary] detail parse error: $err item=$map');
      return null;
    }
  }

  /// data 可能是数组，也可能是 {list|rows|records|items|content: [...]} 包裹
  static List<dynamic> _extractList(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in const ['list', 'rows', 'records', 'items', 'content']) {
        final v = data[key];
        if (v is List) return v;
      }
      // 兼容 { data: { list: [] } } 双层包裹
      final inner = data['data'];
      if (inner is List) return inner;
      if (inner is Map) {
        for (final key in const ['list', 'rows', 'records', 'items']) {
          final v = inner[key];
          if (v is List) return v;
        }
      }
    }
    return const [];
  }
}
