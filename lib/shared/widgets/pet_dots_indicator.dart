import 'package:flutter/material.dart';

/// 宠物头像轮播的小圆点指示器。
///
/// 跟随 [PageController] 的当前页平滑高亮对应圆点，
/// 当前项拉长为胶囊、其余为浅灰小圆点；点击圆点可直接切到对应宠物。
class PetDotsIndicator extends StatelessWidget {
  const PetDotsIndicator({
    super.key,
    required this.controller,
    required this.count,
    this.activeColor = const Color(0xFFC48FA5),
    this.inactiveColor = const Color(0xFFE4DDE0),
    this.onDotTap,
  });

  final PageController controller;
  final int count;
  final Color activeColor;
  final Color inactiveColor;

  /// 点击圆点切换宠物的回调（传入目标下标）
  final ValueChanged<int>? onDotTap;

  @override
  Widget build(BuildContext context) {
    if (count <= 1) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final current = (controller.page ?? 0).round().clamp(0, count - 1);
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDotTap == null ? null : () => onDotTap!(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: i == current ? 14 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == current ? activeColor : inactiveColor,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
