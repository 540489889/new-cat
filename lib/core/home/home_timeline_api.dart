import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../http/api_client.dart';

/// 首页事件时间线接口（对接文档 2026-12-18 版）。
///
/// - `GET /app/home/timeline`：分页事件时间线（家庭维度）
/// - `GET /app/home/timeline/media/{mediaId}/url`：换取视频临时播放地址（5 分钟有效）
class HomeTimelineApi {
  HomeTimelineApi._();

  /// 默认请求的事件类型（不含 `cat_detected`，文档要求需展示时显式传入）。
  static const String defaultEventTypes =
      'drink,refill,battery_low,fault,dispense,litter_visit';

  /// 拉取事件时间线（分页）。
  ///
  /// 请求失败返回 null；成功但无数据返回空页（rows 为空）。
  static Future<HomeTimelinePage?> fetchPage({
    int? homeId,
    String? start,
    String? end,
    String? eventType,
    String? type,
    int pageNum = 1,
    int pageSize = 20,
  }) async {
    final params = <String, dynamic>{
      'pageNum': pageNum,
      'pageSize': pageSize,
      if (homeId != null && homeId > 0) 'homeId': homeId,
      if (start != null && start.isNotEmpty) 'start': start,
      if (end != null && end.isNotEmpty) 'end': end,
      if (eventType != null && eventType.isNotEmpty)
        'eventType': eventType
      else if (type != null && type.isNotEmpty)
        'eventType': type,
    };
    final res = await ApiClient.instance.get(
      '/app/home/timeline',
      queryParams: params,
    );
    debugPrint(
      '[HomeTimeline] /app/home/timeline params=$params '
      'success=${res.isSuccess} code=${res.code} msg=${res.message} '
      'raw=${jsonEncode(res.data)}',
    );
    if (!res.isSuccess) return null;
    return HomeTimelinePage.fromJson(res.data);
  }

  /// 获取时间线视频临时播放地址。
  static Future<HomeTimelineMediaUrlResult> fetchMediaUrl(
    int mediaId, {
    int? homeId,
  }) async {
    final params = <String, dynamic>{
      if (homeId != null && homeId > 0) 'homeId': homeId,
    };
    final res = await ApiClient.instance.get(
      '/app/home/timeline/media/$mediaId/url',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[HomeTimeline] media url mediaId=$mediaId params=$params '
      'success=${res.isSuccess} code=${res.code} msg=${res.message} '
      'raw=${jsonEncode(res.data)}',
    );
    if (!res.isSuccess) {
      return HomeTimelineMediaUrlResult.fail(res.message);
    }
    final map = res.asMap;
    final url = map['url']?.toString() ?? '';
    if (url.isEmpty) {
      return HomeTimelineMediaUrlResult.fail('视频地址为空');
    }
    return HomeTimelineMediaUrlResult.ok(
      url: url,
      expiresAt: map['expiresAt']?.toString(),
    );
  }
}

/// 时间线分页结果：`PageResultVo<HomeTimelineEventVo>`。
class HomeTimelinePage {
  const HomeTimelinePage({this.rows = const [], this.total = 0});

  final List<HomeTimelineEvent> rows;
  final int total;

