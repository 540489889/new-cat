import 'package:flutter/foundation.dart';

import '../http/api_client.dart';

/// 健康域接口封装（对接《健康接口前端对接文档》2026-12-30 版）。
///
/// - 首屏：/health/weekly + /health/today + /health/anomalies + /care/reminders 组合
/// - 体重：/health/vitals/weight/{current,chart,records} + record / 修改 / 删除
/// - 报告：/health/reports、/health/reports/{reportId}
/// - 异常：/health/anomalies、/health/anomalies/{anomalyId}、/ignore
/// - 护理：/care/reminders、/care/records（写操作带 version 乐观锁）
class HealthApi {
  HealthApi._();

  /// 健康 Tab 首屏数据：4 个接口并行请求，各块独立判空，失败隔离。
  static Future<HomeHealthData> fetchHomeData({int? petId}) async {
    final results = await Future.wait<Object?>([
      fetchWeekly(petId: petId),
      fetchTodayMetrics(petId: petId),
      fetchAnomalies(petId: petId, pageSize: 2),
      fetchCareReminders(petId: petId, pageSize: 3),
    ]);
    final weekly = results[0] as HealthApiResult<WeeklyReport>;
    final today = results[1] as HealthApiResult<List<LatestMetric>>;
    final anomalies = results[2] as HealthApiResult<PagedResult<HealthAnomaly>>;
    final care = results[3] as HealthApiResult<PagedResult<CareReminder>>;
    return HomeHealthData(
      weekly: weekly.isSuccess ? weekly.data : null,
      todayMetrics: today.isSuccess ? (today.data ?? const []) : const [],
      anomalies: anomalies.isSuccess ? (anomalies.data?.rows ?? const []) : const [],
      anomalyTotal: anomalies.isSuccess ? (anomalies.data?.total ?? 0) : 0,
      careReminders: care.isSuccess ? (care.data?.rows ?? const []) : const [],
      careTotal: care.isSuccess ? (care.data?.total ?? 0) : 0,
    );
  }

