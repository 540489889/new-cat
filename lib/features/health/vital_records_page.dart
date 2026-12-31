import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_common.dart';

/// 体征/历史数据趋势页（P17 体重页 / P24-P26 历史数据页共用）。
///
/// 体重接口（其余指标 life 暂不下发，按空态降级）：
/// - 4-1/4-2/4-3 `GET /app/health/vitals/weight/{current,chart,records}`
/// - 4-4 `POST /app/health/vitals/{metric}/record`
/// - 4-5 `PUT /app/health/vitals/weight/records/{recordId}`（带 version）
/// - 4-6 `DELETE /app/health/vitals/weight/records/{recordId}?version=`
class VitalRecordsPage extends StatefulWidget {
  const VitalRecordsPage({
    super.key,
    this.metrics = const ['WEIGHT', 'SLEEP', 'TOILET'],
    this.initialMetric,
    this.title = '体征记录',
  });

  /// 顶部可切换的指标 Tab（体征页：WEIGHT/SLEEP/TOILET；历史数据页：WATER/FOOD/EXERCISE）。
  final List<String> metrics;

  /// 初始选中的指标编码。
  final String? initialMetric;

  final String title;

  @override
  State<VitalRecordsPage> createState() => _VitalRecordsPageState();
}

class _VitalRecordsPageState extends State<VitalRecordsPage> {
  static const Color _purple = HealthColors.purple;
  static const Color _ink = Color(0xFF3D3A4E);

  static const List<String> _rangeCodes = ['7d', '30d', '90d', '1y'];
  static const List<String> _rangeLabels = ['近7天', '近30天', '近90天', '近1年'];

  late int _tab;
  int _range = 0;

  bool _loading = true;
  String? _error;
  VitalsPageData? _data;

  bool _started = false;
  int? _loadedPetId;

  String get _metric => widget.metrics[_tab];

