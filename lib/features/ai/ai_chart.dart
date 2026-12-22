import 'dart:math' as math;

import 'package:flutter/material.dart';

/// AI 对话内联图表的数据模型（对应后端 SSE `chart` 事件）。
class AiChartInfo {
  final String chartType; // line / bar / pie / scatter
  final List<AiChartPoint> points;

  const AiChartInfo({required this.chartType, required this.points});
}

class AiChartPoint {
  final String time;
  final double value;
  final String field;

  const AiChartPoint({required this.time, required this.value, this.field = ''});
}

String _normalizeChartType(String raw) {
  const supported = {'line', 'bar', 'pie', 'scatter'};
  final t = raw.toLowerCase();
  return supported.contains(t) ? t : 'line';
}

/// 解析 SSE `chart` 事件（外层 JSON）为图表数据；无有效数据返回 null。
///
/// 数据结构参考 f-cat `pages/AI/index.dart`：
/// ```json
/// {"data": {"rows": [{"time": "...", "value": 1}], "chart_hint": {"suggested_type": "line", "x_field": "time", "y_field": "value"}}}
/// ```
AiChartInfo? parseAiChartEvent(Map<String, dynamic>? eventBody) {
  if (eventBody == null) return null;
  final data = eventBody['data'];
  if (data is! Map) return null;
  final chartData = data.cast<String, dynamic>();
  final hintRaw = chartData['chart_hint'];
  final hint =
      hintRaw is Map ? hintRaw.cast<String, dynamic>() : const <String, dynamic>{};
  final type = hint['suggested_type']?.toString() ?? 'line';
  final xField = hint['x_field']?.toString() ?? '';
  final yField = hint['y_field']?.toString() ?? '';
  final rows = chartData['rows'];
  if (rows is! List) return null;

  final points = <AiChartPoint>[];
  for (final row in rows) {
    if (row is! Map) continue;
    final r = row.cast<String, dynamic>();
    final label = xField.isNotEmpty
        ? (r[xField]?.toString() ?? '')
        : (r['time']?.toString() ?? r['label']?.toString() ?? '');
    final rawVal = yField.isNotEmpty ? r[yField] : r['value'];
    final value = rawVal is num
        ? rawVal.toDouble()
        : double.tryParse(rawVal?.toString() ?? '') ?? 0;
    points.add(AiChartPoint(
      time: label,
      value: value,
      field: r['field']?.toString() ?? '',
    ));
  }
  if (points.isEmpty) return null;
  return AiChartInfo(chartType: _normalizeChartType(type), points: points);
}

/// 图表数据 → 本地历史缓存 JSON
Map<String, dynamic> aiChartToJson(AiChartInfo info) => {
      'chartType': info.chartType,
      'points': info.points
          .map((p) => {'time': p.time, 'value': p.value, 'field': p.field})
          .toList(),
    };

/// 本地历史缓存 JSON → 图表数据
AiChartInfo? aiChartFromJson(dynamic raw) {
  if (raw is! Map) return null;
  final m = raw.cast<String, dynamic>();
  final ptsRaw = m['points'];
  if (ptsRaw is! List) return null;
  final points = <AiChartPoint>[];
  for (final p in ptsRaw) {
    if (p is! Map) continue;
    final pm = p.cast<String, dynamic>();
    final rawVal = pm['value'];
    final value = rawVal is num
        ? rawVal.toDouble()
        : double.tryParse(rawVal?.toString() ?? '') ?? 0;
    points.add(AiChartPoint(
      time: pm['time']?.toString() ?? '',
      value: value,
      field: pm['field']?.toString() ?? '',
    ));
  }
  if (points.isEmpty) return null;
  return AiChartInfo(
    chartType: _normalizeChartType(m['chartType']?.toString() ?? 'line'),
    points: points,
  );
}

/// 纯 CustomPainter 实现的内联图表（不依赖任何图表插件）。
///
/// 支持 line（折线/面积）、bar（柱状）、pie（环形）、scatter（散点）。
class AiChartView extends StatelessWidget {
  final AiChartInfo info;

  const AiChartView({super.key, required this.info});

  static const List<Color> _pieColors = [
    Color(0xFFFF7A45),
    Color(0xFF4FC3F7),
    Color(0xFF81C784),
    Color(0xFFFFD54F),
    Color(0xFFE57373),
    Color(0xFFBA68C8),
    Color(0xFF4DB6AC),
    Color(0xFFF06292),
  ];

