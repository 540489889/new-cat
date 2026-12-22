import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 设备模块统一配色，对齐当前项目主题（暖米底 + 玫瑰棕品牌色）。
class DeviceColors {
  DeviceColors._();

  /// 品牌主色（与 AppTheme.brandColor 一致）
  static const Color brand = AppTheme.brandColor;
  static const Color brandDark = Color(0xFF6A5460);

  /// 页面暖米底
  static const Color bg = Color(0xFFF7F2ED);

  /// 卡片/面板白底
  static const Color card = Colors.white;

  /// 浅暖白（图标/设备图底）
  static const Color cardBg = Color(0xFFF7F5F0);

  /// 主文字 / 次要文字 / 更浅文字
  static const Color ink = Color(0xFF3D2E33);
  static const Color sub = Color(0xFFA89EA2);
  static const Color faint = Color(0xFFC0B5B9);

  /// 细分隔线 / 浅品牌底
  static const Color divider = Color(0xFFF1EAE4);
  static const Color soft = Color(0xFFF4EEF1);

  /// 语义色（沿用设置页的绿/橙/红标签色）
  static const Color success = Color(0xFF4E9B58);
  static const Color successBg = Color(0xFFE7F2E7);
  static const Color warnBg = Color(0xFFFBEEE0);
  static const Color warnInk = Color(0xFFD98E3B);
  static const Color error = Color(0xFFD9534F);
  static const Color errorBg = Color(0xFFFBEAEA);

  /// 统一卡片外观：白底、18 圆角、无阴影
  static BoxDecoration cardDecoration({double radius = 16}) => BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A3D2E33),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      );

  /// 统一 AppBar 外观
  static AppBarTheme barTheme() => AppBarTheme(
        backgroundColor: bg,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        iconTheme: const IconThemeData(color: ink),
      );

  /// 统一输入框外观
  static InputDecoration inputDecoration({
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) =>
      InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 14, color: sub),
        prefixIcon: Icon(prefixIcon, color: sub, size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brand, width: 1.4),
        ),
      );
}
