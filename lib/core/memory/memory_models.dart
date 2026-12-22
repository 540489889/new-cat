/// 真实回忆数据模型。
///
/// 后端 `/app/memory/list` 返回的单项结构字段名不完全确定，
/// 这里按常见写法做宽松解析，并保留 [MemoryItem.fromJson] 里的原始 JSON
/// 便于排查（页面加载首条时会把原文打到日志）。
class MemoryMedia {
  final String url;

  /// 视频封面（图片为空）
  final String? cover;
  final bool video;

  const MemoryMedia({required this.url, this.cover, this.video = false});
}

class MemoryItem {
  final int id;

  /// 发生时间，用于展示 MM-dd / HH:mm 与倒序
  final DateTime? time;

  /// 一句描述
  final String text;

  final List<MemoryMedia> medias;

  const MemoryItem({
    required this.id,
    required this.time,
    required this.text,
    required this.medias,
  });

  bool get hasVideo => medias.any((m) => m.video);
  bool get hasImage => medias.any((m) => !m.video);

  String get dateLabel {
    final t = time;
    if (t == null) return '--';
    return '${_two(t.month)}-${_two(t.day)}';
  }

  String get timeLabel {
    final t = time;
    if (t == null) return '';
    return '${_two(t.hour)}:${_two(t.minute)}';
  }

  static String _two(int v) => v < 10 ? '0$v' : '$v';

  factory MemoryItem.fromJson(Map<String, dynamic> json) {
    return MemoryItem(
      // 后端主键叫 memoryId（字符串）
      id: _asInt(json['memoryId'] ?? json['id']),
      time: _asDate(
        json['createTime'] ??
            json['date'] ??
            json['happenTime'] ??
            json['happenDate'] ??
            json['time'],
      ),
      text: _asString(
        json['content'] ??
            json['desc'] ??
            json['description'] ??
            json['text'] ??
            json['remark'] ??
            json['title'],
      ).trim(),
      medias: _parseMedias(json),
    );
  }

  /// 媒体列表：兼容数组字段与单个 video/img 字段
  static List<MemoryMedia> _parseMedias(Map<String, dynamic> json) {
    const listKeys = [
      'medias',
      'mediaList',
      'imgs',
      'images',
      'imgUrls',
      'files',
      'pics',
      'photos',
      'urls',
      'resources',
      'media',
    ];
    for (final key in listKeys) {
      final v = json[key];
      if (v is List && v.isNotEmpty) {
        final list = v
            .map(_mediaFrom)
            .where((m) => m.url.isNotEmpty)
            .toList(growable: false);
        if (list.isNotEmpty) return list;
      }
    }
    // 单条视频
    final video = _asString(json['videoUrl'] ?? json['video']);
    if (video.isNotEmpty) {
      final cover = _asString(
        json['cover'] ?? json['videoCover'] ?? json['poster'] ?? json['imgUrl'],
      );
      return [
        MemoryMedia(
          url: video,
          cover: cover.isEmpty ? null : cover,
          video: true,
        ),
      ];
    }
    // 单张图片
    final img = _asString(
      json['imgUrl'] ?? json['img'] ?? json['pic'] ?? json['url'],
    );
    if (img.isNotEmpty) return [MemoryMedia(url: img)];
    return const [];
  }

  static MemoryMedia _mediaFrom(dynamic e) {
    if (e is String) {
      return MemoryMedia(url: e, video: _isVideoUrl(e));
    }
    if (e is Map) {
      final m = Map<String, dynamic>.from(e);
      final url = _asString(
        m['url'] ??
            m['src'] ??
            m['path'] ??
            m['fileUrl'] ??
            m['imgUrl'] ??
            m['videoUrl'],
      );
      final cover = _asString(
        m['thumbUrl'] ??
            m['cover'] ??
            m['poster'] ??
            m['thumbnail'] ??
            m['imgUrl'],
      );
      final type = _asString(m['mediaType'] ?? m['type']).toLowerCase();
      final isVideo = type.contains('video') || _isVideoUrl(url);
      return MemoryMedia(
        url: url,
        // 视频没有封面时留空（页面走占位 + 播放标）；
        // 图片则用自身 url
        cover: cover.isEmpty ? (isVideo ? null : url) : cover,
        video: isVideo,
      );
    }
    return const MemoryMedia(url: '');
  }

  static bool _isVideoUrl(String url) {
    if (url.isEmpty) return false;
    return RegExp(r'\.(mp4|mov|m4v)(\?|$)', caseSensitive: false).hasMatch(url);
  }

  static String _asString(dynamic v) => v == null ? '' : '$v';

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(_asString(v)) ?? 0;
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
