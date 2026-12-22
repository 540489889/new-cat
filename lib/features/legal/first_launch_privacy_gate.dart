import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../config/api_config.dart';
import 'legal_page.dart';

/// 首次安装启动的隐私政策同意弹窗。
///
/// 行为对齐主流 app 的首次启动隐私弹窗：
/// - 首次安装启动（本地未记录同意）时，在启动图 / 登录页之上弹出不可绕过的模态弹窗；
/// - 正文内的《隐私政策》《用户协议》为可点击链接，点击进入应用内协议页；
/// - 点「同意」后才允许继续使用（持久化标记，之后启动不再弹出）；
/// - 点「取消」退出应用（Android 返回键也已被拦截，不会绕过弹窗进入页面）。
class FirstLaunchPrivacyGate extends StatefulWidget {
  const FirstLaunchPrivacyGate({
    super.key,
    required this.child,
    this.onAccepted,
  });

  final Widget child;

  /// 已同意隐私政策时回调（含本地已有同意记录的情况）：
  /// 供外层启动页控制「启动图动画/淡出只在同意后开始」。
  final VoidCallback? onAccepted;

  @override
  State<FirstLaunchPrivacyGate> createState() => _FirstLaunchPrivacyGateState();
}

class _FirstLaunchPrivacyGateState extends State<FirstLaunchPrivacyGate> {
  /// 本地同意标记（带版本号：隐私政策大改版时可升 key 重新弹窗）。
  static const String _prefsKey = 'privacy_policy_accepted_v1';
  static const Color _cancelGray = Color(0xFF999999);

  bool _checked = false;
  bool _accepted = false;

  late final TapGestureRecognizer _privacyRecognizer = TapGestureRecognizer()
    ..onTap = () => _openAgreement(ApiConfig.privacyUrl);
  late final TapGestureRecognizer _userAgreementRecognizer =
      TapGestureRecognizer()
        ..onTap = () => _openAgreement(ApiConfig.userAgreementUrl);

  @override
  void initState() {
    super.initState();
    _loadConsent();
  }

  @override
  void dispose() {
    _privacyRecognizer.dispose();
    _userAgreementRecognizer.dispose();
    super.dispose();
  }

  Future<void> _loadConsent() async {
    bool accepted = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      accepted = prefs.getBool(_prefsKey) ?? false;
    } catch (_) {
      // 读取失败按未同意处理（首次启动弹窗更符合合规要求）
    }
    if (!mounted) return;
    setState(() {
      _accepted = accepted;
      _checked = true;
    });
    if (accepted) widget.onAccepted?.call();
  }

  Future<void> _accept() async {
    setState(() => _accepted = true);
    widget.onAccepted?.call();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, true);
    } catch (_) {
      // 写入失败不影响本次使用，下次启动会再次弹窗
    }
  }

  void _cancel() {
    // 未同意隐私政策不允许进入应用：退出 App（Android 根路由返回会走此逻辑）
    SystemNavigator.pop();
  }

  void _openAgreement(String url) {
    openInAppLink(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final showDialog = _checked && !_accepted;
    return Stack(
      fit: StackFit.expand,
      children: [
        PopScope(canPop: !showDialog, child: widget.child),
        if (showDialog) ...[
          const ModalBarrier(dismissible: false, color: Color(0x8C000000)),
          Center(child: _buildDialog()),
        ],
      ],
    );
  }

  Widget _buildDialog() {
    final maxH = MediaQuery.of(context).size.height * 0.72;
    // 链接与「同意」按钮统一使用项目主题品牌色（随浅色 / 深色主题自动切换）
    final brand = context.tTheme.brandColor;
    const bodyStyle = TextStyle(
      fontSize: 14.5,
      height: 1.75,
      color: Color(0xFF333333),
    );
    final linkStyle = bodyStyle.copyWith(color: brand);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 340, maxHeight: maxH),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 22),
              const Center(
                child: Text(
                  '隐私政策',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF222222),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text.rich(
                    TextSpan(
                      style: bodyStyle,
                      children: [
                        const TextSpan(text: '欢迎使用只创宠物！\n'),
                        const TextSpan(
                          text: '请在使用前仔细阅读并充分理解我们的隐私政策。'
                              '我们会按照相关法律法规要求，说明如何收集、使用、存储和保护您的个人信息。\n',
                        ),
                        const TextSpan(
                          text: '请花一些时间熟悉我们的隐私政策，如果您有任何问题，请告诉我们。',
                        ),
                        TextSpan(
                          text: '《只创宠物隐私政策》',
                          style: linkStyle,
                          recognizer: _privacyRecognizer,
                        ),
                        const TextSpan(text: '、'),
                        TextSpan(
                          text: '《用户协议》',
                          style: linkStyle,
                          recognizer: _userAgreementRecognizer,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Divider(height: 1, thickness: 1, color: Color(0xFFEEEEEE)),
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _cancel,
                        child: const Center(
                          child: Text(
                            '取消',
                            style: TextStyle(
                              fontSize: 16,
                              color: _cancelGray,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(
                      height: 24,
                      child: VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Color(0xFFEEEEEE),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _accept,
                        child: Center(
                          child: Text(
                            '同意',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: brand,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
