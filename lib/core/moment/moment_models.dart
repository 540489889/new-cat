/// 精彩瞬间列表返回：今日分组（today）+ 往期分页（earlier，游标分页）。
class MomentPage {
  final List<MomentItem> today;
  final List<MomentItem> earlier;

  /// 下一页游标；为空表示没有更多
  final String? cursor;
  final bool hasMore;

  const MomentPage({
    this.today = const [],
    this.earlier = const [],
    this.cursor,
    this.hasMore = false,
  });
}

/// 精彩瞬间数据模型。
///
/// 接口：GET /app/moment/list（真实字段名尚未完全确认，这里按常见写法宽松解析，
/// 页面加载时会把原始 JSON 打到日志里便于核对）。
class MomentItem {
  final int id;

  /// 标题（如「超级神虎进食中」）
  final String title;

  /// 行为标签（如「喝水」「发呆」）
  final String tag;

  /// 封面/图片地址（视频时为视频封面）
  final String imageUrl;

  /// 是否为视频
  final bool video;

  /// 视频地址（仅视频有）
  final String? videoUrl;

  /// 发生时间，用于「今日/更多瞬间」与时间范围筛选
  final DateTime? time;

  const MomentItem({
    required this.id,
    required this.title,
    required this.tag,
    required this.imageUrl,
    this.video = false,
    this.videoUrl,
    this.time,
  });

  factory MomentItem.fromJson(Map<String, dynamic> json) {
    final videoUrl = _firstUrl(
      json['videoUrl'] ?? json['video'] ?? json['mediaUrl'] ?? json['videoPath'],
    );
    final type = _str(
      json['momentType'] ?? json['mediaType'] ?? json['type'],
    ).toLowerCase();
    final isVideo = videoUrl.isNotEmpty || type.contains('video');

    final image = isVideo
        ? _firstUrlFromFields(json, const [
            'coverUrl',
            'cover',
            'poster',
            'thumbnail',
            'imgUrl',
            'image',
            'imageUrl',
            'pic',
            'url',
          ])
        : _firstUrlFromFields(json, const [
            'imgUrl',
            'image',
            'imageUrl',
            'url',
            'pic',
            'pics',
            'images',
            'photoUrls',
            'coverUrl',
            'cover',
            'thumbnail',
          ]);

    final title = _str(
      json['title'] ?? json['desc'] ?? json['description'] ?? json['content'] ??
          json['text'],
    ).trim();
    final tag = _str(
      json['tag'] ?? json['label'] ?? json['behavior'] ?? json['action'] ??
          json['mood'] ?? json['words'] ?? json['category'],
    ).trim();

    return MomentItem(
      id: _asInt(json['momentId'] ?? json['id']),
      title: title,
      tag: tag,
      imageUrl: image,
      video: isVideo,
      videoUrl: videoUrl.isEmpty ? null : videoUrl,
      time: _asDate(
        json['createTime'] ?? json['createAt'] ?? json['createdAt'] ??
            json['happenTime'] ?? json['happenDate'] ?? json['time'] ??
            json['date'],
      ),
    );
  }

  static String _firstUrlFromFields(
    Map<String, dynamic> json,
    List<String> keys,
  ) {
    for (final k in keys) {
      final url = _firstUrl(json[k]);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  /// 兼容字符串 / 数组（取首个非空）/ 对象（url|src|fileUrl...）
  static String _firstUrl(dynamic v) {
    if (v == null) return '';
    if (v is String) return v.trim();
    if (v is List) {
      for (final e in v) {
        final u = _firstUrl(e);
        if (u.isNotEmpty) return u;
      }
      return '';
    }
    if (v is Map) {
      return _firstUrl(
        v['url'] ?? v['src'] ?? v['path'] ?? v['fileUrl'] ?? v['imgUrl'] ??
            v['videoUrl'] ?? v['cover'],
      );
    }
    return '';
  }

  static String _str(dynamic v) {
    if (v == null) return '';
    if (v is List) {
      return v.map(_str).where((e) => e.isNotEmpty).join('·');
    }
    if (v is Map) {
      return _str(v['name'] ?? v['title'] ?? v['value'] ?? v['label'] ?? '');
    }
    return '$v';
  }

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(_str(v).trim()) ?? 0;
  }

  static DateTime? _asDate(dynamic v) {
    if (v is DateTime) return v;
    if (v is int) {
      if (v <= 0) return null;
      final ms = v < 100000000000 ? v * 1000 : v;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    final s = _str(v).trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }
}
