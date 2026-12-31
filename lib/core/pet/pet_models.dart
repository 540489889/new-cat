/// 宠物列表项（首页视频 + 宠物档案编辑共用）。
class PetInfo {
  final int id;
  final String nickname;
  final bool isDefault;
  final Map<String, dynamic>? petUserShow;
  final String headimg;

  // 档案资料（添加/编辑表单回填用）
  final String type; // cat / dog
  final String variety; // 品种
  final String sex; // male / female
  final String sterilization; // y / n
  final String birthday; // yyyy-MM-dd（或 ISO）
  final double weight; // kg

  /// 到家/创建时间（接口 createTime），用于陪伴天数
  final String createTime;

  /// 宠物画像（详情接口 personality 字段：summary + tags）
  final PetPersonality? personality;

  /// 3D 形象展示视频地址（来自 petUserShow，兼容 videoUrl/mediaUrl 等字段名）。
  String get showVideoUrl => videoUrlFromShow(petUserShow);

  /// 3D 形象展示封面图地址（来自 petUserShow，兼容 imgUrl/coverUrl/headimg）。
  String get showCoverUrl => coverUrlFromShow(petUserShow);

  /// 从 petUserShow 中取展示视频地址。
  static String videoUrlFromShow(Map<String, dynamic>? show) {
    if (show == null) return '';
    for (final k in const [
      'videoUrl',
      'mediaUrl',
      'videoPath',
      'video',
      'showVideoUrl',
      'url',
    ]) {
      final v = _asString(show[k]).trim();
      if (v.isNotEmpty && !_looksLikeImage(v)) return v;
    }
    return '';
  }

  /// 从 petUserShow 中取封面图地址。
  static String coverUrlFromShow(Map<String, dynamic>? show) {
    if (show == null) return '';
    for (final k in const [
      'imgUrl',
      'coverUrl',
      'thumbUrl',
      'cover',
      'headimg',
    ]) {
      final v = _asString(show[k]).trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  static bool _looksLikeImage(String url) {
    final u = url.toLowerCase();
    return u.endsWith('.jpg') ||
        u.endsWith('.jpeg') ||
        u.endsWith('.png') ||
        u.endsWith('.webp');
  }

  PetInfo({
    required this.id,
    required this.nickname,
    required this.isDefault,
    this.petUserShow,
    this.headimg = '',
    this.type = '',
    this.variety = '',
    this.sex = '',
    this.sterilization = '',
    this.birthday = '',
    this.weight = 0,
    this.createTime = '',
    this.personality,
  });

  factory PetInfo.fromJson(Map<String, dynamic> json) {
    final petUserShow = _asMap(json['petUserShow']);
    final headimg = _asString(json['headimg']).isNotEmpty
        ? _asString(json['headimg'])
        : _asString(petUserShow?['headimg']);
    return PetInfo(
      id: _asInt(json['id']),
      nickname: _asString(json['nickname']),
      isDefault: _asBool(json['default'] ?? json['isDefault']),
      petUserShow: petUserShow,
      headimg: headimg,
      type: _asString(json['type']),
      variety: _asString(json['variety']),
      sex: _asString(json['sex']),
      sterilization: _asString(json['sterilization']),
      birthday: _asDate(json['birthday']),
      weight: _asDouble(json['weight']),
      createTime: _asDate(json['createTime'] ?? json['togetherTime']),
      personality: json['personality'] is Map
          ? PetPersonality.fromJson(
              Map<String, dynamic>.from(json['personality'] as Map),
            )
          : null,
    );
  }

  // 后端字段类型不完全稳定（id / default / weight 可能是字符串或数字），
  // 直接 as 强转会在个别宠物上抛异常并导致整个列表解析失败、页面全空，
  // 这里统一做宽松解析。

  static Map<String, dynamic>? _asMap(dynamic v) {
    if (v is Map) {
      return v.map((k, val) => MapEntry('$k', val));
    }
    return null;
  }

  static String _asString(dynamic v) => v == null ? '' : '$v';

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(_asString(v).trim()) ?? 0;
  }

  static double _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(_asString(v).trim()) ?? 0;
  }

  static bool _asBool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = _asString(v).trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'y' || s == 'yes';
  }

  /// 生日兼容「字符串日期」与「时间戳（秒/毫秒）」两种返回。
  static String _asDate(dynamic v) {
    if (v is int && v > 0) {
      final ms = v < 100000000000 ? v * 1000 : v;
      return DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String();
    }
    return _asString(v);
  }

  /// 年龄文案（基于 birthday）。
  String get ageLabel {
    if (birthday.isEmpty) return '/';
    final date = DateTime.tryParse(birthday);
    if (date == null) return '/';
    final diff = DateTime.now().difference(date);
    if (diff.inDays <= 0) return '1天';
    if (diff.inDays < 30) return '${diff.inDays}天';
    if (diff.inDays < 365) return '${(diff.inDays / 30).floor()}个月';
    return '${(diff.inDays / 365).floor()}岁';
  }

  /// 性别文案（GG/MM）。
  String get genderLabel => sex == 'male' ? 'GG' : 'MM';

  /// 陪伴天数（按 createTime 起算，当天算第 1 天）；无有效时间返回 null
  int? get companionDays {
    if (createTime.isEmpty) return null;
    final d = DateTime.tryParse(createTime.replaceFirst(' ', 'T'));
    if (d == null) return null;
    final diff = DateTime.now().difference(d).inDays;
    if (diff < 0) return null;
    return diff + 1;
  }
}

