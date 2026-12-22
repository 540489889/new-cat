import 'package:flutter/material.dart';

/// 项目通用无数据空态：统一使用空纸箱 + 猫爪印插画 + 提示文案。
///
/// - 默认（页面级空态）：图标 96，下方文案间距 10。
/// - [compact] 为 true 时用于卡片/列表内的小型空态（图标 64，间距 6，字号 12）。
class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    this.text = '暂无数据',
    this.compact = false,
    this.iconSize,
    this.iconAsset,
    this.action,
  });

  /// 空态提示文案。
  final String text;

  /// 是否使用紧凑样式（卡片内使用）。
  final bool compact;

  /// 自定义图标尺寸，不传则按 [compact] 取 64 / 96。
  final double? iconSize;

  /// 自定义空态图标资源，不传使用通用无数据图标。
  final String? iconAsset;

  /// 文案下方的操作区（如按钮），可选。
  final Widget? action;

  /// 通用无数据图标资源。
  static const String defaultIconAsset = 'assets/images/empty_data.png';

  @override
  Widget build(BuildContext context) {
    final size = iconSize ?? (compact ? 64.0 : 96.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Image.asset(
          iconAsset ?? defaultIconAsset,
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
        SizedBox(height: compact ? 6 : 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: compact ? 12 : 13,
            color: const Color(0xFFA8A0A6),
            height: 1.4,
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: 12),
          action!,
        ],
      ],
    );
  }
}