  factory HomeTimelinePage.fromJson(dynamic raw) {
    if (raw is List) {
      final rows = raw
          .whereType<Map>()
          .map((e) => HomeTimelineEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return HomeTimelinePage(rows: rows, total: rows.length);
    }
    if (raw is! Map) return const HomeTimelinePage();
    final map = Map<String, dynamic>.from(raw);
    final list = map['rows'] ?? map['list'] ?? map['records'];
    final rows = (list is List ? list : const [])
        .whereType<Map>()
        .map((e) => HomeTimelineEvent.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final totalRaw = map['total'];
    final total = totalRaw is num
        ? totalRaw.toInt()
        : (int.tryParse('$totalRaw') ?? rows.length);
    return HomeTimelinePage(rows: rows, total: total);
  }
}

/// 时间线事件：`HomeTimelineEventVo`。
class HomeTimelineEvent {
  const HomeTimelineEvent({
    this.eventId = '',
    this.deviceSn = '',
    this.deviceType = '',
    this.eventType = '',
    this.occurredAt = '',
    this.description = '',
    this.media,
    this.payload = const HomeTimelinePayload(),
  });

  final String eventId;
  final String deviceSn;
  final String deviceType;
  final String eventType;

  /// 东八区 `yyyy-MM-dd HH:mm:ss`。
  final String occurredAt;

  /// 服务端生成的中文描述，直接展示。
  final String description;

  /// 事件录像信息，无可用录像时为 null。
  final HomeTimelineMedia? media;
  final HomeTimelinePayload payload;

  /// 时间展示：取 `HH:mm`。
  String get timeLabel {
    final m = RegExp(r'(\d{2}:\d{2})').firstMatch(occurredAt);
    return m?.group(1) ?? occurredAt;
  }

  factory HomeTimelineEvent.fromJson(Map<String, dynamic> json) {
    final mediaRaw = json['media'];
    final payloadRaw = json['payload'];
    return HomeTimelineEvent(
      eventId: json['eventId']?.toString() ?? '',
      deviceSn: json['deviceSn']?.toString() ?? '',
      deviceType: json['deviceType']?.toString() ?? '',
      eventType: json['eventType']?.toString() ?? '',
      occurredAt: json['occurredAt']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      media: mediaRaw is Map
          ? HomeTimelineMedia.fromJson(Map<String, dynamic>.from(mediaRaw))
          : null,
      payload: payloadRaw is Map
          ? HomeTimelinePayload.fromJson(Map<String, dynamic>.from(payloadRaw))
          : const HomeTimelinePayload(),
    );
  }
}

/// 事件录像信息：`HomeTimelineMediaVo`。
class HomeTimelineMedia {
  const HomeTimelineMedia({
    this.mediaId = 0,
    this.preview = '',
    this.duration = 0,
  });

  /// 录像编号（点击播放时传给播放地址接口）。
  final int mediaId;

  /// 视频封面预览图 HTTPS 地址（最长有效 24 小时，不要长期缓存）。
  final String preview;

  /// 视频时长（秒）。
  final int duration;

  bool get hasPreview => preview.isNotEmpty;

  String get durationLabel {
    final total = duration > 0 ? duration : 0;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  factory HomeTimelineMedia.fromJson(Map<String, dynamic> json) {
    final idRaw = json['mediaId'] ?? json['id'];
    final dRaw = json['duration'];
    return HomeTimelineMedia(
      mediaId: idRaw is num
          ? idRaw.toInt()
          : (int.tryParse('$idRaw') ?? 0),
      preview: json['preview']?.toString() ?? '',
      duration: dRaw is num ? dRaw.round() : (int.tryParse('$dRaw') ?? 0),
    );
  }
}

/// 事件业务载荷：`HomeTimelinePayloadVo`（当前 UI 不直接依赖，保留供后续扩展）。
class HomeTimelinePayload {
  const HomeTimelinePayload({
    this.petId,
    this.duration,
    this.confidence,
    this.trigger,
    this.bin,
    this.portion,
    this.error,
    this.recognizedId,
  });

  final String? petId;
  final double? duration;
  final double? confidence;
  final String? trigger;
  final String? bin;
  final double? portion;
  final String? error;
  final String? recognizedId;

  factory HomeTimelinePayload.fromJson(Map<String, dynamic> json) {
    double? d(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v');
    String? s(dynamic v) => v?.toString();
    return HomeTimelinePayload(
      petId: s(json['petId']),
      duration: d(json['duration']),
      confidence: d(json['confidence']),
      trigger: s(json['trigger']),
      bin: s(json['bin']),
      portion: d(json['portion']),
      error: s(json['error']),
      recognizedId: s(json['recognizedId']),
    );
  }
}

/// 视频临时播放地址结果：`HomeTimelineMediaUrlVo`。
class HomeTimelineMediaUrlResult {
  const HomeTimelineMediaUrlResult._({
    required this.isSuccess,
    required this.message,
    required this.url,
    this.expiresAt,
  });

  final bool isSuccess;
  final String message;
  final String url;
  final String? expiresAt;

  factory HomeTimelineMediaUrlResult.ok({
    required String url,
    String? expiresAt,
  }) => HomeTimelineMediaUrlResult._(
    isSuccess: true,
    message: '成功',
    url: url,
    expiresAt: expiresAt,
  );

  factory HomeTimelineMediaUrlResult.fail([String? msg]) =>
      HomeTimelineMediaUrlResult._(
        isSuccess: false,
        message: msg ?? '获取视频播放地址失败，请稍后重试',
        url: '',
      );
}

/// 设备类别展示文案。
String homeDeviceTypeLabel(String type) {
  switch (type.toLowerCase()) {
    case 'waterer':
      return '饮水器';
    case 'feeder':
      return '喂食器';
    case 'litterbox':
      return '猫砂盆';
    default:
      return type.isEmpty ? '设备' : type;
  }
}

/// 事件类型展示文案。
String homeEventTypeLabel(String type) {
  switch (type.toLowerCase()) {
    case 'drink':
      return '饮水';
    case 'refill':
      return '补水';
    case 'battery_low':
      return '低电量';
    case 'fault':
      return '设备故障';
    case 'dispense':
      return '出粮';
    case 'litter_visit':
      return '如厕';
    case 'cat_detected':
      return '猫咪检测';
    default:
      return type.isEmpty ? '事件' : type;
  }
}
