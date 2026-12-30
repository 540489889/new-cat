import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/pet/pet_state.dart';
import '../../core/router/app_router.dart';

/// 打开「添加宠物」流程，返回后强制刷新宠物列表。
///
/// 多次调用无副作用：PetState.loadPets 内部有加载中防重入。
Future<void> openAddPetFlow(BuildContext context) async {
  final petState = context.read<PetState>();
  await Navigator.of(context).pushNamed<bool>(AppRoutes.petAdd);
  if (!context.mounted) return;
  await petState.refresh();
}

/// 无宠物空态的统一图标：单个猫剪影。
/// cat-ico 是白色剪影，用 srcIn 染成品牌色浅色。
class NoPetSilhouetteIcon extends StatelessWidget {
  const NoPetSilhouetteIcon({super.key, this.width = 88});

  static const Color _tint = Color(0xFFBFB1B7);

  final double width;

  @override
  Widget build(BuildContext context) {
    return ColorFiltered(
      colorFilter: const ColorFilter.mode(_tint, BlendMode.srcIn),
      child: Image.asset(
        'assets/images/icon/cat-ico.png',
        width: width,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// 新用户还没有宠物时的统一空态引导卡：
/// 猫剪影图标 + 标题 + 描述 + 「添加宠物」主按钮（按钮固定打开添加宠物流程）。
class NoPetGuide extends StatelessWidget {
  const NoPetGuide({
    super.key,
    this.title = '还没有添加宠物',
    this.description = '添加宠物档案后，可以记录成长点滴、查看 AI 画像与专属回忆。',
    this.buttonText = '添加宠物',
    this.compact = false,
    this.transparent = false,
    this.showImage = true,
    this.iconWidget,
  });

  static const Color _brand = Color(0xFF7F6370);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);

  final String title;
  final String description;
  final String buttonText;

  /// 紧凑模式：用于页面内嵌卡片场景（图标更小、内边距更小）。
  final bool compact;

  /// 透明模式：去掉白色卡片底与阴影，内容直接融在页面背景上（首页引导态用）。
  final bool transparent;

  /// 是否显示空态插画；首页已有品牌 logo 时可关闭以简化视觉。
  final bool showImage;

  /// 自定义空态插画；为空时展示默认猫剪影图标。
  final Widget? iconWidget;

  @override
  Widget build(BuildContext context) {
    final icon = iconWidget ??
        NoPetSilhouetteIcon(width: compact ? 88 : 96);
    return Container(
      width: double.infinity,
      padding: transparent
          ? EdgeInsets.zero
          : EdgeInsets.all(compact ? 16 : 20),
      decoration: transparent
          ? null
          : BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF8E6B84).withValues(alpha: 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showImage) ...[
            icon,
            SizedBox(height: compact ? 8 : 12),
          ],
          // 标题与描述留空时不渲染（供首页精简引导态复用）
          if (title.isNotEmpty)
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
          if (title.isNotEmpty && description.isNotEmpty)
            const SizedBox(height: 8),
          if (description.isNotEmpty)
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: _sub,
              ),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 44,
            child: ElevatedButton.icon(
              onPressed: () => openAddPetFlow(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(buttonText),
              style: ElevatedButton.styleFrom(
                backgroundColor: _brand,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 28),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
