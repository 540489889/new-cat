import 'package:flutter/material.dart';

import '../../core/health/health_api.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_common.dart';

/// 健康报告详情：HLT-15 `GET /app/health/reports/{reportId}`。
///
/// 按 `sections[].key` 顺序渲染四段（overview/metrics/anomaly/advice），
/// 仅 `metrics` 段使用 `data` 渲染指标卡片。
class HealthReportDetailPage extends StatefulWidget {
  const HealthReportDetailPage({super.key, required this.reportId});

  final int reportId;

  @override
  State<HealthReportDetailPage> createState() => _HealthReportDetailPageState();
}

class _HealthReportDetailPageState extends State<HealthReportDetailPage> {
  bool _loading = true;
  String? _error;
  HealthReportDetail? _detail;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final res = await HealthApi.fetchReportDetail(widget.reportId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isSuccess && res.data != null) {
        _detail = res.data;
        _error = null;
      } else {
        _error = res.message;
      }
    });
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'daily':
        return '日报';
      case 'weekly':
        return '周报';
      case 'monthly':
        return '月报';
      case 'yearly':
        return '年报';
      default:
        return type.isEmpty ? '健康报告' : type;
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return HealthScaffold(
      title: '报告详情',
      body: _loading
          ? const HealthLoading()
          : _error != null && d == null
              ? HealthError(message: _error!, onRetry: _load)
              : d == null
                  ? const SizedBox.shrink()
                  : RefreshIndicator(
                      color: HealthColors.brand,
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        children: [
                          HealthCard(
                            margin: EdgeInsets.zero,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: HealthColors.iconBg,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        _typeLabel(d.type),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: HealthColors.iconInk,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        d.rangeText,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: HealthColors.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '生成于 ${healthFmtDateTime(d.generatedAt)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: HealthColors.sub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (d.sections.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 40),
                              child: EmptyView(text: '暂无报告内容'),
                            )
                          else
                            for (final s in d.sections)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _SectionCard(section: s),
                              ),
                        ],
                      ),
                    ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section});

  final ReportSection section;

  @override
  Widget build(BuildContext context) {
    return HealthCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 14,
                decoration: BoxDecoration(
                  color: HealthColors.brand,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                section.title.isEmpty ? section.key : section.title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: HealthColors.ink,
                ),
              ),
            ],
          ),
          if (section.content.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              section.content,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                color: HealthColors.body,
              ),
            ),
          ],
          if (section.data.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < section.data.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _MetricMini(metric: section.data[i])),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricMini extends StatelessWidget {
  const _MetricMini({required this.metric});

  final LatestMetric metric;

  @override
  Widget build(BuildContext context) {
    final value = metric.value == null
        ? '--'
        : '${healthFmtNum(metric.value)}${metric.unit}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF6F4),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            healthMetricTitle(metric.metric),
            style: const TextStyle(fontSize: 11, color: HealthColors.sub),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: HealthColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
