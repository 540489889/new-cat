import 'package:flutter/material.dart';

import '../../shared/widgets/status_bar_style.dart';

/// 健康域统一色板（与健康 Tab 保持一致）。
class HealthColors {
  HealthColors._();

  static const Color bg = Color(0xFFF7F2ED);
  static const Color ink = Color(0xFF3D2E33);
  static const Color body = Color(0xFF5C4A50);
  static const Color sub = Color(0xFFA89EA2);
  static const Color brand = Color(0xFF7F6370);
  static const Color iconBg = Color(0xFFF3E9EF);
  static const Color iconInk = Color(0xFF8A6A7E);
  static const Color goodBg = Color(0xFFE7F2E7);
  static const Color goodInk = Color(0xFF4E9B58);
  static const Color warnBg = Color(0xFFFBEEE0);
  static const Color warnInk = Color(0xFFD98E3B);
  static const Color divider = Color(0x66F1EAE4);
  static const Color purple = Color(0xFF8B8FC7);
}

/// 健康域二级页统一脚手架：暖米底 + 返回/标题栏 + 可选底部操作区。
class HealthScaffold extends StatelessWidget {
  const HealthScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.bottomBar,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: HealthColors.bg,
        body: Column(
          children: [
            Container(
              color: HealthColors.bg,
              padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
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
                          color: HealthColors.ink,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: HealthColors.ink,
                          ),
                        ),
                      ),
                    ),
                    if (actions != null)
                      ...actions!
                    else
                      const SizedBox(width: 44),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            Expanded(child: body),
            if (bottomBar != null)
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 12),
                child: bottomBar!,
              ),
          ],
        ),
      ),
    );
  }
}

/// 白色圆角卡片。
class HealthCard extends StatelessWidget {
  const HealthCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = const EdgeInsets.fromLTRB(12, 0, 12, 12),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
    return Padding(
      padding: margin,
      child: onTap == null
          ? content
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: content,
            ),
    );
  }
}

/// 状态小标签：按 code 自动选择绿/橙。
class HealthTagPill extends StatelessWidget {
  const HealthTagPill({super.key, required this.code, required this.text});

  final String code;
  final String text;

  static bool isWarnCode(String code) {
    final c = code.toUpperCase();
    return const {
      'PENDING',
      'WARN',
      'WARNING',
      'EXPIRING',
      'EXPIRED',
      'ABNORMAL',
      'HIGH',
      'LOW',
      'ALERT',
      'FAILED',
    }.contains(c);
  }

  @override
  Widget build(BuildContext context) {
    final warn = isWarnCode(code);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: warn ? HealthColors.warnBg : HealthColors.goodBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: warn ? HealthColors.warnInk : HealthColors.goodInk,
        ),
      ),
    );
  }
}

/// 加载中占位。
class HealthLoading extends StatelessWidget {
  const HealthLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          color: HealthColors.brand,
        ),
      ),
    );
  }
}

/// 加载失败占位（带重试）。
class HealthError extends StatelessWidget {
  const HealthError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message.isEmpty ? '加载失败' : message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: HealthColors.sub),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: HealthColors.iconBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '重新加载',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: HealthColors.brand,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 通用六指标展示名与单位。
String healthMetricTitle(String metric) {
  switch (metric.toUpperCase()) {
    case 'WEIGHT':
      return '体重';
    case 'SLEEP':
      return '睡眠';
    case 'TOILET':
      return '如厕';
    case 'WATER':
      return '饮水';
    case 'FOOD':
      return '进食';
    case 'EXERCISE':
      return '运动';
    default:
      return metric;
  }
}

/// 数字格式化：去多余小数。
String healthFmtNum(double? v) {
  if (v == null) return '--';
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toString();
}

/// 时间点格式化：`2026-11-09T08:30:00+08:00` → `2026-11-09 08:30`。
String healthFmtDateTime(String iso) {
  if (iso.isEmpty) return '';
  final t = iso.indexOf('T');
  if (t < 0) return iso;
  final date = iso.substring(0, t);
  var time = iso.substring(t + 1);
  final cut = RegExp(r'[+Z.]').firstMatch(time);
  if (cut != null) time = time.substring(0, cut.start);
  if (time.length >= 5) time = time.substring(0, 5);
  return '$date $time';
}

/// 把 `2026-08-05` 格式化成 `8月5日`。
String healthMonthDay(String date) {
  final m = RegExp(r'^\d{4}-(\d{1,2})-(\d{1,2})').firstMatch(date);
  if (m == null) return date;
  return '${int.parse(m.group(1)!)}月${int.parse(m.group(2)!)}日';
}

/// 十六进制颜色解析（用于护理类型等图标/底色扩展）。
Color healthColorFromHex(String hex, {Color fallback = HealthColors.brand}) {
  final cleaned = hex.replaceAll('#', '').trim();
  if (cleaned.length != 6) return fallback;
  final v = int.tryParse(cleaned, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}