  @override
  Widget build(BuildContext context) {
    final points = info.points;
    if (points.isEmpty) return const SizedBox.shrink();
    if (info.chartType == 'pie') return _buildPie(points);
    return SizedBox(
      width: double.infinity,
      height: 220,
      child: CustomPaint(
        painter: _CartesianChartPainter(points: points, type: info.chartType),
      ),
    );
  }

  Widget _buildPie(List<AiChartPoint> points) {
    final total = points.fold<double>(
      0,
      (sum, p) => sum + (p.value > 0 ? p.value : 0),
    );
    final legendCount = math.min(points.length, 8);
    return SizedBox(
      height: 220,
      child: Row(
        children: [
          SizedBox(
            width: 150,
            height: 150,
            child: CustomPaint(
              painter: _PiePainter(
                points: points,
                total: total,
                colors: _pieColors,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < legendCount; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _pieColors[i % _pieColors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${points[i].time} ${total > 0 ? (points[i].value / total * 100).toStringAsFixed(1) : '0'}%',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF5C6470),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (points.length > legendCount)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '…另有 ${points.length - legendCount} 项',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF9AA0A6),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  final List<AiChartPoint> points;
  final double total;
  final List<Color> colors;

  const _PiePainter({
    required this.points,
    required this.total,
    required this.colors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 24.0;
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    if (radius <= 0) return;

    if (total <= 0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = const Color(0xFFE6E9F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    final rect = Rect.fromCircle(center: center, radius: radius);
    final positiveCount = points.where((p) => p.value > 0).length;
    // 相邻扇区留 2px 间隙
    final gap = positiveCount > 1 ? 2.0 / radius : 0.0;
    var start = -math.pi / 2;
    for (int i = 0; i < points.length; i++) {
      final v = points[i].value;
      if (v <= 0) continue;
      final sweep = v / total * math.pi * 2;
      final drawSweep = math.max(0.0, sweep - gap);
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke;
      canvas.drawArc(rect, start + gap / 2, drawSweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.total != total;
  }
}

class _CartesianChartPainter extends CustomPainter {
  final List<AiChartPoint> points;
  final String type;

  const _CartesianChartPainter({required this.points, required this.type});

  static const Color _lineColor = Color(0xFFFF7A47);
  static const Color _gridColor = Color(0xFFE6E9F0);
  static const Color _labelColor = Color(0xFF9AA0A6);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const left = 34.0;
    const right = 10.0;
    const top = 10.0;
    const bottom = 24.0;
    final plot = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    final isBar = type == 'bar';
    final isScatter = type == 'scatter';

    double minVal = points.map((p) => p.value).reduce(math.min);
    double maxVal = points.map((p) => p.value).reduce(math.max);
    if (isBar) {
      minVal = math.min(0, minVal);
      maxVal = math.max(0, maxVal);
    }
    if ((maxVal - minVal).abs() < 1e-9) {
      final pad = maxVal == 0 ? 1.0 : maxVal.abs() * 0.2;
      minVal -= pad;
      maxVal += pad;
      if (isBar && minVal > 0) minVal = 0;
    } else {
      final pad = (maxVal - minVal) * 0.1;
      maxVal += pad;
      if (isBar) {
        minVal = math.min(0, minVal);
      } else {
        minVal -= pad;
      }
    }

    // 刻度取整
    final tick = _niceStep((maxVal - minVal) / 4);
    final axisMin = (minVal / tick).floorToDouble() * tick;
    final axisMax = (maxVal / tick).ceilToDouble() * tick;
    final span = (axisMax - axisMin) <= 0 ? 1.0 : axisMax - axisMin;

    double yOf(double v) => plot.bottom - (v - axisMin) / span * plot.height;

    // 横向网格线 + Y 轴刻度文字
    final gridPaint = Paint()
      ..color = _gridColor
      ..strokeWidth = 1;
    const labelStyle = TextStyle(fontSize: 9, color: _labelColor);
    for (double v = axisMin; v <= axisMax + tick * 0.001; v += tick) {
      final y = yOf(v);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(text: _formatTick(v, tick), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(plot.left - tp.width - 4, y - tp.height / 2));
    }

    // X 坐标：柱状图按类别均分，其余按索引等距
    final n = points.length;
    final slotWidth = plot.width / n;
    double xOf(int i) {
      if (isBar) return plot.left + slotWidth * (i + 0.5);
      if (n == 1) return plot.center.dx;
      return plot.left + plot.width / (n - 1) * i;
    }

    // X 轴标签（最多 5 个）
    final multiDay = _isMultiDay(points);
    final interval = math.max(1, (n / 4).ceil());
    for (int i = 0; i < n; i += interval) {
      final tp = TextPainter(
        text: TextSpan(
          text: _fmtTime(points[i].time, multiDay),
          style: labelStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (xOf(i) - tp.width / 2)
          .clamp(plot.left, math.max(plot.left, size.width - tp.width))
          .toDouble();
      tp.paint(canvas, Offset(x, plot.bottom + 5));
    }

    if (isBar) {
      final barPaint = Paint()..color = _lineColor;
      final baseY = yOf(0);
      final width = math.min(14.0, slotWidth * 0.55);
      for (int i = 0; i < n; i++) {
        final cx = xOf(i);
        final y = yOf(points[i].value);
        final rect = Rect.fromLTRB(
          cx - width / 2,
          math.min(y, baseY),
          cx + width / 2,
          math.max(y, baseY),
        );
        if (rect.height <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect,
            const Radius.circular(2),
          ),
          barPaint,
        );
      }
      return;
    }

    final offsets = [
      for (int i = 0; i < n; i++) Offset(xOf(i), yOf(points[i].value)),
    ];

    if (isScatter) {
      final dotPaint = Paint()..color = _lineColor;
      for (final p in offsets) {
        canvas.drawCircle(p, 3, dotPaint);
      }
      return;
    }

    // 折线（Catmull-Rom 平滑）+ 面积填充 + 数据点
    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (int i = 0; i < n - 1; i++) {
      final p0 = i == 0 ? offsets[i] : offsets[i - 1];
      final p1 = offsets[i];
      final p2 = offsets[i + 1];
      final p3 = i + 2 < n ? offsets[i + 2] : offsets[i + 1];
      final c1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
      );
      final c2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
      );
      linePath.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }

    final areaPath = Path.from(linePath)
      ..lineTo(offsets.last.dx, plot.bottom)
      ..lineTo(offsets.first.dx, plot.bottom)
      ..close();
    canvas.drawPath(
      areaPath,
      Paint()..color = _lineColor.withValues(alpha: 0.10),
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = _lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (n <= 30) {
      final dotFill = Paint()..color = const Color(0xFFFFFFFF);
      final dotBorder = Paint()
        ..color = _lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      for (final p in offsets) {
        canvas.drawCircle(p, 3, dotFill);
        canvas.drawCircle(p, 3, dotBorder);
      }
    }
  }

  static double _niceStep(double raw) {
    if (raw <= 0 || raw.isNaN || raw.isInfinite) return 1;
    final exp = (math.log(raw) / math.ln10).floor();
    final base = math.pow(10, exp).toDouble();
    final f = raw / base;
    double nice;
    if (f <= 1) {
      nice = 1;
    } else if (f <= 2) {
      nice = 2;
    } else if (f <= 5) {
      nice = 5;
    } else {
      nice = 10;
    }
    return nice * base;
  }

  static String _formatTick(double v, double tick) {
    if (tick >= 1) return v.round().toString();
    final digits = (-math.log(tick) / math.ln10).floor().clamp(0, 4) + 1;
    return v.toStringAsFixed(digits);
  }

  static bool _isMultiDay(List<AiChartPoint> points) {
    try {
      final dates = <String>{};
      for (final p in points) {
        final dt = DateTime.parse(p.time);
        dates.add('${dt.year}-${dt.month}-${dt.day}');
      }
      return dates.length > 1;
    } catch (_) {
      return false;
    }
  }

  static String _fmtTime(String t, bool multiDay) {
    try {
      final dt = DateTime.parse(t).toLocal();
      if (multiDay) {
        return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      }
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return t.length > 10 ? t.substring(t.length - 8) : t;
    }
  }

  @override
  bool shouldRepaint(covariant _CartesianChartPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.type != type;
  }
}
