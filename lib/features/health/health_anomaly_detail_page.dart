import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/health/health_api.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/confirm_dialog.dart';
import 'health_common.dart';

/// 异常详情（接口6-2 查询 + 接口6-3 忽略）。
class HealthAnomalyDetailPage extends StatefulWidget {
  const HealthAnomalyDetailPage({
    super.key,
    required this.anomalyId,
    this.initial,
  });

  final int anomalyId;
  final HealthAnomaly? initial;

  @override
  State<HealthAnomalyDetailPage> createState() =>
      _HealthAnomalyDetailPageState();
}

class _HealthAnomalyDetailPageState extends State<HealthAnomalyDetailPage> {
  HealthAnomaly? _anomaly;
  bool _loading = true;
  bool _handling = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _anomaly = widget.initial;
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = _anomaly == null;
        _error = null;
      });
    }
    final res = await HealthApi.fetchAnomalyDetail(widget.anomalyId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isSuccess && res.data != null) {
        _anomaly = res.data;
        _error = null;
      } else {
        _error = res.message;
      }
    });
  }

  Future<void> _handle() async {
    if (_handling) return;
    final ok = await showConfirmDialog(
      context,
      content: '确认忽略该异常吗？',
      confirmText: '忽略',
    );
    if (!ok || !mounted) return;
    setState(() => _handling = true);
    final res = await HealthApi.handleAnomaly(widget.anomalyId);
    if (!mounted) return;
    setState(() {
      _handling = false;
      if (res.isSuccess && res.data != null) {
        _anomaly = res.data;
      }
    });
    if (mounted) {
      TToast.showText(
        res.isSuccess ? '已忽略该异常' : res.message,
        context: context,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _anomaly;
    final pending = a?.statusTag.code.toUpperCase() == 'PENDING';
    return HealthScaffold(
      title: '异常详情',
      body: _loading && a == null
          ? const HealthLoading()
          : _error != null && a == null
              ? HealthError(message: _error!, onRetry: _load)
              : a == null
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
                                    Image.asset(
                                      'assets/images/icon/lb-ico.png',
                                      width: 18,
                                      height: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        a.title,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: HealthColors.ink,
                                        ),
                                      ),
                                    ),
                                    HealthTagPill(
                                      code: a.statusTag.code,
                                      text: a.statusTag.text,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _InfoRow(
                                  label: '异常类型',
                                  value: a.type.toUpperCase().contains('DRINK')
                                      ? '饮水异常'
                                      : (a.type.isEmpty ? '健康异常' : '行为异常'),
                                ),
                                _InfoRow(label: '发生日期', value: a.occurredDate),
                                if (a.description.isNotEmpty)
                                  _InfoRow(label: '异常描述', value: a.description),
                                if (a.deviceId != null)
                                  _InfoRow(label: '关联设备ID', value: a.deviceId!),
                                if (a.relatedActionId != null)
                                  _InfoRow(
                                    label: '关联待确认动作',
                                    value: '${a.relatedActionId}',
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // 问问 AI：携带异常上下文进入 AI 对话页
                          HealthCard(
                            margin: EdgeInsets.zero,
                            onTap: () => Navigator.of(context).pushNamed(
                              AppRoutes.aiChat,
                              arguments: {
                                'contextType': 'ANOMALY',
                                'contextId': a.anomalyId,
                                'question':
                                    '帮我分析这个异常：${a.title}'
                                    '（${a.occurredDate}）：${a.description}'
                                    '可能的原因是什么？应该怎么处理？',
                              },
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome,
                                  size: 18,
                                  color: HealthColors.brand,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '对这个异常有疑问？问问 AI',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: HealthColors.ink,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: HealthColors.sub,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
      bottomBar: pending
          ? GestureDetector(
              onTap: _handling ? null : _handle,
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: HealthColors.brand,
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: Alignment.center,
                child: Text(
                  _handling ? '提交中...' : '忽略异常',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: HealthColors.sub),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: HealthColors.body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
