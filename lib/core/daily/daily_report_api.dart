import 'package:flutter/foundation.dart';

import '../http/api_client.dart';

/// AI 日报接口。
///
/// `GET /app/dailyReport/today`：返回当日 AI 日报，
/// data 形如 `{createdAt, familyId, reportType, summary}`。
class DailyReportApi {
  DailyReportApi._();

  static Future<DailyReportResult> fetchToday() async {
    final res = await ApiClient.instance.get('/app/dailyReport/today');
    if (!res.isSuccess) {
      // 后端在「当日尚未生成日报」时返回 success=false +「暂无日报数据」，
      // 语义是还没有内容而非请求失败，归为空态，避免首页误报「加载失败」
      if (isEmptyMessage(res.message)) {
        return DailyReportResult.empty(res.message);
      }
      return DailyReportResult.fail(res.message);
    }
    final map = res.asMap;
    if (map.isEmpty) return DailyReportResult.empty('暂无日报数据');
    final report = DailyReport.fromJson(map);
    if (report.summary.trim().isEmpty && report.tags.isEmpty) {
      return DailyReportResult.empty('暂无日报数据');
    }
    return DailyReportResult.ok(report);
  }

  /// 判断后端提示文案是否表达「当日暂无日报」这类空态语义。
  ///
  /// 鉴权/权限类提示即使含「暂无」也仍按失败处理，避免掩盖真实错误。
  static bool isEmptyMessage(String msg) {
    final m = msg.trim();
    if (m.isEmpty) return false;
    const authKeys = ['权限', '登录', 'token', 'Token', '鉴权', '过期'];
    if (authKeys.any(m.contains)) return false;
    const emptyKeys = ['暂无', '未生成', '不存在', '没有日报'];
    return emptyKeys.any(m.contains);
  }

  /// 日报列表：`GET /app/dailyReport/list?pageNum=&pageSize=`
  ///
  /// 返回结构兼容 `data` 直接是数组，或 `data.list / records / rows / items`；
  /// 总数从 `data.total / totalCount / count` 读取（取不到时按「返回条数是否满页」判断）。
  static Future<DailyReportListResult> fetchList({
    int pageNum = 1,
    int pageSize = 10,
  }) async {
    final res = await ApiClient.instance.get(
      '/app/dailyReport/list',
      queryParams: {'pageNum': pageNum, 'pageSize': pageSize},
    );
    debugPrint(
      '[dailyReport/list] pageNum=$pageNum success=${res.isSuccess} msg=${res.message}',
    );
    debugPrint('[dailyReport/list] data=${res.data}');
    if (!res.isSuccess) return DailyReportListResult.fail(res.message);
    return DailyReportListResult.ok(
      _extractList(res.data),
      total: _extractTotal(res.data),
      pageNum: pageNum,
      pageSize: pageSize,
    );
  }

  static int? _extractTotal(dynamic data) {
    if (data is! Map) return null;
    for (final key in ['total', 'totalCount', 'count']) {
      final value = data[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value);
    }
    return null;
  }

  static List<DailyReport> _extractList(dynamic data) {
    List<dynamic> raw = const [];
    if (data is List) {
      raw = data;
    } else if (data is Map) {
      for (final key in ['list', 'records', 'rows', 'items', 'data']) {
        final value = data[key];
        if (value is List) {
          raw = value;
          break;
        }
      }
    }
    return raw
        .whereType<Map>()
        .map((e) => DailyReport.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}

/// 单条日报内容。
class DailyReport {
  const DailyReport({
    required this.summary,
    this.tags = const [],
    this.createdAt,
    this.familyId,
    this.reportType,
  });

  /// AI 生成的整段摘要文案
  final String summary;

  /// 健康标签，如「饮食正常」「活动充足」
  final List<String> tags;

  /// 生成时间，后端格式 `yyyy-MM-dd HH:mm:ss`
  final String? createdAt;
  final String? familyId;
  final String? reportType;

  factory DailyReport.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    return DailyReport(
      summary: json['summary']?.toString() ?? '',
      tags: rawTags is List
          ? rawTags
                .map((e) => e?.toString().trim() ?? '')
                .where((e) => e.isNotEmpty)
                .toList()
          : const [],
      createdAt: json['createdAt']?.toString(),
      familyId: json['familyId']?.toString(),
      reportType: json['reportType']?.toString(),
    );
  }
}

class DailyReportResult {
  DailyReportResult._({
    required this.isSuccess,
    required this.message,
    this.report,
    this.isEmpty = false,
  });

  final bool isSuccess;
  final String message;
  final DailyReport? report;

  /// 请求成功但当日尚无日报（后端返回「暂无日报数据」或 data 为空）
  final bool isEmpty;

  factory DailyReportResult.ok(DailyReport report) => DailyReportResult._(
    isSuccess: true,
    message: '成功',
    report: report,
  );

  factory DailyReportResult.empty([String? msg]) => DailyReportResult._(
    isSuccess: true,
    message: msg ?? '暂无日报数据',
    isEmpty: true,
  );

  factory DailyReportResult.fail([String? msg]) =>
      DailyReportResult._(isSuccess: false, message: msg ?? '日报加载失败');
}

class DailyReportListResult {
  DailyReportListResult._({
    required this.isSuccess,
    required this.message,
    this.items = const [],
    this.total,
    this.pageNum = 1,
    this.pageSize = 10,
  });

  final bool isSuccess;
  final String message;
  final List<DailyReport> items;

  /// 总条数（接口未返回时为 null）
  final int? total;
  final int pageNum;
  final int pageSize;

  factory DailyReportListResult.ok(
    List<DailyReport> items, {
    int? total,
    int pageNum = 1,
    int pageSize = 10,
  }) => DailyReportListResult._(
    isSuccess: true,
    message: '成功',
    items: items,
    total: total,
    pageNum: pageNum,
    pageSize: pageSize,
  );

  factory DailyReportListResult.fail([String? msg]) => DailyReportListResult._(
    isSuccess: false,
    message: msg ?? '日报列表加载失败',
  );
}
