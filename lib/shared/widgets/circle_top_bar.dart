import 'package:flutter/material.dart';

/// 通用二级页顶部导航栏（全 App 二级页统一风格）：
/// 不铺白色 AppBar 背景，页面底色直接延伸；左侧白色圆形返回按钮 + 居中标题。
///
/// 两种用法均自带状态栏安全区避让（与 TNavBar useSafeArea 一致）：
/// - 放在 `body: Column` 顶部（默认，`inAppBar: false`）；
/// - 直接作为 `Scaffold.appBar`（`inAppBar: true`）：透明背景让页面底色延伸，
///   替换 TNavBar 时无需改动 body 结构。
class CircleTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onBack;

  /// 右侧操作区（可选），如消息详情页的「…」更多按钮
  final Widget? trailing;
  final double height;

  /// 是否显示左侧圆形返回按钮（支付成功等无需返回的页面置 false）
  final bool showBack;

  /// 保留参数以兼容调用点；两种用法都需自行避让状态栏，故不影响布局
  final bool inAppBar;

  const CircleTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.height = 56,
    this.showBack = true,
    this.inAppBar = false,
  });

  static const Color _ink = Color(0xFF1C1C1E);

  /// 与 TNavBar 一致：preferredSize 只报内容高度，状态栏高度由 Scaffold 额外计入
  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    // 作为 appBar：Scaffold 给 appBar 传完整 padding.top（removeTopPadding: false）；
    // 作为 body Column 首项：body 也保留 padding.top。两种都需自行加状态栏高度。
    final topInset = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.only(top: topInset),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 标题居中且限制最大宽度，长标题省略号，不与左右按钮重叠
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width - 152,
              ),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: _ink,
                ),
              ),
            ),
            if (showBack)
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
