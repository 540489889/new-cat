import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/auth_gate.dart';
import '../legal/first_launch_privacy_gate.dart';

/// 启动页闸门：首帧用 Flutter 展示全屏启动图，再淡出露出 [AuthGate]。
///
/// 背景：原生启动图由 `LaunchTheme.windowBackground=@drawable/launch_background`
/// 提供（Android 12+ 的 `values-v31/styles.xml` 已清空覆盖，避免系统
/// SplashScreen 只画纯色 + 小图标）。但原生启动窗口与 Flutter 首帧之间
/// 仍可能有一瞬空档，这里用 Dart 侧首帧补同一张全屏启动图做桥接：
/// 原生阶段展示 `launch_image.png`， Flutter 首帧由本页继续展示同名资源，
/// 颜色与画面衔接无跳变；底层 [AuthGate] 同时在后台完成登录态恢复。
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with TickerProviderStateMixin {
  /// 启动图最短展示时长（含加载图片/登录态恢复的缓冲）
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..addStatusListener(_onHoldStatus);

  /// 淡出动画：0 → 1 对应透明度 1 → 0
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  )..addStatusListener(_onFadeStatus);

  bool _removed = false;

  /// 启动图倒计时是否已开始（只在用户同意隐私政策 / 本地已同意后才开始）。
  bool _holdStarted = false;

  /// 隐私政策是否已同意。未同意时不构建底层 [AuthGate]（即不创建登录页），
  /// 否则登录页 initState 会自动检测并直接拉起 AliAuth 原生全屏授权页，
  /// 该原生页层级在 Flutter 之上，会盖住隐私政策弹窗，表现为未同意就弹出一键登录。
  bool _consentAccepted = false;

  @override
  void initState() {
    super.initState();
    // 不在 initState 里直接启动 _hold：等待 FirstLaunchPrivacyGate 确认已同意
    // 隐私政策后再启动，未同意前启动图一直停留在屏幕上，不会淡出露出登录页。
  }

  /// 隐私政策已同意（本地已有记录或用户刚点「同意」）：
  /// 构建底层 AuthGate + 启动倒计时 → 淡出。
  void _onPrivacyAccepted() {
    if (!mounted) return;
    if (!_consentAccepted) {
      setState(() => _consentAccepted = true);
    }
    _startHold();
  }

  /// 启动图倒计时启动（只触发一次）。
  void _startHold() {
    if (_holdStarted || !mounted) return;
    _holdStarted = true;
    _hold.forward();
  }

  void _onHoldStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _fade.forward();
    }
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _removed = true);
    }
  }

  @override
  void dispose() {
    _hold.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 首次安装启动时，隐私政策同意弹窗覆盖在启动图 / 登录页之上（不可绕过）；
    // 未同意前不构建 AuthGate / 登录页（避免其自动拉起一键登录原生授权页盖住弹窗），
    // 且启动图不开始倒计时、不淡出（onAccepted 才触发 _startHold）。
    return FirstLaunchPrivacyGate(
      onAccepted: _onPrivacyAccepted,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_consentAccepted)
            const AuthGate()
          else
            const ColoredBox(color: Color(0xFFA58B96)),
          if (!_removed)
            // 始终忽略点击：启动图仅做视觉过渡，不拦截底层交互
            IgnorePointer(
              child: FadeTransition(
                opacity: Tween<double>(begin: 1.0, end: 0.0).animate(_fade),
                child: const _SplashView(),
              ),
            ),
        ],
      ),
    );
  }
}

/// 全屏启动图（native 启动图为 1080x2348 的 resize 版本，避免直接解码
/// 3618x7866 的 start.png 带来上百 MB 的内存占用）。
class _SplashView extends StatelessWidget {
  const _SplashView();

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        // iOS 上与 Android 取值方向相反
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFFA58B96),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: ColoredBox(
        color: const Color(0xFFA58B96),
        child: Image.asset(
          'assets/images/launch_image.png',
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}