  @override
  void initState() {
    super.initState();
    final initial = widget.initialMetric;
    final idx = initial == null ? -1 : widget.metrics.indexOf(initial);
    _tab = idx < 0 ? 0 : idx;
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final petId = mounted ? context.read<PetState>().selectedPet?.id : null;
    final res = await HealthApi.fetchVitals(
      _metric,
      petId: petId,
      range: _rangeCodes[_range],
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.isSuccess && res.data != null) {
        _data = res.data;
        _error = null;
      } else {
        _error = res.message;
      }
    });
  }

  Future<void> _openRecordDialog() async {
    final title = healthMetricTitle(_metric);
    final unit = _data?.unit ?? '';
    final valueCtrl = TextEditingController();
    final remarkCtrl = TextEditingController();
    final input = await TDialog.show<Map<String, String>>(
      context,
      dialog: TDialog(
        title: Text('记录$title'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: valueCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: unit.isEmpty ? '请输入$title值' : '请输入$title值（$unit）',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: remarkCtrl,
              maxLength: 30,
              decoration: InputDecoration(
                hintText: '备注（选填）',
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          const TDialogAction(child: Text('取消')),
          TDialogAction(
            child: const Text('保存'),
            role: TDialogActionRole.primary,
            closeOnPressed: false,
            onPressed: () {
              final value = double.tryParse(valueCtrl.text.trim());
              if (value == null) {
                TToast.showText('请输入有效数字', context: context);
                return;
              }
              Navigator.of(context, rootNavigator: true).pop({
                'value': valueCtrl.text.trim(),
                'remark': remarkCtrl.text.trim(),
              });
            },
          ),
        ],
      ),
    );
    if (input == null || !mounted) return;
    final value = double.tryParse(input['value'] ?? '');
    if (value == null) return;
    final remark = input['remark'] ?? '';
    final res = await HealthApi.createVitalRecord(
      _metric,
      value: value,
      remark: remark.isEmpty ? null : remark,
    );
    if (!mounted) return;
    if (res.isSuccess) {
      TToast.showText('已记录$title', context: context);
      _load();
    } else {
      TToast.showText(res.message, context: context);
    }
  }

  /// 4-5 修改体重记录（数值/时间至少改一项，带 version 乐观锁）。
  Future<void> _editRecord(VitalRecord r) async {
    final valueCtrl = TextEditingController(
      text: r.value == null ? '' : healthFmtNum(r.value!),
    );
    final timeCtrl = TextEditingController(text: r.occurredAt);
    final input = await TDialog.show<Map<String, String>>(
      context,
      dialog: TDialog(
        title: const Text('修改体重记录'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: valueCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '体重（kg）',
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: timeCtrl,
              decoration: const InputDecoration(
                labelText: '记录时间（ISO8601，可留空）',
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          const TDialogAction(child: Text('取消')),
          TDialogAction(
            child: const Text('保存'),
            role: TDialogActionRole.primary,
            closeOnPressed: false,
            onPressed: () {
              final value = double.tryParse(valueCtrl.text.trim());
              if (value == null || value <= 0) {
                TToast.showText('请输入有效体重', context: context);
                return;
              }
              final time = timeCtrl.text.trim();
              if (time == r.occurredAt && value == r.value) {
                TToast.showText('未做任何修改', context: context);
                return;
              }
              Navigator.of(context, rootNavigator: true).pop({
                'value': valueCtrl.text.trim(),
                'occurredAt': time,
              });
            },
          ),
        ],
      ),
    );
    if (input == null || !mounted) return;
    final value = double.tryParse(input['value'] ?? '');
    final time = input['occurredAt'] ?? '';
    final res = await HealthApi.updateVitalRecord(
      r.recordId,
      version: r.version,
      value: value,
      occurredAt: time == r.occurredAt ? null : (time.isEmpty ? null : time),
    );
    if (!mounted) return;
    TToast.showText(res.isSuccess ? '已修改' : res.message, context: context);
    if (res.isSuccess) _load(showLoading: false);
  }

  /// 4-6 删除体重记录（带 version 乐观锁）。
  Future<void> _deleteRecord(VitalRecord r) async {
    final ok = await showConfirmDialog(
      context,
      content: '确认删除这条体重记录吗？',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    final res = await HealthApi.deleteVitalRecord(r.recordId, version: r.version);
    if (!mounted) return;
    TToast.showText(res.isSuccess ? '已删除' : res.message, context: context);
    if (res.isSuccess) _load(showLoading: false);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    // 切换宠物后重新拉取
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _loadedPetId) {
      _started = true;
      _loadedPetId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    final data = _data;
    final title = healthMetricTitle(_metric);

    return Scaffold(
      body: Stack(
        children: [
          // 顶部紫渐变背景（渐到浅紫白后保持不变）
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFBFBCE2), Color(0xFFF4F3FA)],
                  stops: [0.0, 0.38],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: topInset + 8),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      GestureDetector(
                        onTap: () => Navigator.of(context).maybePop(),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.chevron_left,
                            size: 22,
                            color: _ink,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // 分类标签
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      for (int i = 0; i < widget.metrics.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        GestureDetector(
                          onTap: () {
                            if (_tab == i) return;
                            setState(() {
                              _tab = i;
                              _data = null;
                            });
                            _load();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: _tab == i ? _purple : Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              healthMetricTitle(widget.metrics[i]),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _tab == i ? Colors.white : _ink,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: _loading
                      ? const HealthLoading()
                      : _error != null && data == null
                          ? HealthError(message: _error!, onRetry: _load)
                          : SingleChildScrollView(
                              padding: EdgeInsets.only(bottom: bottomInset + 96),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _TodayCard(
                                    title: '今日$title',
                                    baselineLabel: '健康$title范围',
                                    detail: data?.detail ?? const VitalDetail(),
                                    unit: data?.unit ?? '',
                                  ),
                                  const SizedBox(height: 12),
                                  _TrendCard(
                                    title: '$title趋势',
                                    range: _range,
                                    onRangeChanged: (v) {
                                      if (_range == v) return;
                                      setState(() => _range = v);
                                      _load();
                                    },
                                    rangeLabels: _rangeLabels,
                                    points: data?.points ?? const [],
                                    unit: data?.unit ?? '',
                                    highlightValue: data?.highlightValue,
                                    highlightLabel: data?.highlightLabel ?? '',
                                  ),
                                  const SizedBox(height: 12),
                                  _RecordsCard(
                                    title: '$title记录',
                                    records: data?.records ?? const [],
                                    fallbackUnit: data?.unit ?? '',
                                    editable: _metric == 'WEIGHT',
                                    onEdit: _editRecord,
                                    onDelete: _deleteRecord,
                                  ),
                                ],
                              ),
                            ),
                ),
              ],
            ),
          ),
          // 底部「记录XX」按钮（由 manualRecordEnabled 控制）
          if (data?.manualRecordEnabled == true)
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomInset + 16,
              child: GestureDetector(
                onTap: _openRecordDialog,
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: _purple,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.add, size: 18, color: Colors.white),
                      const SizedBox(width: 6),
                      Text(
                        '记录$title',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 白色圆角卡片容器。
class _VCard extends StatelessWidget {
  final Widget child;
  const _VCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

/// 今日值卡：大数字 + 环比 + 竖分隔线 + 健康范围。
class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.title,
    required this.baselineLabel,
    required this.detail,
    required this.unit,
  });

  final String title;
  final String baselineLabel;
  final VitalDetail detail;
  final String unit;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF3D3A4E);
    const sub = Color(0xFF9A99AB);
    final good = detail.weekDiff <= 0 ? HealthColors.goodInk : HealthColors.brand;
    final currentText = detail.currentText.isNotEmpty
        ? detail.currentText
        : '${healthFmtNum(detail.current)}${unit.isEmpty ? '' : unit}';
    return _VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      currentText,
                      style: const TextStyle(
                        fontSize: 30,
                        height: 1.0,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      detail.weekDiffText.isEmpty
                          ? '较上周同期 --'
                          : detail.weekDiffText,
                      style: TextStyle(
                        fontSize: 12,
                        color: good,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 46,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: const Color(0xFFE8E6F0),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    baselineLabel,
                    style: const TextStyle(fontSize: 12, color: sub),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    detail.baselineText.isEmpty ? '--' : detail.baselineText,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 趋势卡：标题 + 时间范围切换 + 折线图。
class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.title,
    required this.range,
    required this.onRangeChanged,
    required this.rangeLabels,
    required this.points,
    required this.unit,
    this.highlightValue,
    this.highlightLabel = '',
  });

  final String title;
  final int range;
  final ValueChanged<int> onRangeChanged;
  final List<String> rangeLabels;
  final List<VitalPoint> points;
  final String unit;
  final double? highlightValue;
  final String highlightLabel;

  @override
  Widget build(BuildContext context) {
    return _VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF3D3A4E),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F0F7),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  children: [
                    for (int i = 0; i < rangeLabels.length; i++)
                      GestureDetector(
                        onTap: () => onRangeChanged(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: range == i
                                ? Colors.white
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            rangeLabels[i],
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: range == i
                                  ? const Color(0xFF3D3A4E)
                                  : const Color(0xFF9A99AB),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '单位/${unit.isEmpty ? '--' : unit}',
            style: const TextStyle(fontSize: 11, color: Color(0xFF9A99AB)),
          ),
          const SizedBox(height: 8),
          Container(
            height: 250,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7FC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: points.isEmpty
                ? const Center(
                    child: EmptyView(text: '暂无趋势数据', compact: true),
                  )
                : CustomPaint(
                    painter: _TrendChartPainter(
                      values: [for (final p in points) p.value],
                      labels: [
                        for (final p in points)
                          p.date.length >= 10
                              ? p.date.substring(5, 10).replaceAll('-', '/')
                              : p.date,
                      ],
                      unit: unit,
                      highlightValue: highlightValue,
                      highlightLabel: highlightLabel,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 通用趋势折线图：自适应 Y 轴范围 + 网格 + 渐变面积 + 折线 + 末点气泡。
class _TrendChartPainter extends CustomPainter {
  _TrendChartPainter({
    required this.values,
    required this.labels,
    required this.unit,
    this.highlightValue,
    this.highlightLabel = '',
  });

  final List<double> values;
  final List<String> labels;
  final String unit;
  final double? highlightValue;
  final String highlightLabel;

  @override
  void paint(Canvas canvas, Size size) {
    const lineColor = Color(0xFF8B8FC7);
    const gridColor = Color(0xFFE2E0EF);
    const labelColor = Color(0xFF9A99AB);

    const padL = 36.0, padR = 16.0, padT = 30.0, padB = 24.0;
    final chartW = size.width - padL - padR;
    final chartH = size.height - padT - padB;
    if (chartW <= 0 || chartH <= 0 || values.isEmpty) return;

    var minV = values.reduce((a, b) => a < b ? a : b);
    var maxV = values.reduce((a, b) => a > b ? a : b);
    final hl = highlightValue;
    if (hl != null) {
      if (hl < minV) minV = hl;
      if (hl > maxV) maxV = hl;
    }
    if (maxV == minV) {
      final pad = maxV.abs() < 1 ? 1.0 : maxV.abs() * 0.2;
      minV -= pad;
      maxV += pad;
    } else {
      final pad = (maxV - minV) * 0.15;
      minV -= pad;
      maxV += pad;
    }

    double yOf(double v) =>
        padT + (1 - (v - minV) / (maxV - minV)) * chartH;
    double xOf(int i) =>
        padL + chartW * i / (values.length - 1).clamp(1, 1 << 31);

    // 网格虚线 + Y 轴刻度（4 档）
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final v = minV + (maxV - minV) * i / 3;
      final y = yOf(v);
      for (double x = padL; x < size.width - padR; x += 7) {
        canvas.drawLine(
          Offset(x, y),
          Offset((x + 4).clamp(padL, size.width - padR), y),
          gridPaint,
        );
      }
      _text(
        canvas,
        healthFmtNum(double.parse(v.toStringAsFixed(1))),
        Rect.fromLTWH(0, y - 6, padL - 8, 12),
        align: TextAlign.right,
        color: labelColor,
      );
    }

    // 面积渐变
    final areaPath = Path()..moveTo(xOf(0), yOf(values.first));
    for (int i = 1; i < values.length; i++) {
      areaPath.lineTo(xOf(i), yOf(values[i]));
    }
    areaPath
      ..lineTo(xOf(values.length - 1), padT + chartH)
      ..lineTo(xOf(0), padT + chartH)
      ..close();
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x408B8FC7), Color(0x008B8FC7)],
        ).createShader(Rect.fromLTWH(padL, padT, chartW, chartH)),
    );

    // 折线
    final linePath = Path()..moveTo(xOf(0), yOf(values.first));
    for (int i = 1; i < values.length; i++) {
      linePath.lineTo(xOf(i), yOf(values[i]));
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // 数据点
    for (int i = 0; i < values.length; i++) {
      final c = Offset(xOf(i), yOf(values[i]));
      final isLast = i == values.length - 1;
      canvas.drawCircle(
        c,
        isLast ? 4 : 3.5,
        Paint()..color = isLast ? lineColor : Colors.white,
      );
      if (!isLast) {
        canvas.drawCircle(
          c,
          3.5,
          Paint()
            ..color = lineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      }
    }

    // X 轴日期（点数过多时抽稀）
    final step = (labels.length / 7).ceil().clamp(1, 999);
    for (int i = 0; i < labels.length && i < values.length; i += step) {
      final x = xOf(i);
      _text(
        canvas,
        labels[i],
        Rect.fromLTWH(x - 24, size.height - 18, 48, 12),
        align: TextAlign.center,
        color: labelColor,
      );
    }

    // 末点气泡标注
    final lastX = xOf(values.length - 1);
    final lastY = yOf(values.last);
    final lastText =
        '${healthFmtNum(values.last)}${unit.isEmpty ? '' : unit}';
    final bubbleRight = (lastX + 28).clamp(60.0, size.width - 6);
    final bubbleLeft = bubbleRight - 58;
    final bubbleTop = lastY - 40;
    final bubbleRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(bubbleLeft, bubbleTop, 58, 26),
      const Radius.circular(8),
    );
    canvas.drawRRect(bubbleRect, Paint()..color = lineColor);
    final tipX = lastX.clamp(bubbleLeft + 14, bubbleRight - 14);
    final tipY = bubbleTop + 26;
    final tip = Path()
      ..moveTo(tipX - 6, tipY)
      ..lineTo(tipX + 6, tipY)
      ..lineTo(tipX, tipY + 6)
      ..close();
    canvas.drawPath(tip, Paint()..color = lineColor);
    _text(
      canvas,
      lastText,
      Rect.fromLTWH(bubbleLeft, bubbleTop + 1, 58, 24),
      align: TextAlign.center,
      color: Colors.white,
      fontSize: 12,
      bold: true,
    );
  }

  void _text(
    Canvas canvas,
    String s,
    Rect rect, {
    TextAlign align = TextAlign.left,
    Color color = const Color(0xFF9A99AB),
    double fontSize = 10,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.right => rect.right - tp.width,
      TextAlign.center => rect.left + (rect.width - tp.width) / 2,
      _ => rect.left,
    };
    tp.paint(canvas, Offset(dx, rect.top + (rect.height - tp.height) / 2));
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter old) =>
      old.values != values ||
      old.labels != labels ||
      old.highlightValue != highlightValue ||
      old.unit != unit;
}

/// 记录列表卡。
class _RecordsCard extends StatelessWidget {
  const _RecordsCard({
    required this.title,
    required this.records,
    required this.fallbackUnit,
    this.editable = false,
    this.onEdit,
    this.onDelete,
  });

  final String title;
  final List<VitalRecord> records;
  final String fallbackUnit;
  final bool editable;
  final ValueChanged<VitalRecord>? onEdit;
  final ValueChanged<VitalRecord>? onDelete;

  @override
  Widget build(BuildContext context) {
    return _VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF3D3A4E),
            ),
          ),
          const SizedBox(height: 6),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: EmptyView(text: '暂无记录', compact: true)),
            )
          else
            for (int i = 0; i < records.length; i++) ...[
              if (i > 0) Container(height: 1, color: const Color(0xFFF0EEF5)),
              _recordRow(records[i]),
            ],
        ],
      ),
    );
  }

  Widget _recordRow(VitalRecord r) {
    final unit = r.unit.isEmpty ? fallbackUnit : r.unit;
    final val = r.value == null
        ? '--'
        : '${healthFmtNum(r.value)}${unit.isEmpty ? '' : unit}';
    final manual = r.source.toUpperCase() == 'MANUAL';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: manual
                  ? const Color(0xFFF3E9EF)
                  : const Color(0xFFECEEFA),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(
              manual ? Icons.edit_note : Icons.save_alt,
              size: 14,
              color: manual ? HealthColors.iconInk : HealthColors.purple,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            val,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF3D3A4E),
            ),
          ),
          const Spacer(),
          Text(
            healthFmtDateTime(r.occurredAt),
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF9A99AB),
            ),
          ),
          if (r.statusTag.text.isNotEmpty) ...[
            const SizedBox(width: 8),
            HealthTagPill(code: r.statusTag.code, text: r.statusTag.text),
          ],
          if (editable) ...[
            const SizedBox(width: 4),
            if (onEdit != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.edit_outlined, size: 16,
                    color: Color(0xFF9A99AB)),
                onPressed: () => onEdit!(r),
              ),
            if (onDelete != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.delete_outline, size: 16,
                    color: Color(0xFF9A99AB)),
                onPressed: () => onDelete!(r),
              ),
          ],
        ],
      ),
    );
  }
}
