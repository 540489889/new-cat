import 'package:flutter/material.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/auth/auth_service.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 设置页：目前只保留退出登录。
/// 外观模式（浅色 / 深色 / 跟随系统）已迁到「个人资料」页。
class SettingPrefsPage extends StatelessWidget {
  const SettingPrefsPage({super.key});

  // 与「我的」页一致的设计稿色板
  static const Color _bg = Color(0xFFF7F2ED); // 页面暖米底
  static const Color _sub = Color(0xFFA89EA2); // 次要文字
  static const Color _red = Color(0xFFE05A5A); // 退出登录红

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: TNavBar(
          title: const Text('设置'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            // 退出登录：白卡红字行（参考 f-cat user_profile 的退出登录样式）
            _Card(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _confirmLogout(context),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                  child: Row(
                    children: [
                      Icon(Icons.logout_rounded, size: 20, color: _red),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text('退出登录',
                            style: TextStyle(fontSize: 15, color: _red)),
                      ),
                      Icon(Icons.chevron_right,
                          size: 16, color: SettingPrefsPage._sub),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 退出登录确认弹窗：复用通用确认弹窗（白底圆角 + 双胶囊按钮）。
  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showConfirmDialog(
      context,
      content: '确定要退出当前账号吗？',
      confirmText: '退出登录',
      danger: true,
    );
    if (ok) {
      // 登出会同步 notifyListeners；AuthGate 检测到登出后会 popUntil
      // 清掉包括本页在内的二级路由，这里不做 Navigator 跳转。
      await AuthService.instance.logout();
    }
  }
}

/// 白色圆角卡片
class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}