/// 宠物画像（/app/pet/detail/{id} 的 personality 字段）。
class PetPersonality {
  final String id;
  final String summary;
  final String analyzedAt;
  final List<PetPersonalityTag> tags;

  const PetPersonality({
    this.id = '',
    this.summary = '',
    this.analyzedAt = '',
    this.tags = const [],
  });

  bool get isEmpty => summary.isEmpty && tags.isEmpty;

  factory PetPersonality.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    final tags = <PetPersonalityTag>[];
    if (rawTags is List) {
      for (final e in rawTags) {
        if (e is Map) {
          try {
            tags.add(
              PetPersonalityTag.fromJson(Map<String, dynamic>.from(e)),
            );
          } catch (_) {
            // 单个标签解析失败不影响其它标签
          }
        }
      }
    }
    return PetPersonality(
      id: _asString(json['id']),
      summary: _asString(json['summary'] ?? json['content'] ?? json['desc'])
          .trim(),
      analyzedAt: _asString(json['analyzedAt'] ?? json['createdAt']),
      tags: tags.where((t) => t.name.isNotEmpty).toList(growable: false),
    );
  }

  static String _asString(dynamic v) => v == null ? '' : '$v';
}

/// 画像标签：key / name / explanation / logo(SVG 字符串)。
class PetPersonalityTag {
  final String key;
  final String name;
  final String explanation;
  final String logo;

  const PetPersonalityTag({
    this.key = '',
    required this.name,
    this.explanation = '',
    this.logo = '',
  });

  factory PetPersonalityTag.fromJson(Map<String, dynamic> json) {
    return PetPersonalityTag(
      key: PetPersonality._asString(json['key']),
      name: PetPersonality._asString(json['name'] ?? json['title']).trim(),
      explanation: PetPersonality._asString(
        json['explanation'] ?? json['desc'] ?? json['description'],
      ).trim(),
      logo: PetPersonality._asString(json['logo'] ?? json['icon']).trim(),
    );
  }
}

/// 宠物数字分身形象（来自 GET /app/pet/queryAvatar/{petId}）。
///
/// 仅当数字分身 status=ready 时 data 有值；`action` / `mediaUrl` 两个旧单动作
/// 字段恒为 null，前端以 `videos` 为准（可能为空或少于 5 个动作）。
class PetUserShow {
  final int petId;
  final String imgUrl;
  final List<PetUserShowVideo> videos;

  const PetUserShow({
    required this.petId,
    required this.imgUrl,
    this.videos = const [],
  });

  factory PetUserShow.fromJson(Map<String, dynamic> json) {
    final rawVideos = json['videos'];
    final videos = rawVideos is List
        ? rawVideos
            .whereType<Map>()
            .map((e) => PetUserShowVideo.fromJson(Map<String, dynamic>.from(e)))
            .where((v) => v.action.isNotEmpty && v.mediaUrl.isNotEmpty)
            .toList()
        : <PetUserShowVideo>[];
    final petId = json['petId'];
    return PetUserShow(
      petId: petId is num ? petId.toInt() : (int.tryParse('$petId') ?? 0),
      imgUrl: json['imgUrl']?.toString() ?? '',
      videos: videos,
    );
  }
}

/// 单个可播放动作及视频地址。
class PetUserShowVideo {
  final String action;
  final String mediaUrl;

  const PetUserShowVideo({required this.action, required this.mediaUrl});

  factory PetUserShowVideo.fromJson(Map<String, dynamic> json) {
    return PetUserShowVideo(
      action: json['action']?.toString() ?? '',
      mediaUrl: json['mediaUrl']?.toString() ?? '',
    );
  }
}

/// 宠物展示信息（来自 /app/pet/show/{id}）。
class PetShow {
  final String? mediaUrl; // 顶部视频地址
  final String? imgUrl; // 视频缺失时的封面图地址
  final List<String> words; // 宠物心情/状态短句

  PetShow({this.mediaUrl, this.imgUrl, this.words = const []});

  factory PetShow.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'];
    final words = rawWords is List
        ? rawWords.map((e) => e.toString()).toList()
        : <String>[];
    return PetShow(
      mediaUrl: json['mediaUrl'] as String?,
      imgUrl: json['imgUrl'] as String?,
      words: words,
    );
  }
}
