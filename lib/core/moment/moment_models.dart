/// 精彩瞬间列表查询结果（GET /app/moment/list）。
///
/// - [success]：接口是否成功（code=200）；
/// - [message]：失败时为业务错误提示（如「未找到所属家庭」「宠物不存在」）；
///   成功但空页时可能带空态文案（如「宠物尚未同步到IoT平台，暂无精彩瞬间」）；
/// - [items]/[total]：平铺的视频分页列表与总条数。
class MomentQueryResult {
  final bool success;
  final String message;
  final List<MomentItem> items;
  final int total;

  const MomentQueryResult({
    required this.success,
    this.message = '',
    this.items = const [],
    this.total = 0,
  });
}

/// 视频临时播放地址（GET /app/moment/{momentId}/url 的返回）。
///
/// 地址最长有效 5 分钟，播放与下载共用；同一 momentId 可在有效期内内存复用。
class MomentMediaUrl {
  final String url;

  /// 到期时间（东八区 `yyyy-MM-dd HH:mm:ss`），可空
  final DateTime? expiresAt;

  const MomentMediaUrl({required this.url, this.expiresAt});

  /// 是否已过期（无法解析到期时间时按未过期处理，交由播放器/重新请求兜底）
  bool get isExpired {
    final e = expiresAt;
    return e != null && !DateTime.now().isBefore(e);
  }

  factory MomentMediaUrl.fromJson(Map<String, dynamic> json) {
    return MomentMediaUrl(
      url: (json['url'] ?? '').toString().trim(),
      expiresAt: _parseExpiresAt(json['expiresAt']),
    );
  }

  /// 服务端返回东八区无时区时间串（`yyyy-MM-dd HH:mm:ss`），按 +08:00 解析
  static DateTime? _parseExpiresAt(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) {
      if (raw <= 0) return null;
      final ms = raw < 100000000000 ? raw * 1000 : raw;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final iso = s.contains('T') ? s : s.replaceFirst(' ', 'T');
    if (iso.contains('+') || iso.endsWith('Z')) {
      return DateTime.tryParse(iso)?.toLocal();
    }
    return DateTime.tryParse('$iso+08:00')?.toLocal();
  }
}

/// 精彩瞬间视频条目（GET /app/moment/list 的 MomentVo）。
///
/// 列表仅返回视频元数据：`thumbUrl` 为临时封面（最长 24h，不落库），
/// 播放地址需点击时另行调用 `GET /app/moment/{momentId}/url` 获取。
class MomentItem {
  /// 瞬间 ID（iot 媒体编号，数字字符串）；用于换取播放地址 / 删除
  final String momentId;

  /// 媒体类型，固定 `VIDEO`
  final String mediaType;

  /// 标题（上游未下发，恒为 null；展示时用 [displayTitle] 兜底）
  final String? title;

  /// 视频封面预览图（临时签名地址，最长 24h，可空）
  final String? thumbUrl;

  /// 视频时长（秒），可空
  final int durationSec;

  /// 内容标签（上游未下发，当前恒为空）
  final List<String> tags;

  /// 发生时间（东八区 ISO8601 带时区，解析后可 toLocal 展示）
  final DateTime? occurredAt;

  /// 是否已保存到本地相册（服务端无回写，恒为 false，本地维护）
  final bool saved;

  const MomentItem({
    required this.momentId,
    this.mediaType = 'VIDEO',
    this.title,
    this.thumbUrl,
    this.durationSec = 0,
    this.tags = const [],
    this.occurredAt,
    this.saved = false,
  });

  bool get isVideo => mediaType.toUpperCase() == 'VIDEO';

  /// 标题兜底：title 为空时展示「精彩瞬间」
  String get displayTitle {
    final t = (title ?? '').trim();
    return t.isEmpty ? '精彩瞬间' : t;
  }

  /// 时长展示：秒 → `m:ss`（如 32 → `0:32`）
  String get durationLabel {
    final total = durationSec > 0 ? durationSec : 0;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  factory MomentItem.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    final tagList = <String>[];
    if (rawTags is List) {
      for (final e in rawTags) {
        if (e is Map) {
          final name = (e['name'] ?? e['title'] ?? e['tag'] ?? '')
              .toString()
              .trim();
          if (name.isNotEmpty) tagList.add(name);
        } else {
          final s = e.toString().trim();
          if (s.isNotEmpty) tagList.add(s);
        }
      }
    } else if (json['tag'] is String &&
        (json['tag'] as String).trim().isNotEmpty) {
      tagList.add((json['tag'] as String).trim());
    }
    final titleRaw =
        json['title'] ??
        json['content'] ??
        json['desc'] ??
        json['description'] ??
        json['text'];
    final thumbRaw =
        json['thumbUrl'] ??
        json['coverUrl'] ??
        json['cover'] ??
        json['poster'] ??
        json['thumbnail'] ??
        json['imgUrl'] ??
        json['imageUrl'] ??
        json['image'] ??
        json['pic'];
    return MomentItem(
      momentId: (json['momentId'] ?? json['id'] ?? '').toString().trim(),
      mediaType: (json['mediaType'] ?? json['momentType'] ?? 'VIDEO')
          .toString(),
      title: titleRaw?.toString(),
      thumbUrl: (thumbRaw ?? '').toString().trim(),
      durationSec: _asInt(json['durationSec'] ?? json['duration']),
      tags: tagList,
      occurredAt: _asDate(
        json['occurredAt'] ??
            json['createTime'] ??
            json['createdAt'] ??
            json['happenTime'] ??
            json['happenDate'] ??
            json['time'] ??
            json['date'],
      ),
      saved: json['saved'] == true,
    );
  }

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  static DateTime? _asDate(dynamic v) {
    if (v is DateTime) return v;
    if (v is int) {
      if (v <= 0) return null;
      final ms = v < 100000000000 ? v * 1000 : v;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    final s = v?.toString().trim() ?? '';
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }
}
