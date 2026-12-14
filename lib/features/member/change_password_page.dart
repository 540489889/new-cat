import 'dart:async';

import 'package:flutter/services.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/user/member_api.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 修改密码页（已登录状态，从「个人资料」进入）。
///
/// 流程：
/// 1) `POST /app/member/sendSms` body {scene: 'changepwd', mobile}
/// 2) `POST /app/member/resetPassword` body {code, pwd}
/// 成功后 `pop` 带上服务端提示文案，由资料页 toast 展示。
class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key, required this.mobile});

  /// 当前登录账号手机号（完整号码，验证码发送用）。
  final String mobile;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  static const Color _ink = Color(0xFF4A3F44);
  static const Color _sub = Color(0xFF8C7F85);
  static const Color _bg = Color(0xFFFBF7F8);

  final _codeCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();

  Timer? _timer;
  int _secondsLeft = 0;
  bool _sending = false;
  bool _submitting = false;
  bool _obscure = true;
  bool _guard = false;

  @override
  void dispose() {
    _timer?.cancel();
    _codeCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  /// 脱敏手机号：138****8888
  String get _maskedMobile {
    final mobile = widget.mobile;
    if (mobile.length >= 11) {
      return '${mobile.substring(0, 3)} **** ${mobile.substring(7)}';
    }
    return mobile;
  }

  bool get _codeValid => RegExp(r'^\d{4,6}$').hasMatch(_codeCtrl.text.trim());
  bool get _pwdValid => _pwdCtrl.text.trim().length >= 6;
  bool get _canSubmit => _codeValid && _pwdValid;

  Future<void> _sendCode() async {
    if (_secondsLeft > 0 || _sending) return;
    if (widget.mobile.isEmpty) {
      TToast.showText('当前账号未绑定手机号', context: context);
      return;
    }
    setState(() => _sending = true);
    final res = await MemberApiService.sendSms(
      scene: 'changepwd',
      mobile: widget.mobile,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    TToast.showText(res.message, context: context);
    if (res.isSuccess) {
      setState(() => _secondsLeft = 60);
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _secondsLeft--);
        if (_secondsLeft <= 0) timer.cancel();
      });
    }
  }

  Future<void> _submit() async {
    if (_guard || !_canSubmit) return;
    _guard = true;
    setState(() => _submitting = true);
    final res = await MemberApiService.resetPassword(
      code: _codeCtrl.text.trim(),
      pwd: _pwdCtrl.text,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.isSuccess) {
      // 后端 msg 可能为空：给一个明确文案，避免跳回后弹出空白 toast
      final message =
          res.message.isEmpty ? '密码修改成功，请使用新密码登录' : res.message;
      Navigator.of(context).pop(message);
      return;
    }
    TToast.showText(res.message, context: context);
    _guard = false;
  }

  @override
  Widget build(BuildContext context) {
    final token = context.tTheme;
    final brand = token.brandColor;
    final bottom = MediaQuery.of(context).padding.bottom;

    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        resizeToAvoidBottomInset: false,
        appBar: TNavBar(
          title: const Text('修改密码'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, 24, 24, bottom + 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '修改密码',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '验证码将发送至 $_maskedMobile',
                  style: const TextStyle(fontSize: 14, color: _sub),
                ),
                const SizedBox(height: 32),
                _pill(
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          autofillHints: const [],
                          enableSuggestions: false,
                          autocorrect: false,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 16, color: _ink),
                          decoration: _decoration('短信验证码'),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _secondsLeft > 0 || _sending ? null : _sendCode,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: Text(
                            _secondsLeft > 0
                                ? '${_secondsLeft}s 后重发'
                                : _sending
                                ? '发送中...'
                                : '获取验证码',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: _secondsLeft > 0
                                  ? const Color(0xFFC4B3BB)
                                  : brand,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _pill(
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _pwdCtrl,
                          keyboardType: TextInputType.visiblePassword,
                          obscureText: _obscure,
                          autofillHints: const [],
                          enableSuggestions: false,
                          autocorrect: false,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 16, color: _ink),
                          decoration: _decoration('新密码（至少 6 位）'),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _obscure = !_obscure),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: Icon(
                            _obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 18,
                            color: const Color(0xFF9C8C95),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _submitting || !_canSubmit ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: brand,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFC9BCC2),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            '确认修改',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '新密码至少 6 位，修改成功后请使用新密码登录。',
                  style: TextStyle(fontSize: 12, color: _sub, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFFC0AEB7), fontSize: 15),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      counterText: '',
    );
  }

  Widget _pill({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
      ),
      child: child,
    );
  }
}
