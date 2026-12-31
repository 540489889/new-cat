/// 宠物冒险日记（今日日记）：GET /app/pet/diaries/latest
///
/// 后端字段名以实际返回为准，这里做宽松解析；拿到未知结构时
/// [PetDiaryApi.latest] 会打印原始 JSON 便于核对。
class PetDiary {
  /// 日记 id（detail 接口 `/pet/diaries/detail/{diaryId}` 需要）
  final String id;
  final String title;
  final String summary;

  /// 一句话气泡（如「今天活力满满」），展示为首个标签
  final String bubble;
  final String? coverUrl;

  /// 日记配图列表（photoUrls / photos / images），首张同时作为封面
  final List<String> photoUrls;

  /// 周龄（第 N 周），后端没给就为空
  final int? week;
  final DateTime? time;

  /// 原始状态（published / draft / ...）
  final String status;

  /// 是否已生成完成（用于「已更新」/「生成中」标签）
  final bool updated;

  const PetDiary({
    this.id = '',
    required this.title,
    required this.summary,
    this.bubble = '',
    this.coverUrl,
    this.photoUrls = const [],
    this.week,
    this.time,
    this.status = '',
    this.updated = true,
  });

  String get weekLabel => week == null ? '' : '第$week周';

  String get timeLabel {
    final t = time;
    if (t == null) return '';
    String two(int v) => v < 10 ? '0$v' : '$v';
    return '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  /// 真实返回示例：
  /// ```json
  /// {
  ///   "diaryId": "dia-1005",
  ///   "petId": "101",
  ///   "title": "小白的12月14日冒险",
  ///   "content": "今天小白在阳台追了很久的光斑…",
  ///   "bubble": "今天活力满满",
  ///   "date": "2026-12-14",
  ///   "createdAt": "2026-12-14 08:00:00",
  ///   "status": "published",
  ///   "photoUrls": ["https://...jpg"]
  /// }
  /// ```
  factory PetDiary.fromJson(Map<String, dynamic> json) {
    final rawStatus = _asString(json['status']).trim();
    final photos = _photoList(json);
    return PetDiary(
      id: _asString(json['diaryId'] ?? json['diary_id'] ?? json['id']).trim(),
      title: _asString(json['title'] ?? json['theme'] ?? json['name']).trim(),
      summary: _asString(
        json['content'] ?? json['summary'] ?? json['text'] ?? json['desc'],
      ).trim(),
      bubble: _asString(json['bubble'] ?? json['tag'] ?? json['tip']).trim(),
      coverUrl: photos.isNotEmpty ? photos.first : _cover(json),
      photoUrls: photos,
      week: _asIntOrNull(
        json['week'] ?? json['weekNo'] ?? json['weekNum'] ?? json['weekAge'],
      ),
      // 优先用精确到秒的 createdAt，兜底 updateTime / date
      time: _asDate(
        json['createdAt'] ??
            json['updateTime'] ??
            json['createTime'] ??
            json['date'] ??
            json['time'],
      ),
      status: rawStatus,
      // 后端给了明确的 updated 字段就用它，否则 published 视为已完成
      updated: json['updated'] != null || json['isUpdated'] != null
          ? _asBool(json['updated'] ?? json['isUpdated'])
          : (rawStatus.isEmpty ? true : rawStatus == 'published'),
    );
  }

  /// 图片列表：photoUrls / photos / images 兼容字符串或对象项
  static List<String> _photoList(Map<String, dynamic> json) {
    final photos =
        json['photoUrls'] ??
        json['photo_urls'] ??
        json['photos'] ??
        json['images'];
    final out = <String>[];
    if (photos is List) {
      for (final p in photos) {
        final url = _photoUrl(p);
        if (url.isNotEmpty) out.add(url);
      }
    }
    return out;
  }

  /// 封面：photoUrls 取首张，兼容其它单图字段
  static String? _cover(Map<String, dynamic> json) {
    final photos = _photoList(json);
    if (photos.isNotEmpty) return photos.first;
    final candidates = [
      json['coverUrl'],
      json['cover'],
      json['imgUrl'],
      json['image'],
      json['thumbnail'],
      json['pic'],
    ];
    for (final c in candidates) {
      final url = _photoUrl(c);
      if (url.isNotEmpty) return url;
    }
    return null;
  }

  /// 图片项可能是字符串，也可能是 {url: ...} / {fileUrl: ...} 对象
  static String _photoUrl(dynamic v) {
    if (v is Map) {
      return _asString(v['url'] ?? v['fileUrl'] ?? v['src']).trim();
    }
    return _asString(v).trim();
  }

  static String _asString(dynamic v) => v == null ? '' : '$v';

  static int? _asIntOrNull(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(_asString(v));
  }

  static bool _asBool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = _asString(v).trim().toLowerCase();
    // 后端常见：1/0、y/n、true/false、或状态字符串
    if (s == '1' || s == 'y' || s == 'true' || s == 'done' || s == 'finished') {
      return true;
    }
    if (s == '0' || s == 'n' || s == 'false' || s == 'pending') return false;
    return true;
  }

  static DateTime? _asDate(dynamic v) {
    if (v is DateTime) return v;
    if (v is int) {
      if (v <= 0) return null;
      final ms = v < 100000000000 ? v * 1000 : v;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    final s = _asString(v).trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }
}
