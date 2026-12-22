/// 今日集锦条目（后端 `/app/highlight/list` 返回的 `HighlightVo`）。
class PetHighlight {
  final String highlightId;
  final String petId;
  final String title;
  final String thumbUrl;
  final String url;
  final int durationSec;
  final List<String> tags;
  final String createdAt;

  const PetHighlight({
    required this.highlightId,
    required this.petId,
    required this.title,
    required this.thumbUrl,
    required this.url,
    required this.durationSec,
    required this.tags,
    required this.createdAt,
  });

  /// 时长展示：秒 → `m:ss`（如 32 → `0:32`）
  String get durationLabel {
    final total = durationSec > 0 ? durationSec : 0;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// 时间展示：`yyyy-MM-dd HH:mm:ss` → `yyyy-MM-dd HH:mm`
  String get dateLabel {
    final raw = createdAt.trim();
    if (raw.isEmpty) return '';
    return raw.length >= 16 ? raw.substring(0, 16) : raw;
  }

  factory PetHighlight.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    return PetHighlight(
      highlightId: json['highlightId']?.toString() ?? '',
      petId: json['petId']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      thumbUrl: (json['thumbUrl'] ?? json['coverUrl'] ?? '').toString(),
      url: (json['url'] ?? json['videoUrl'] ?? '').toString(),
      durationSec: _asInt(json['durationSec'] ?? json['duration']),
      tags: rawTags is List
          ? rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const [],
      createdAt: (json['createdAt'] ?? json['createTime'] ?? '').toString(),
    );
  }

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }
}
