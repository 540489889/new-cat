import 'package:flutter/foundation.dart';

import '../http/api_client.dart';

/// 健康域接口封装（HLT-01 ~ HLT-07、HLT-14/15，以及 /care/** 关联接口 HLT-08~13/16）。
class HealthApi {
  HealthApi._();

  // ---------------------------------------------------------------- HLT-01
  /// 健康 Tab 首屏聚合。
  static Future<HealthOverviewResult> fetchOverview({
    int? petId,
    String? weekStart,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    if (weekStart != null && weekStart.isNotEmpty) params['weekStart'] = weekStart;
    final res = await ApiClient.instance.get(
      '/app/health/overview',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/overview params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthOverviewResult.fail(res.message);
    return HealthOverviewResult.ok(HealthOverview.fromJson(res.asMap));
  }

  // ---------------------------------------------------------------- HLT-02
  /// 体征/历史数据趋势页。
  static Future<HealthApiResult<VitalsPageData>> fetchVitals(
    String metric, {
    int? petId,
    String range = '7d',
    String? granularity,
  }) async {
    final params = <String, dynamic>{'range': range};
    if (petId != null && petId > 0) params['petId'] = petId;
    if (granularity != null && granularity.isNotEmpty) {
      params['granularity'] = granularity;
    }
    final res = await ApiClient.instance.get(
      '/app/health/vitals/$metric',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/health/vitals/$metric params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) {
      return HealthApiResult.fail(res.message);
    }
    return HealthApiResult.ok(VitalsPageData.fromJson(res.asMap));
  }

  // ---------------------------------------------------------------- HLT-03
  /// 手动体征记录。
  static Future<HealthApiResult<VitalRecord>> createVitalRecord(
    String metric, {
    required double value,
    String? occurredAt,
    String? remark,
  }) async {
    final body = <String, dynamic>{'value': value};
    if (occurredAt != null && occurredAt.isNotEmpty) {
      body['occurredAt'] = occurredAt;
    }
    if (remark != null && remark.isNotEmpty) body['remark'] = remark;
    final res = await ApiClient.instance.post(
      '/app/health/vitals/$metric/record',
      body: body,
    );
    debugPrint(
      '[Health] POST /app/health/vitals/$metric/record body=$body '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(VitalRecord.fromJson(
      res.asMap.isEmpty ? {'value': value} : res.asMap,
    ));
  }

  // ---------------------------------------------------------------- HLT-04
  /// 今日 6 指标卡。
  static Future<HealthApiResult<List<LatestMetric>>> fetchTodayMetrics({
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/today',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/today params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    final raw = res.data;
    final list = raw is List
        ? raw
            .whereType<Map>()
            .map((e) => LatestMetric.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <LatestMetric>[];
    return HealthApiResult.ok(list);
  }

  // ---------------------------------------------------------------- HLT-05
  /// 近期异常列表（分页）。
  static Future<HealthApiResult<PagedResult<HealthAnomaly>>> fetchAnomalies({
    int? petId,
    String status = 'ALL',
    int pageNum = 1,
    int pageSize = 10,
  }) async {
    final params = <String, dynamic>{
      'status': status,
      'pageNum': pageNum,
      'pageSize': pageSize,
    };
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/anomalies',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/health/anomalies params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(PagedResult.fromJson(
      res.data,
      HealthAnomaly.fromJson,
    ));
  }

  // ---------------------------------------------------------------- HLT-06
  /// 异常详情。
  static Future<HealthApiResult<HealthAnomaly>> fetchAnomalyDetail(
    int anomalyId,
  ) async {
    final res = await ApiClient.instance.get('/app/health/anomalies/$anomalyId');
    debugPrint(
      '[Health] /app/health/anomalies/$anomalyId '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthAnomaly.fromJson(res.asMap));
  }

  // ---------------------------------------------------------------- HLT-07
  /// 标记异常已处理（幂等，无 body）。
  static Future<HealthApiResult<HealthAnomaly>> handleAnomaly(
    int anomalyId,
  ) async {
    final res = await ApiClient.instance.post(
      '/app/health/anomalies/$anomalyId/handle',
    );
    debugPrint(
      '[Health] POST /app/health/anomalies/$anomalyId/handle '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthAnomaly.fromJson(res.asMap));
  }

  // ---------------------------------------------------------------- HLT-14
  /// 健康报告列表（分页）。
  static Future<HealthApiResult<PagedResult<HealthReport>>> fetchReports({
    int? petId,
    String? type,
    int pageNum = 1,
    int pageSize = 10,
  }) async {
    final params = <String, dynamic>{'pageNum': pageNum, 'pageSize': pageSize};
    if (petId != null && petId > 0) params['petId'] = petId;
    if (type != null && type.isNotEmpty) params['type'] = type;
    final res = await ApiClient.instance.get(
      '/app/health/reports',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/health/reports params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(PagedResult.fromJson(
      res.data,
      HealthReport.fromJson,
    ));
  }

  // ---------------------------------------------------------------- HLT-15
  /// 健康报告详情。
  static Future<HealthApiResult<HealthReportDetail>> fetchReportDetail(
    int reportId,
  ) async {
    final res = await ApiClient.instance.get('/app/health/reports/$reportId');
    debugPrint(
      '[Health] /app/health/reports/$reportId '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthReportDetail.fromJson(res.asMap));
  }

  // ------------------------------------------------- HLT-08 ~ HLT-13 / 16
  /// 护理提醒列表（分页）。
  static Future<HealthApiResult<PagedResult<CareReminder>>> fetchCareReminders({
    int? petId,
    String? category,
    String? status,
    int pageNum = 1,
    int pageSize = 10,
  }) async {
    final params = <String, dynamic>{'pageNum': pageNum, 'pageSize': pageSize};
    if (petId != null && petId > 0) params['petId'] = petId;
    if (category != null && category.isNotEmpty) params['category'] = category;
    if (status != null && status.isNotEmpty) params['status'] = status;
    final res = await ApiClient.instance.get(
      '/app/care/reminders',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/care/reminders params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(PagedResult.fromJson(
      res.data,
      CareReminder.fromJson,
    ));
  }

  /// 创建护理提醒。
  static Future<HealthApiResult<CareReminder>> createCareReminder(
    Map<String, dynamic> body,
  ) async {
    final res = await ApiClient.instance.post('/app/care/reminders', body: body);
    debugPrint(
      '[Health] POST /app/care/reminders body=$body '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(CareReminder.fromJson(res.asMap));
  }

  /// 编辑护理提醒。
  static Future<HealthApiResult<CareReminder>> updateCareReminder(
    int reminderId,
    Map<String, dynamic> body,
  ) async {
    final res = await ApiClient.instance.put(
      '/app/care/reminders/$reminderId',
      body: body,
    );
    debugPrint(
      '[Health] PUT /app/care/reminders/$reminderId body=$body '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(CareReminder.fromJson(res.asMap));
  }

  /// 删除护理提醒（软删）。
  static Future<HealthApiResult<void>> deleteCareReminder(int reminderId) async {
    final res = await ApiClient.instance.delete(
      '/app/care/reminders/$reminderId',
    );
    debugPrint(
      '[Health] DELETE /app/care/reminders/$reminderId '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    return res.isSuccess
        ? HealthApiResult.ok(null)
        : HealthApiResult.fail(res.message);
  }

  /// 提醒打卡完成（生成护理记录 + 周期自动续期）。
  static Future<HealthApiResult<void>> completeCareReminder(
    int reminderId,
  ) async {
    final res = await ApiClient.instance.post(
      '/app/care/reminders/$reminderId/complete',
    );
    debugPrint(
      '[Health] POST /app/care/reminders/$reminderId/complete '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    return res.isSuccess
        ? HealthApiResult.ok(null)
        : HealthApiResult.fail(res.message);
  }

  /// 护理记录列表（分页）。
  static Future<HealthApiResult<PagedResult<CareRecord>>> fetchCareRecords({
    int? petId,
    String? careType,
    int pageNum = 1,
    int pageSize = 10,
  }) async {
    final params = <String, dynamic>{'pageNum': pageNum, 'pageSize': pageSize};
    if (petId != null && petId > 0) params['petId'] = petId;
    if (careType != null && careType.isNotEmpty) params['careType'] = careType;
    final res = await ApiClient.instance.get(
      '/app/care/records',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/care/records params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(PagedResult.fromJson(
      res.data,
      CareRecord.fromJson,
    ));
  }

  /// 手动添加护理记录。
  static Future<HealthApiResult<CareRecord>> createCareRecord(
    Map<String, dynamic> body,
  ) async {
    final res = await ApiClient.instance.post('/app/care/records', body: body);
    debugPrint(
      '[Health] POST /app/care/records body=$body '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(CareRecord.fromJson(res.asMap));
  }
}

/// 通用健康接口结果。
class HealthApiResult<T> {
  HealthApiResult._({
    required this.isSuccess,
    required this.message,
    this.data,
  });

  final bool isSuccess;
  final String message;
  final T? data;

  factory HealthApiResult.ok(T? data) =>
      HealthApiResult._(isSuccess: true, message: '成功', data: data);

  factory HealthApiResult.fail([String? msg]) => HealthApiResult._(
    isSuccess: false,
    message: msg ?? '请求失败',
  );
}

/// 分页响应 `{rows, total}`。
class PagedResult<T> {
  const PagedResult({this.rows = const [], this.total = 0});

  final List<T> rows;
  final int total;

  factory PagedResult.fromJson(
    dynamic raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is List) {
      final list = raw
          .whereType<Map>()
          .map((e) => fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return PagedResult(rows: list, total: list.length);
    }
    if (raw is! Map) return PagedResult<T>();
    final map = Map<String, dynamic>.from(raw);
    dynamic listRaw;
    for (final k in const ['rows', 'list', 'records', 'items', 'content']) {
      if (map[k] is List) {
        listRaw = map[k];
        break;
      }
    }
    final list = (listRaw is List ? listRaw : const [])
        .whereType<Map>()
        .map((e) => fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final totalRaw = map['total'] ?? map['totalCount'] ?? map['count'];
    final total = totalRaw is num
        ? totalRaw.toInt()
        : (totalRaw is String
              ? (int.tryParse(totalRaw) ?? list.length)
              : list.length);
    return PagedResult(rows: list, total: total);
  }
}

class HealthOverviewResult {
  HealthOverviewResult._({
    required this.isSuccess,
    required this.message,
    this.overview,
  });

  final bool isSuccess;
  final String message;
  final HealthOverview? overview;

  factory HealthOverviewResult.ok(HealthOverview overview) =>
      HealthOverviewResult._(
        isSuccess: true,
        message: '成功',
        overview: overview,
      );

  factory HealthOverviewResult.fail([String? msg]) => HealthOverviewResult._(
    isSuccess: false,
    message: msg ?? '健康概览加载失败',
  );
}

/// `data` 下的通用标签：`{code, text}`。
class HealthTag {
  const HealthTag({this.code = '', this.text = ''});

  final String code;
  final String text;

  factory HealthTag.fromJson(dynamic json) {
    if (json is Map) {
      return HealthTag(
        code: json['code']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
      );
    }
    if (json is String) return HealthTag(text: json);
    return const HealthTag();
  }
}

List<T> _listOf<T>(dynamic raw, T Function(Map<String, dynamic>) fromJson) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

int _intOf(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

int? _intOrNull(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double? _doubleOf(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

/// 按优先级依次尝试的字符串取值。
String _stringOf(Map<String, dynamic> json, List<String> keys) {
  for (final k in keys) {
    final v = json[k];
    if (v != null && v.toString().isNotEmpty) return v.toString();
  }
  return '';
}

// ---------------------------------------------------------------- HLT-01 模型

/// 健康概览整体数据。
class HealthOverview {
  const HealthOverview({
    this.weekly,
    this.weekRange,
    this.latestMetrics = const [],
    this.baselines = const [],
    this.anomalies = const HealthAnomalies(),
    this.reminders = const HealthReminders(),
  });

  final WeeklyOverview? weekly;
  final WeekRange? weekRange;
  final List<LatestMetric> latestMetrics;
  final List<HealthBaseline> baselines;
  final HealthAnomalies anomalies;
  final HealthReminders reminders;

  /// 按指标 code 取基准范围（WATER / FOOD / EXERCISE / WEIGHT ...）。
  HealthBaseline? baselineOf(String metric) {
    for (final b in baselines) {
      if (b.metric == metric) return b;
    }
    return null;
  }

  factory HealthOverview.fromJson(Map<String, dynamic> json) {
    final weeklyRaw = json['weekly'];
    final rangeRaw = json['weekRange'];
    return HealthOverview(
      weekly: weeklyRaw is Map
          ? WeeklyOverview.fromJson(Map<String, dynamic>.from(weeklyRaw))
          : null,
      weekRange: rangeRaw is Map
          ? WeekRange.fromJson(Map<String, dynamic>.from(rangeRaw))
          : null,
      latestMetrics: _listOf(json['latestMetrics'], LatestMetric.fromJson),
      baselines: _listOf(json['baselines'], HealthBaseline.fromJson),
      anomalies: HealthAnomalies.fromJson(json['anomalies']),
      reminders: HealthReminders.fromJson(json['reminders']),
    );
  }
}

/// 本周概览：`weekly`。
class WeeklyOverview {
  const WeeklyOverview({
    this.summary = '',
    this.statusTag = const HealthTag(),
    this.highlights = const [],
    this.reportId,
  });

  final String summary;
  final HealthTag statusTag;
  final List<WeeklyHighlight> highlights;
  final String? reportId;

  factory WeeklyOverview.fromJson(Map<String, dynamic> json) {
    return WeeklyOverview(
      summary: json['summary']?.toString() ?? '',
      statusTag: HealthTag.fromJson(json['statusTag']),
      highlights: _listOf(json['highlights'], WeeklyHighlight.fromJson),
      reportId: json['reportId']?.toString(),
    );
  }
}

/// 本周要点：`{level, text}`，level 如 GOOD / INFO / WARN。
class WeeklyHighlight {
  const WeeklyHighlight({this.level = '', this.text = ''});

  final String level;
  final String text;

  factory WeeklyHighlight.fromJson(Map<String, dynamic> json) {
    return WeeklyHighlight(
      level: json['level']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
    );
  }
}

/// 本周日期范围：`weekRange`。
class WeekRange {
  const WeekRange({this.start = '', this.end = ''});

  final String start;
  final String end;

  factory WeekRange.fromJson(Map<String, dynamic> json) {
    return WeekRange(
      start: json['start']?.toString() ?? '',
      end: json['end']?.toString() ?? '',
    );
  }
}

/// 六指标读数：`MetricValueVo`。
class LatestMetric {
  const LatestMetric({
    this.metric = '',
    this.value,
    this.unit = '',
    this.count,
    this.source = '',
    this.sourceText = '',
    this.targetPercent,
    this.dayDiffPercent,
  });

  final String metric;
  final double? value;
  final String unit;
  final int? count;
  final String source;
  final String sourceText;
  final double? targetPercent;
  final double? dayDiffPercent;

  factory LatestMetric.fromJson(Map<String, dynamic> json) {
    return LatestMetric(
      metric: json['metric']?.toString() ?? '',
      value: _doubleOf(json['value']),
      unit: json['unit']?.toString() ?? '',
      count: _intOrNull(json['count']),
      source: json['source']?.toString() ?? '',
      sourceText: json['sourceText']?.toString() ?? '',
      targetPercent: _doubleOf(json['targetPercent']),
      dayDiffPercent: _doubleOf(json['dayDiffPercent']),
    );
  }
}

/// 指标基准范围：`baselines[]`。
class HealthBaseline {
  const HealthBaseline({
    this.metric = '',
    this.min,
    this.max,
    this.unit = '',
  });

  final String metric;
  final double? min;
  final double? max;
  final String unit;

  factory HealthBaseline.fromJson(Map<String, dynamic> json) {
    return HealthBaseline(
      metric: json['metric']?.toString() ?? '',
      min: _doubleOf(json['min']),
      max: _doubleOf(json['max']),
      unit: json['unit']?.toString() ?? '',
    );
  }
}

/// 近期异常：`anomalies {count, list}`。
class HealthAnomalies {
  const HealthAnomalies({this.count = 0, this.list = const []});

  final int count;
  final List<HealthAnomaly> list;

  factory HealthAnomalies.fromJson(dynamic json) {
    if (json is! Map) return const HealthAnomalies();
    final map = Map<String, dynamic>.from(json);
    final list = _listOf(map['list'], HealthAnomaly.fromJson);
    return HealthAnomalies(
      count: map['count'] == null ? list.length : _intOf(map['count']),
      list: list,
    );
  }
}

/// 单条异常：`AnomalyVo`。
class HealthAnomaly {
  const HealthAnomaly({
    this.anomalyId = '',
    this.title = '',
    this.description = '',
    this.occurredDate = '',
    this.statusTag = const HealthTag(),
    this.type = '',
    this.petId,
    this.deviceId,
    this.relatedActionId,
  });

  final String anomalyId;
  final String title;
  final String description;
  final String occurredDate;
  final HealthTag statusTag;
  final String type;
  final int? petId;
  final String? deviceId;
  final String? relatedActionId;

  int get id => int.tryParse(anomalyId) ?? 0;

  factory HealthAnomaly.fromJson(Map<String, dynamic> json) {
    return HealthAnomaly(
      anomalyId: json['anomalyId']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      occurredDate: json['occurredDate']?.toString() ?? '',
      statusTag: HealthTag.fromJson(json['statusTag']),
      type: json['type']?.toString() ?? '',
      petId: _intOrNull(json['petId']),
      deviceId: json['deviceId']?.toString(),
      relatedActionId: json['relatedActionId']?.toString(),
    );
  }
}

/// 护理提醒：`reminders {count, list, moreCount}`。
class HealthReminders {
  const HealthReminders({
    this.count = 0,
    this.moreCount = 0,
    this.list = const [],
  });

  final int count;
  final int moreCount;
  final List<HealthReminder> list;

  factory HealthReminders.fromJson(dynamic json) {
    if (json is! Map) return const HealthReminders();
    final map = Map<String, dynamic>.from(json);
    final list = _listOf(map['list'], HealthReminder.fromJson);
    final count = map['count'] == null ? list.length : _intOf(map['count']);
    final moreCount = map['moreCount'] == null
        ? (count - list.length).clamp(0, count)
        : _intOf(map['moreCount']);
    return HealthReminders(count: count, moreCount: moreCount, list: list);
  }
}

/// 护理提醒条目：`CareReminderVo`（/care/reminders 列表也复用）。
class HealthReminder {
  const HealthReminder({
    this.reminderId = '',
    this.title = '',
    this.careType = '',
    this.category = '',
    this.dueDate = '',
    this.remark,
    this.repeatRule,
    this.statusTag = const HealthTag(),
  });

  final String reminderId;
  final String title;
  final String careType;
  final String category;
  final String dueDate;
  final String? remark;
  final ReminderRepeatRule? repeatRule;
  final HealthTag statusTag;

  int get id => int.tryParse(reminderId) ?? 0;

  factory HealthReminder.fromJson(Map<String, dynamic> json) {
    final rule = json['repeatRule'];
    return HealthReminder(
      reminderId: json['reminderId']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      careType: json['careType']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      dueDate: json['dueDate']?.toString() ?? '',
      remark: json['remark']?.toString(),
      repeatRule: rule is Map
          ? ReminderRepeatRule.fromJson(Map<String, dynamic>.from(rule))
          : null,
      statusTag: HealthTag.fromJson(json['statusTag']),
    );
  }
}

/// 护理提醒重复规则。
class ReminderRepeatRule {
  const ReminderRepeatRule({this.enabled = false, this.intervalDays});

  final bool enabled;
  final int? intervalDays;

  factory ReminderRepeatRule.fromJson(Map<String, dynamic> json) {
    return ReminderRepeatRule(
      enabled: json['enabled'] == true,
      intervalDays: _intOrNull(json['intervalDays']),
    );
  }
}

// ---------------------------------------------------------------- HLT-02/03 模型

/// 体征/历史数据趋势页数据：`VitalsPageVo`。
class VitalsPageData {
  const VitalsPageData({
    this.metric = '',
    this.unit = '',
    this.points = const [],
    this.highlightValue,
    this.highlightLabel = '',
    this.detail = const VitalDetail(),
    this.records = const [],
    this.recordTotal = 0,
    this.manualRecordEnabled = false,
  });

  final String metric;
  final String unit;
  final List<VitalPoint> points;
  final double? highlightValue;
  final String highlightLabel;
  final VitalDetail detail;
  final List<VitalRecord> records;
  final int recordTotal;
  final bool manualRecordEnabled;

  factory VitalsPageData.fromJson(Map<String, dynamic> json) {
    final chart = json['chart'];
    final chartMap = chart is Map ? Map<String, dynamic>.from(chart) : null;
    final highlight = chartMap?['highlight'];
    final detail = json['detail'];
    final recordsRaw = json['records'];
    final paged = PagedResult.fromJson(recordsRaw, VitalRecord.fromJson);
    return VitalsPageData(
      metric: json['metric']?.toString() ?? '',
      unit: json['unit']?.toString() ?? '',
      points: _listOf(chartMap?['points'], VitalPoint.fromJson),
      highlightValue: highlight is Map ? _doubleOf(highlight['value']) : null,
      highlightLabel:
          highlight is Map ? (highlight['label']?.toString() ?? '') : '',
      detail: detail is Map
          ? VitalDetail.fromJson(Map<String, dynamic>.from(detail))
          : const VitalDetail(),
      records: paged.rows,
      recordTotal: paged.total,
      manualRecordEnabled: json['manualRecordEnabled'] == true,
    );
  }
}

class VitalPoint {
  const VitalPoint({this.date = '', this.value = 0});

  final String date;
  final double value;

  factory VitalPoint.fromJson(Map<String, dynamic> json) {
    return VitalPoint(
      date: json['date']?.toString() ?? '',
      value: _doubleOf(json['value']) ?? 0,
    );
  }
}

/// 今日值 + 周环比 + 健康范围基线。
class VitalDetail {
  const VitalDetail({
    this.current = 0,
    this.currentText = '',
    this.weekDiff = 0,
    this.weekDiffText = '',
    this.baselineMin,
    this.baselineMax,
    this.baselineText = '',
  });

  final double current;
  final String currentText;
  final double weekDiff;
  final String weekDiffText;
  final double? baselineMin;
  final double? baselineMax;
  final String baselineText;

  factory VitalDetail.fromJson(Map<String, dynamic> json) {
    final baseline = json['baseline'];
    final baseMap =
        baseline is Map ? Map<String, dynamic>.from(baseline) : null;
    return VitalDetail(
      current: _doubleOf(json['current']) ?? 0,
      currentText: json['currentText']?.toString() ?? '',
      weekDiff: _doubleOf(json['weekDiff']) ?? 0,
      weekDiffText: json['weekDiffText']?.toString() ?? '',
      baselineMin: baseMap == null ? null : _doubleOf(baseMap['min']),
      baselineMax: baseMap == null ? null : _doubleOf(baseMap['max']),
      baselineText: baseMap?['text']?.toString() ?? '',
    );
  }
}

/// 体征/历史记录行：`VitalRecordVo`。
class VitalRecord {
  const VitalRecord({
    this.recordId = '',
    this.value,
    this.unit = '',
    this.statusTag = const HealthTag(),
    this.source = '',
    this.occurredAt = '',
  });

  final String recordId;
  final double? value;
  final String unit;
  final HealthTag statusTag;
  final String source;
  final String occurredAt;

  factory VitalRecord.fromJson(Map<String, dynamic> json) {
    return VitalRecord(
      recordId: json['recordId']?.toString() ?? '',
      value: _doubleOf(json['value']),
      unit: json['unit']?.toString() ?? '',
      statusTag: HealthTag.fromJson(json['statusTag']),
      source: json['source']?.toString() ?? '',
      occurredAt: json['occurredAt']?.toString() ?? '',
    );
  }
}

// ---------------------------------------------------------------- HLT-14/15 模型

/// 健康报告列表项：`HealthReportVo`。
class HealthReport {
  const HealthReport({
    this.reportId = '',
    this.type = '',
    this.rangeText = '',
    this.generatedAt = '',
  });

  final String reportId;
  final String type;
  final String rangeText;
  final String generatedAt;

  int get id => int.tryParse(reportId) ?? 0;

  factory HealthReport.fromJson(Map<String, dynamic> json) {
    return HealthReport(
      reportId: json['reportId']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      rangeText: json['rangeText']?.toString() ?? '',
      generatedAt: json['generatedAt']?.toString() ?? '',
    );
  }
}

/// 报告结构化段落：`ReportSectionVo`。
class ReportSection {
  const ReportSection({
    this.key = '',
    this.title = '',
    this.content = '',
    this.data = const [],
  });

  final String key;
  final String title;
  final String content;

  /// 仅 `metrics` 段有值。
  final List<LatestMetric> data;

  factory ReportSection.fromJson(Map<String, dynamic> json) {
    return ReportSection(
      key: json['key']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      data: _listOf(json['data'], LatestMetric.fromJson),
    );
  }
}

/// 健康报告详情：`HealthReportDetailVo`。
class HealthReportDetail extends HealthReport {
  const HealthReportDetail({
    super.reportId,
    super.type,
    super.rangeText,
    super.generatedAt,
    this.sections = const [],
  });

  final List<ReportSection> sections;

  factory HealthReportDetail.fromJson(Map<String, dynamic> json) {
    final base = HealthReport.fromJson(json);
    final sections = _listOf(json['sections'], ReportSection.fromJson);
    // 按约定段落顺序展示（overview → metrics → anomaly → advice）
    const order = ['overview', 'metrics', 'anomaly', 'advice'];
    sections.sort((a, b) {
      final ia = order.indexOf(a.key);
      final ib = order.indexOf(b.key);
      return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
    });
    return HealthReportDetail(
      reportId: base.reportId,
      type: base.type,
      rangeText: base.rangeText,
      generatedAt: base.generatedAt,
      sections: sections,
    );
  }
}

// ---------------------------------------------------------------- Care 模型

/// 护理提醒（/care/reminders 列表项，字段容错解析）。
class CareReminder extends HealthReminder {
  const CareReminder({
    super.reminderId,
    super.title,
    super.careType,
    super.category,
    super.dueDate,
    super.remark,
    super.repeatRule,
    super.statusTag,
    this.petId,
  });

  final int? petId;

  factory CareReminder.fromJson(Map<String, dynamic> json) {
    final base = HealthReminder.fromJson(json);
    return CareReminder(
      reminderId: base.reminderId,
      title: base.title,
      careType: base.careType,
      category: base.category,
      dueDate: base.dueDate,
      remark: base.remark,
      repeatRule: base.repeatRule,
      statusTag: base.statusTag,
      petId: _intOrNull(json['petId']),
    );
  }
}

/// 护理记录（/care/records 列表项，字段容错解析）。
class CareRecord {
  const CareRecord({
    this.recordId = '',
    this.title = '',
    this.careType = '',
    this.category = '',
    this.occurredAt = '',
    this.remark = '',
    this.statusTag = const HealthTag(),
    this.source = '',
  });

  final String recordId;
  final String title;
  final String careType;
  final String category;
  final String occurredAt;
  final String remark;
  final HealthTag statusTag;
  final String source;

  factory CareRecord.fromJson(Map<String, dynamic> json) {
    return CareRecord(
      recordId: _stringOf(json, ['recordId', 'id']),
      title: _stringOf(json, ['title', 'reminderTitle', 'careTitle', 'name']),
      careType: _stringOf(json, ['careType', 'type']),
      category: _stringOf(json, ['category']),
      occurredAt: _stringOf(
        json,
        ['occurredAt', 'completedAt', 'recordTime', 'createdAt'],
      ),
      remark: _stringOf(json, ['remark', 'note', 'content']),
      statusTag: HealthTag.fromJson(json['statusTag']),
      source: _stringOf(json, ['source']),
    );
  }
}
