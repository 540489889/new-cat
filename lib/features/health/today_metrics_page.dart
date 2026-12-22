import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_common.dart';
import 'vital_records_page.dart';

/// 今日 6 指标卡（P24 入口）：HLT-04 `GET /app/health/today`。
///
/// 点击任一指标卡进入对应趋势页（HLT-02）：
/// 体征三项 → 体征记录页，历史三项 → 历史数据页。
class TodayMetricsPage extends StatefulWidget {
  const TodayMetricsPage({super.key});

  @override
  State<TodayMetricsPage> createState() => _TodayMetricsPageState();
}

class _TodayMetricsPageState extends State<TodayMetricsPage> {
  bool _loading = true;
  String? _error;
  List<LatestMetric> _metrics = const [];

  bool _started = false;
  int? _loadedPetId;

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final petId = mounted ? context.read<PetState>().selectedPet?.id : null;
    final res = await HealthApi.fetchTodayMetrics(petId: petId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isSuccess && res.data != null) {
        _metrics = res.data!;
        _error = null;
      } else {
        _error = res.message;
      }
    });
  }

  void _openMetric(LatestMetric m) {
    final metric = m.metric.toUpperCase();
    final isVital = const {'WEIGHT', 'SLEEP', 'TOILET'}.contains(metric);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VitalRecordsPage(
          metrics: isVital
              ? const ['WEIGHT', 'SLEEP', 'TOILET']
              : const ['WATER', 'FOOD', 'EXERCISE'],
          initialMetric: metric,
          title: isVital ? '体征记录' : '历史数据',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _loadedPetId) {
      _started = true;
      _loadedPetId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    return HealthScaffold(
      title: '今日指标',
      body: _loading
          ? const HealthLoading()
          : _error != null && _metrics.isEmpty
              ? HealthError(message: _error!, onRetry: _load)
              : _metrics.isEmpty
                  ? const Center(child: EmptyView(text: '暂无今日指标'))
                  : RefreshIndicator(
                      color: HealthColors.brand,
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        children: [
                          for (final m in _metrics)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _MetricCard(
                                metric: m,
                                onTap: () => _openMetric(m),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.metric, required this.onTap});

  final LatestMetric metric;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = healthMetricTitle(metric.metric);
    final valueStr = metric.value == null
        ? '--'
        : '${healthFmtNum(metric.value)}${metric.unit}';
    final target = metric.targetPercent;
    final manual = metric.source.toUpperCase() == 'MANUAL';
    final sourceText = metric.sourceText.isNotEmpty
        ? metric.sourceText
        : (manual ? '手动记录' : '设备自动');
    return HealthCard(
      margin: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: HealthColors.ink,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: manual
                      ? HealthColors.iconBg
                      : const Color(0xFFECEEFA),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  sourceText,
                  style: TextStyle(
                    fontSize: 10,
                    color: manual
                        ? HealthColors.iconInk
                        : HealthColors.purple,
                  ),
                ),
              ),
              const Spacer(),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: HealthColors.sub,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                valueStr,
                style: const TextStyle(
                  fontSize: 26,
                  height: 1.0,
                  fontWeight: FontWeight.w800,
                  color: HealthColors.ink,
                ),
              ),
              const SizedBox(width: 12),
              if (metric.count != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '今日次数 ${metric.count}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: HealthColors.sub,
                    ),
                  ),
                ),
            ],
          ),
          if (target != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (target / 100).clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: const Color(0xFFF1EEF0),
                valueColor: AlwaysStoppedAnimation<Color>(
                  target >= 80
                      ? HealthColors.goodInk
                      : (target >= 50
                            ? HealthColors.brand
                            : HealthColors.warnInk),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '目标达成 ${healthFmtNum(target)}%',
              style: const TextStyle(fontSize: 11, color: HealthColors.sub),
            ),
          ],
        ],
      ),
    );
  }
}
