import 'package:flutter/material.dart';

/// 通用二级页顶部导航栏（消息中心 / 关于我们等共用）：
/// 不铺白色 AppBar 背景，页面底色直接延伸；左侧白色圆形返回按钮 + 居中标题。
class CircleTopBar extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;

  /// 右侧操作区（可选），如消息详情页的「…」更多按钮
  final Widget? trailing;
  final double height;

  const CircleTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.height = 56,
  });

  static const Color _ink = Color(0xFF1C1C1E);

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.only(top: topInset),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
            Positioned(
              left: 16,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onBack ?? () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 10,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.arrow_back_ios_new,
                    size: 17,
                    color: Color(0xFF2C2C2E),
                  ),
                ),
              ),
            ),
            if (trailing != null) Positioned(right: 16, child: trailing!),
          ],
        ),
      ),
    );
  }
}