  // ------------------------------------------------ 接口1 本周健康（最新周报）
  /// `GET /app/health/weekly`，无周报时 data=null（非错误）。
  static Future<HealthApiResult<WeeklyReport>> fetchWeekly({
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/weekly',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/weekly params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    final raw = res.data;
    if (raw is! Map || raw.isEmpty) return HealthApiResult.ok(null);
    return HealthApiResult.ok(
      WeeklyReport.fromJson(Map<String, dynamic>.from(raw)),
    );
  }

  // ------------------------------------------- 接口4-1 当前体重 + 周环比
  /// `GET /app/health/vitals/weight/current`，无体重记录时 data=null。
  static Future<HealthApiResult<VitalDetail>> fetchWeightCurrent({
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/vitals/weight/current',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/vitals/weight/current params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    final raw = res.data;
    if (raw is! Map || raw.isEmpty) return HealthApiResult.ok(null);
    return HealthApiResult.ok(
      VitalDetail.fromJson(Map<String, dynamic>.from(raw)),
    );
  }

  // ------------------------------------------- 接口4-2 体重历史折线图
  /// `GET /app/health/vitals/weight/chart`。
  static Future<HealthApiResult<VitalsChart>> fetchWeightChart({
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
      '/app/health/vitals/weight/chart',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/health/vitals/weight/chart params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(VitalsChart.fromJson(res.asMap));
  }

  // ------------------------------------------- 接口4-3 体重变化记录列表
  /// `GET /app/health/vitals/weight/records`。
  static Future<HealthApiResult<PagedResult<VitalRecord>>> fetchWeightRecords({
    int? petId,
    int pageNum = 1,
    int pageSize = 20,
  }) async {
    final params = <String, dynamic>{'pageNum': pageNum, 'pageSize': pageSize};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/vitals/weight/records',
      queryParams: params,
    );
    debugPrint(
      '[Health] /app/health/vitals/weight/records params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(PagedResult.fromJson(
      res.data,
      VitalRecord.fromJson,
    ));
  }

  /// 体征趋势页统一入口：目前 life 仅提供体重，由 4-1/4-2/4-3 组合；
  /// 其余指标（睡眠/如厕/进食/运动）暂不下发，返回空页按空态降级。
  static Future<HealthApiResult<VitalsPageData>> fetchVitals(
    String metric, {
    int? petId,
    String range = '7d',
    String? granularity,
  }) async {
    if (metric.toUpperCase() != 'WEIGHT') {
      return HealthApiResult.ok(VitalsPageData(metric: metric));
    }
    final results = await Future.wait<Object?>([
      fetchWeightCurrent(petId: petId),
      fetchWeightChart(petId: petId, range: range, granularity: granularity),
      fetchWeightRecords(petId: petId),
    ]);
    final current = results[0] as HealthApiResult<VitalDetail>;
    final chart = results[1] as HealthApiResult<VitalsChart>;
    final records = results[2] as HealthApiResult<PagedResult<VitalRecord>>;
    return HealthApiResult.ok(VitalsPageData(
      metric: 'WEIGHT',
      unit: 'kg',
      points: chart.isSuccess ? (chart.data?.points ?? const []) : const [],
      highlightValue: chart.isSuccess ? chart.data?.highlightValue : null,
      highlightLabel:
          chart.isSuccess ? (chart.data?.highlightLabel ?? '') : '',
      detail: current.isSuccess
          ? (current.data ?? const VitalDetail())
          : const VitalDetail(),
      records: records.isSuccess
          ? (records.data?.rows ?? const [])
          : const [],
      recordTotal: records.isSuccess ? (records.data?.total ?? 0) : 0,
      // 体重仅支持手动录入
      manualRecordEnabled: true,
    ));
  }

  // ------------------------------------------- 接口4-4 手动记录体重
  /// `POST /app/health/vitals/{metric}/record`，当前仅支持 WEIGHT。
  static Future<HealthApiResult<VitalRecord>> createVitalRecord(
    String metric, {
    required double value,
    String? occurredAt,
    String? remark,
    int? petId,
  }) async {
    final body = <String, dynamic>{'value': value};
    if (petId != null && petId > 0) body['petId'] = petId;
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

  // ------------------------------------------- 接口4-5 修改体重记录
  /// `PUT /app/health/vitals/weight/records/{recordId}`（带 version 乐观锁）。
  static Future<HealthApiResult<VitalRecord>> updateVitalRecord(
    String recordId, {
    required int version,
    double? value,
    String? occurredAt,
    int? petId,
  }) async {
    final body = <String, dynamic>{'version': version};
    if (value != null) body['value'] = value;
    if (occurredAt != null && occurredAt.isNotEmpty) {
      body['occurredAt'] = occurredAt;
    }
    if (petId != null && petId > 0) body['petId'] = petId;
    final res = await ApiClient.instance.put(
      '/app/health/vitals/weight/records/$recordId',
      body: body,
    );
    debugPrint(
      '[Health] PUT /app/health/vitals/weight/records/$recordId body=$body '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(VitalRecord.fromJson(res.asMap));
  }

  // ------------------------------------------- 接口4-6 删除体重记录
  /// `DELETE /app/health/vitals/weight/records/{recordId}?version=`。
  static Future<HealthApiResult<void>> deleteVitalRecord(
    String recordId, {
    required int version,
    int? petId,
  }) async {
    final params = <String, dynamic>{'version': version};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.delete(
      '/app/health/vitals/weight/records/$recordId',
      queryParams: params,
    );
    debugPrint(
      '[Health] DELETE /app/health/vitals/weight/records/$recordId '
      'params=$params isSuccess=${res.isSuccess} msg=${res.message}',
    );
    return res.isSuccess
        ? HealthApiResult.ok(null)
        : HealthApiResult.fail(res.message);
  }

  // ---------------------------------------------------------------- 接口5
  /// 今日状态 `GET /app/health/today`，返回 MetricValueVo[]。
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
    return HealthApiResult.ok(_listOf(res.data, LatestMetric.fromJson));
  }

  // --------------------------------------------------------------- 接口6-1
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

  // --------------------------------------------------------------- 接口6-2
  /// 异常详情。
  static Future<HealthApiResult<HealthAnomaly>> fetchAnomalyDetail(
    int anomalyId, {
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/anomalies/$anomalyId',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/anomalies/$anomalyId '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthAnomaly.fromJson(res.asMap));
  }

  // --------------------------------------------------------------- 接口6-3
  /// 忽略异常（兼容别名 /handle，仅待处理可忽略）。
  static Future<HealthApiResult<HealthAnomaly>> ignoreAnomaly(
    int anomalyId, {
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.post(
      _withQuery('/app/health/anomalies/$anomalyId/ignore', params),
    );
    debugPrint(
      '[Health] POST /app/health/anomalies/$anomalyId/ignore '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthAnomaly.fromJson(res.asMap));
  }

  /// 兼容旧方法名。
  static Future<HealthApiResult<HealthAnomaly>> handleAnomaly(
    int anomalyId, {
    int? petId,
  }) =>
      ignoreAnomaly(anomalyId, petId: petId);

  // ---------------------------------------------------------------- 接口3
  /// 智能报告列表（分页）。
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

  // ---------------------------------------------------------------- 接口2
  /// 健康报告详情。
  static Future<HealthApiResult<HealthReportDetail>> fetchReportDetail(
    int reportId, {
    int? petId,
  }) async {
    final params = <String, dynamic>{};
    if (petId != null && petId > 0) params['petId'] = petId;
    final res = await ApiClient.instance.get(
      '/app/health/reports/$reportId',
      queryParams: params.isEmpty ? null : params,
    );
    debugPrint(
      '[Health] /app/health/reports/$reportId '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    return HealthApiResult.ok(HealthReportDetail.fromJson(res.asMap));
  }

  // --------------------------------------------- HLT-08 ~ HLT-13 / 16 护理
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

  /// HLT-09 创建护理提醒。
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

  /// HLT-10 编辑护理提醒（body 需回传 version）。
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

  /// HLT-11 取消护理提醒（Query 带 version）。
  static Future<HealthApiResult<void>> deleteCareReminder(
    int reminderId, {
    required int version,
  }) async {
    final res = await ApiClient.instance.delete(
      '/app/care/reminders/$reminderId',
      queryParams: {'version': version},
    );
    debugPrint(
      '[Health] DELETE /app/care/reminders/$reminderId?version=$version '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    return res.isSuccess
        ? HealthApiResult.ok(null)
        : HealthApiResult.fail(res.message);
  }

  /// HLT-12 提醒打卡完成（Query 带 version，可指定 time / nextDate 另建下次待办）。
  static Future<HealthApiResult<CareReminder>> completeCareReminder(
    int reminderId, {
    required int version,
    String? time,
    String? nextDate,
  }) async {
    final params = <String, dynamic>{'version': version};
    if (time != null && time.isNotEmpty) params['time'] = time;
    if (nextDate != null && nextDate.isNotEmpty) params['nextDate'] = nextDate;
    final res = await ApiClient.instance.post(
      _withQuery('/app/care/reminders/$reminderId/complete', params),
    );
    debugPrint(
      '[Health] POST /app/care/reminders/$reminderId/complete params=$params '
      'isSuccess=${res.isSuccess} msg=${res.message}',
    );
    if (!res.isSuccess) return HealthApiResult.fail(res.message);
    final raw = res.data;
    return HealthApiResult.ok(raw is Map && raw.isNotEmpty
        ? CareReminder.fromJson(Map<String, dynamic>.from(raw))
        : null);
  }

  /// HLT-13 护理记录列表（分页）。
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

  /// HLT-16 手动添加护理记录。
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

/// 健康 Tab 首屏聚合数据（4 接口组合，各块独立判空）。
class HomeHealthData {
  const HomeHealthData({
    this.weekly,
    this.todayMetrics = const [],
    this.anomalies = const [],
    this.anomalyTotal = 0,
    this.careReminders = const [],
    this.careTotal = 0,
  });

  final WeeklyReport? weekly;
  final List<LatestMetric> todayMetrics;
  final List<HealthAnomaly> anomalies;
  final int anomalyTotal;
  final List<CareReminder> careReminders;
  final int careTotal;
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

/// 把查询参数拼接到路径上（供不支持 queryParams 的 POST 使用）。
String _withQuery(String path, Map<String, dynamic> params) {
  if (params.isEmpty) return path;
  final pairs = params.entries.map(
    (e) => '${Uri.encodeQueryComponent(e.key)}='
        '${Uri.encodeQueryComponent(e.value.toString())}',
  );
  return '$path?${pairs.join('&')}';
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

// ------------------------------------------------ 接口1 本周健康 WeeklyReportVo

/// 本周健康（最新一份周报）`WeeklyReportVo`。
class WeeklyReport {
  const WeeklyReport({
    this.summary = '',
    this.title = '',
    this.weekRange = const WeekRange(),
    this.advice = '',
    this.statusTag = const HealthTag(),
    this.highlights = const [],
    this.reportId = 0,
  });

  final String summary;
  final String title;
  final WeekRange weekRange;
  final String advice;
  final HealthTag statusTag;
  final List<WeeklyHighlight> highlights;
  final int reportId;

  factory WeeklyReport.fromJson(Map<String, dynamic> json) {
    final range = json['weekRange'];
    return WeeklyReport(
      summary: json['summary']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      weekRange: range is Map
          ? WeekRange.fromJson(Map<String, dynamic>.from(range))
          : const WeekRange(),
      advice: json['advice']?.toString() ?? '',
      statusTag: HealthTag.fromJson(json['statusTag']),
      highlights: _listOf(json['highlights'], WeeklyHighlight.fromJson),
      reportId: _intOf(json['reportId']),
    );
  }
}

/// 本周要点：`{level, text}`，level 如 GOOD / WARN。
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

/// 指标通用读数：`MetricValueVo`。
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

/// 指标基准范围：`MetricBaselineVo`（life 当前恒为 null，保留兼容）。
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

/// 单条异常：`AnomalyVo`。
class HealthAnomaly {
  const HealthAnomaly({
    this.anomalyId = '',
    this.type = '',
    this.status = '',
    this.title = '',
    this.statusTag = const HealthTag(),
    this.description = '',
    this.occurredDate = '',
    this.startDate,
    this.endDate,
    this.value,
    this.baseline,
    this.change,
    this.createdAt,
    this.ignoredAt,
    this.ignoredBy,
    this.petId,
    this.deviceId,
    this.relatedActionId,
  });

  final String anomalyId;
  final String type;
  final String status;
  final String title;
  final HealthTag statusTag;
  final String description;
  final String occurredDate;
  final String? startDate;
  final String? endDate;
  final double? value;
  final double? baseline;
  final double? change;
  final String? createdAt;
  final String? ignoredAt;
  final String? ignoredBy;
  final int? petId;
  final String? deviceId;
  final String? relatedActionId;

  int get id => int.tryParse(anomalyId) ?? 0;

  factory HealthAnomaly.fromJson(Map<String, dynamic> json) {
    return HealthAnomaly(
      anomalyId: json['anomalyId']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      statusTag: HealthTag.fromJson(json['statusTag']),
      description: json['description']?.toString() ?? '',
      occurredDate: json['occurredDate']?.toString() ?? '',
      startDate: json['startDate']?.toString(),
      endDate: json['endDate']?.toString(),
      value: _doubleOf(json['value']),
      baseline: _doubleOf(json['baseline']),
      change: _doubleOf(json['change']),
      createdAt: json['createdAt']?.toString(),
      ignoredAt: json['ignoredAt']?.toString(),
      ignoredBy: json['ignoredBy']?.toString(),
      petId: _intOrNull(json['petId']),
      deviceId: json['deviceId']?.toString(),
      relatedActionId: json['relatedActionId']?.toString(),
    );
  }
}

/// 护理提醒条目：`CareReminderVo`（/care/reminders 列表元素）。
class HealthReminder {
  const HealthReminder({
    this.reminderId = '',
    this.version = 0,
    this.title = '',
    this.careType = '',
    this.category = '',
    this.dueDate = '',
    this.remark,
    this.repeatRule,
    this.statusTag = const HealthTag(),
  });

  final String reminderId;
  final int version;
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
      version: _intOf(json['version']),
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

/// 护理提醒重复规则（life 当前恒为 null 占位）。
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

// ----------------------------------------------- 接口4-1/4-2/4-3 体重模型

/// 体重折线图响应：`VitalsChartVo`。
class VitalsChart {
  const VitalsChart({
    this.points = const [],
    this.highlightValue,
    this.highlightLabel = '',
  });

  final List<VitalPoint> points;
  final double? highlightValue;
  final String highlightLabel;

  factory VitalsChart.fromJson(Map<String, dynamic> json) {
    final highlight = json['highlight'];
    return VitalsChart(
      points: _listOf(json['points'], VitalPoint.fromJson),
      highlightValue: highlight is Map ? _doubleOf(highlight['value']) : null,
      highlightLabel:
          highlight is Map ? (highlight['label']?.toString() ?? '') : '',
    );
  }
}

/// 体征趋势页聚合数据（由体重 3 接口组装）。
class VitalsPageData {
  const VitalsPageData({
    this.metric = '',
    this.unit = 'kg',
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

/// 当前体重 + 周环比：`VitalDetailVo`（baseline 恒为 null）。
class VitalDetail {
  const VitalDetail({
    this.current = 0,
    this.currentText = '',
    this.weekDiff = 0,
    this.weekDiffText = '',
    this.baselineText = '',
    this.recordedAt,
  });

  final double current;
  final String currentText;
  final double weekDiff;
  final String weekDiffText;
  final String baselineText;
  final String? recordedAt;

  factory VitalDetail.fromJson(Map<String, dynamic> json) {
    final baseline = json['baseline'];
    return VitalDetail(
      current: _doubleOf(json['current']) ?? 0,
      currentText: json['currentText']?.toString() ?? '',
      weekDiff: _doubleOf(json['weekDiff']) ?? 0,
      weekDiffText: json['weekDiffText']?.toString() ?? '',
      baselineText: baseline is Map ? (baseline['text']?.toString() ?? '') : '',
      recordedAt: json['recordedAt']?.toString(),
    );
  }
}

/// 体重记录行：`VitalRecordVo`（带 version 乐观锁）。
class VitalRecord {
  const VitalRecord({
    this.recordId = '',
    this.version = 0,
    this.value,
    this.unit = 'kg',
    this.statusTag = const HealthTag(),
    this.source = '',
    this.occurredAt = '',
  });

  final String recordId;
  final int version;
  final double? value;
  final String unit;
  final HealthTag statusTag;
  final String source;
  final String occurredAt;

  int get id => int.tryParse(recordId) ?? 0;

  factory VitalRecord.fromJson(Map<String, dynamic> json) {
    return VitalRecord(
      recordId: json['recordId']?.toString() ?? '',
      version: _intOf(json['version']),
      value: _doubleOf(json['value']),
      unit: json['unit']?.toString() ?? 'kg',
      statusTag: HealthTag.fromJson(json['statusTag']),
      source: json['source']?.toString() ?? '',
      occurredAt: json['occurredAt']?.toString() ?? '',
    );
  }
}

// ------------------------------------------------ 接口3 / 接口2 报告模型

/// 健康报告列表项：`HealthReportVo`。
class HealthReport {
  const HealthReport({
    this.reportId = '',
    this.type = '',
    this.title = '',
    this.summary = '',
    this.start = '',
    this.end = '',
    this.rangeText = '',
    this.generatedAt = '',
  });

  final String reportId;
  final String type;
  final String title;
  final String summary;
  final String start;
  final String end;
  final String rangeText;
  final String generatedAt;

  int get id => int.tryParse(reportId) ?? 0;

  factory HealthReport.fromJson(Map<String, dynamic> json) {
    return HealthReport(
      reportId: json['reportId']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      start: json['start']?.toString() ?? '',
      end: json['end']?.toString() ?? '',
      rangeText: json['rangeText']?.toString() ?? '',
      generatedAt: json['generatedAt']?.toString() ?? '',
    );
  }
}

/// 报告结构化段落：`ReportSectionVo`（data 当前恒为 null）。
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
    super.title,
    super.summary,
    super.start,
    super.end,
    super.rangeText,
    super.generatedAt,
    this.positives = const [],
    this.concerns = const [],
    this.advice = '',
    this.sections = const [],
  });

  final List<String> positives;
  final List<String> concerns;
  final String advice;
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
      title: base.title,
      summary: base.summary,
      start: base.start,
      end: base.end,
      rangeText: base.rangeText,
      generatedAt: base.generatedAt,
      positives: (json['positives'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      concerns: (json['concerns'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      advice: json['advice']?.toString() ?? '',
      sections: sections,
    );
  }
}

// ---------------------------------------------------------------- Care 模型

/// 护理提醒（/care/reminders 列表项，带 version 乐观锁）。
class CareReminder extends HealthReminder {
  const CareReminder({
    super.reminderId,
    super.version,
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
      version: base.version,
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

/// 护理记录图片引用：`MediaRefVo`。
class CareMediaRef {
  const CareMediaRef({
    this.fileId,
    this.mediaType = '',
    this.url = '',
    this.thumbUrl = '',
    this.durationSec,
  });

  final String? fileId;
  final String mediaType;
  final String url;
  final String thumbUrl;
  final int? durationSec;

  factory CareMediaRef.fromJson(Map<String, dynamic> json) {
    return CareMediaRef(
      fileId: json['fileId']?.toString(),
      mediaType: json['mediaType']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      thumbUrl: json['thumbUrl']?.toString() ?? '',
      durationSec: _intOrNull(json['durationSec']),
    );
  }
}

/// 护理记录：`CareRecordVo`（/care/records 列表项 / HLT-16 返回）。
class CareRecord {
  const CareRecord({
    this.recordId = '',
    this.version = 0,
    this.title = '',
    this.careType = '',
    this.category = '',
    this.doneAt = '',
    this.remark = '',
    this.images = const [],
    this.source = '',
  });

  final String recordId;
  final int version;
  final String title;
  final String careType;
  final String category;
  final String doneAt;
  final String remark;
  final List<CareMediaRef> images;
  final String source;

  /// 兼容旧 UI 的时间字段读取。
  String get occurredAt => doneAt;

  factory CareRecord.fromJson(Map<String, dynamic> json) {
    return CareRecord(
      recordId: _stringOf(json, ['recordId', 'id']),
      version: _intOf(json['version']),
      title: _stringOf(json, ['title', 'reminderTitle', 'careTitle', 'name']),
      careType: _stringOf(json, ['careType', 'type']),
      category: _stringOf(json, ['category']),
      doneAt: _stringOf(json, ['doneAt', 'occurredAt', 'completedAt',
        'recordTime', 'createdAt']),
      remark: _stringOf(json, ['remark', 'note', 'content']),
      images: _listOf(json['images'], CareMediaRef.fromJson),
      source: _stringOf(json, ['source']),
    );
  }
}
