import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ali_auth/ali_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';
import 'package:wechat_bridge/wechat_bridge.dart';

import '../../config/api_config.dart';
import '../../core/auth/auth_gate.dart'
    show registerWechatCallback, unregisterWechatCallback;
import '../../core/auth/auth_service.dart';
import '../../core/router/app_router.dart';
import '../../features/legal/legal_page.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 登录页：设备支持一键登录时，进入页面即自动拉起阿里云 AliAuth 的
/// 全屏授权页（PageType.fullPort，即本机号码一键登录全屏 UI），
/// 不支持 / 取消 / 失败时回落到页面自身的验证码登录。
/// 微信、苹果登录作为底部第三方入口常驻。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  bool _agreed = false;
  bool _submitting = false;

  /// 背景光斑动画（整页循环，仅装饰，不拦截点击）。
  late final AnimationController _bgController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat();

  /// 正在请求的第三方登录图标资源路径。只让被点的那个图标转圈，
  /// 其余图标保持静止（但一并禁用点击，避免重复拉起授权）。
  /// 验证码登录按钮仍用 _submitting，两者互不影响。
  String? _submittingSocial;
  static const _wechatAsset = 'assets/images/icon/login-1.png';
  static const _appleAsset = 'assets/images/icon/login-2.png';
  static const _oneClickAsset = 'assets/images/icon/login-3.png';

  /// 已处理的微信授权 code：MethodChannel 与 respStream 可能同时回调，
  /// 同一个 code 只处理一次（微信 code 一次性，重复用必失败）。
  String? _handledWechatCode;

  /// 一键登录是否已完成（拿到 token 后走后端成功），避免超时回落抢跑。
  bool _mobileAuthDone = false;

  /// 当前设备是否支持一键登录（SIM 卡为三大运营商 + 有网络 + 插件可用）。
  /// 默认 false：检测完成前不显示一键登录入口、不自动拉起。
  bool _oneClickSupported = false;

  /// AliAuth 无响应兜底：超时后自动回落到验证码登录。
  Timer? _aliAuthTimeout;

  // SK 凭证：与 f-cat 共用（同包名 pet.jolipaw.app + 同签名）。
  static const String _androidSk =
      'hlYZMVTt+HRwZo7YYBmiY3Mmddtmhaim6zC9uUmd7eAdSAuvtB7l7aSPySwDgDWmGmRdBueHGT6gvrJ41Ed1gM8ZZ3Tz9P5vq7LxbWQdgAqhDUQPuPq5lXDJiUI5ya0Vpa9GH/t5mwi1UwPByAhLJgSngcvqIM0Ppwbb4glSBuDLGabsqx36554sOxc6smvbQPHK+CLMR45d68h4HAZfwD2SSQRMrk6sZIVAZTIXexv6u3ribn1VVIlmjtxFT4VgsqdFrxGytwPhoWU8Dt4WpI4JWqXFgTM0qSWdcWcpJ8o=';
  static const String _iosSk =
      'UVPdnrl0/TshSU81f/ttUi9NPe2juqKl6820ufMR/3F96IVmhX7U5onkMxO5Lp5z29CFfDZkMvRVXzyRjj+TGsfEs56+LVAAFOFrUQ4nLqcn2cmntgSR4WvNMVf/JbxeZLuwEck3uI6A7foHfUqtndlpdRZTMJA/DgTMhue+TeEtzMwdqCpk54w9tP7ysUfm4Wo+s/g48UBAj29G3KltyF+AjC5x11spdtPsoJQwr9rEs/F8AVAKI1pTms22qibv';

  // 登录表单（手机号两种方式共用）
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  Timer? _countdownTimer;
  int _countdown = 0;

  /// 当前登录方式：验证码 / 手机号 + 密码
  _LoginMode _mode = _LoginMode.code;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    // 微信授权回调入口（main.dart 的 MethodChannel / respStream 写入）。
    // 用 register 而非直接赋值：冷启动时 code 可能早于本页注册到达，会被暂存并在此补发。
    registerWechatCallback((code) {
      // MethodChannel 与 respStream 可能先后送到同一个 code，去重避免重复请求
      // （微信 code 一次性，第二次使用会失败并弹错误提示）。
      if (code == _handledWechatCode) return;
      _handledWechatCode = code;
      _handleWechatAuth(code);
    });

    // 一键登录：先检测设备是否支持（SIM 运营商 + 网络 + 插件可用），
    // 支持则直接拉起 SDK 全屏授权页，否则停留在验证码登录页。
    _detectOneClickSupport();
  }

  /// 检测当前设备是否支持一键登录：
  /// 1) 必须是移动端且插件可用；
  /// 2) getCurrentCarrierName 返回中国移动/联通/电信之一（即有可用 SIM）；
  /// 3) checkCellularDataEnable 报告有网络。
  /// 任一环节异常（如插件未注册 MissingPluginException）都视为不支持。
  Future<void> _detectOneClickSupport() async {
    if (kIsWeb) return;
    try {
      final carrier = await AliAuth.getCurrentCarrierName();
      final network = await AliAuth.checkCellularDataEnable;
      final hasCarrier = const ['中国移动', '中国联通', '中国电信']
          .contains(carrier.trim());
      // 网络检测仅作参考：Android 返回 Map{code:0|1}，iOS 格式可能不同；
      // 一键登录在有可用 SIM（三大运营商）时即使 WiFi 也能用，故 SIM 为准，
      // 网络字段只在明确拿到 code 且为 0（无网络）时才否决。
      final networkCode = network is Map ? network['code'] : null;
      final noNetwork = networkCode == 0 || networkCode == '0';
      final supported = hasCarrier && !noNetwork;
      debugPrint('一键登录能力检测: carrier=$carrier, network=$network, supported=$supported');
      if (!mounted) return;
      setState(() => _oneClickSupported = supported);
      if (supported) {
        // 支持 → 直接拉起 SDK 全屏授权页（本机号码一键登录全屏 UI），
        // 不再经过自绘中间页；取消/失败由底层验证码页兜底。
        _setupAliAuthListener();
        _launchAliAuth();
      }
    } catch (e) {
      // 插件不可用/检测失败：不显示一键入口，停留在验证码登录页
      debugPrint('一键登录能力检测失败，使用验证码登录: $e');
    }
  }

  @override
  void dispose() {
    unregisterWechatCallback();
    _bgController.dispose();
    _aliAuthTimeout?.cancel();
    _countdownTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  // ---------------- 一键登录（阿里云 AliAuth） ----------------

  /// 注册一键登录事件回调：
  /// 600000=拿到运营商 token；700001/600015 等=点更多/取消→回落；
  /// 600011/600013/600014/600024 等=失败→回落。
  void _setupAliAuthListener() {
    if (kIsWeb) return;
    try {
      AliAuth.loginListen(
        onEvent: (event) {
          if (!mounted || _mobileAuthDone) return;
          final code = event['code']?.toString();
          debugPrint('AliAuth event: $event');
          if (code == '600000' && event['data'] != null) {
            final raw = event['data'];
            final token = raw is String
                ? raw
                : (raw is Map ? raw['token'] as String? : null);
            if (token != null && token.isNotEmpty) {
              _aliAuthTimeout?.cancel();
              _handleMobileAuth(token);
            }
            return;
          }
          // 授权页内正常交互，不能关闭授权页（未勾协议的 toast 由 SDK 原生层弹出，
          // 层级在授权页之上）：700002=点登录按钮、700003=勾选协议、
          // 700004=点协议富文本、700006~700010=二次弹窗交互、
          // 600001=唤起授权页成功、600016=预取号成功、600024=终端支持认证、
          // 500002=校验成功、500004=插件监听就绪、700020=授权页已销毁、
          // 600019=点击第三方按钮
          if (code == '700002' ||
              code == '700003' ||
              code == '700004' ||
              code == '700006' ||
              code == '700007' ||
              code == '700008' ||
              code == '700009' ||
              code == '700010' ||
              code == '700020' ||
              code == '600001' ||
              code == '600016' ||
              code == '600024' ||
              code == '500002' ||
              code == '500004' ||
              code == '600019') {
            return;
          }
          // 用户点「切换其他登录方式」/ 蜂窝网络未开启 → 关闭授权页，露出底层验证码页
          // 700001=切换其他方式；600008=蜂窝网络未开启
          if (code == '700001' || code == '600008') {
            _dismissAliAuth();
            return;
          }
          // 用户取消 / 一键登录失败（唤起失败、获取运营商配置失败、终端不安全、
          // 未检测到 SIM、无法判断运营商、未知异常、AppID 密钥错误、未初始化 SDK、
          // 自定义控件异常、参数错误、授权页已加载时重复取号、SDK 不可用）
          // → 关闭授权页，露出底层验证码页
          if (code == '700000' ||
              code == '600002' ||
              code == '600004' ||
              code == '600005' ||
              code == '600007' ||
              code == '600009' ||
              code == '600010' ||
              code == '600011' ||
              code == '600013' ||
              code == '600014' ||
              code == '600015' ||
              code == '600017' ||
              code == '600018' ||
              code == '600021' ||
              code == '600023' ||
              code == '600025' ||
              code == '600026' ||
              code == '500000' ||
              code == '500005') {
            _dismissAliAuth();
          }
        },
        onError: (error) {
          debugPrint('AliAuth listen error: $error');
        },
      );
    } catch (e) {
      // flutter test / 桌面端无原生插件时忽略，不影响验证码登录
      debugPrint('AliAuth.loginListen 不可用: $e');
    }
  }

  /// 启动 AliAuth 超时保护：全屏页用户需要阅读/勾选协议，给 30 秒，
  /// 超时仍无结果才关闭授权页、回落到底层验证码页。
  void _startAliAuthTimeout() {
    _aliAuthTimeout?.cancel();
    _aliAuthTimeout = Timer(const Duration(seconds: 30), () {
      if (mounted && !_mobileAuthDone) {
        debugPrint('AliAuth 超时，回落到验证码登录');
        _dismissAliAuth();
      }
    });
  }

  /// 关闭授权页 + 清转圈，露出底层验证码页（如需重试可点一键登录图标）。
  void _dismissAliAuth() {
    _aliAuthTimeout?.cancel();
    if (mounted) setState(() => _submittingSocial = null);
    // quitPage 返回 Future，异常是异步抛出的，必须 unawaited().catchError
    // 吞掉，否则无原生插件时 MissingPluginException 会变成未捕获异常崩溃。
    AliAuth.quitPage().catchError((Object e) {
      debugPrint('AliAuth.quitPage 不可用（忽略）: $e');
    });
  }

  /// 构造一键登录授权页 UI 参数：SDK 全屏竖屏授权页（PageType.fullPort）。
  /// 这一页本身就是「本机号码一键登录的全屏 UI」，无需 Flutter 自绘中间页。
  AliAuthModel _buildLoginModel() {
    final view = ui.PlatformDispatcher.instance.views.first;
    final screenHeight =
        (view.physicalSize.height / view.devicePixelRatio).floor();
    // 全屏授权页按整屏高度分布各区块（相对导航栏顶部的 dp 偏移）。
    final int unit = (screenHeight / 8).floor();
    const int logoH = 70;
    final int logoY = (unit * 0.9).round();
    // slogan（"中国移动提供认证服务"等运营商文案）显式放到 logo 下方，
    // 不用 SDK 默认值，避免它与 logo 重叠。
    final int sloganY = logoY + logoH + (unit * 0.16).round();
    final int numY = sloganY + (unit * 0.45).round();
    final int btnY = numY + (unit * 0.8).round();
    // 按钮高度匹配 logo_btn_bg.png 的宽高比（约 6.9:1，按钮宽约 320dp → 高约 47dp）。
    const int btnH = 48;
    final int switchY = btnY + btnH + (unit * 0.35).round();
    return AliAuthModel(
      _androidSk,
      _iosSk,
      isDebug: false,
      autoQuitPage: true,
      pageType: PageType.fullPort,
      statusBarColor: '#00000000',
      bottomNavColor: '#FFFFFF',
      lightColor: true,
      isStatusBarHidden: false,
      statusBarUIFlag: UIFAG.systemUiFalgLayoutFullscreen,
      navHidden: true,
      logoOffsetY: logoY,
      logoImgPath: 'assets/images/logo.png',
      logoHidden: false,
      logoWidth: 70,
      logoHeight: logoH,
      logoScaleType: ScaleType.fitXy,
      sloganHidden: false,
      sloganOffsetY: sloganY,
      sloganTextColor: '#666666',
      sloganTextSize: 13,
      numberColor: '#333333',
      numFieldOffsetY: numY,
      numberFieldOffsetX: 0,
      numberLayoutGravity: Gravity.centerHorizntal,
      logBtnText: '本机号码一键登录',
      logBtnTextSize: 16,
      logBtnTextColor: '#FFFFFF',
      logBtnHeight: btnH,
      logBtnOffsetY: btnY,
      logBtnOffsetX: 0,
      logBtnMarginLeftAndRight: 20,
      logBtnLayoutGravity: Gravity.centerHorizntal,
      // 保留 SDK 原生层的协议 toast（在授权页之上，层级正确）。
      logBtnToastHidden: false,
      // 必须为逗号分隔的 3 张图（正常/按下/禁用）两端才生效；三态复用同一张。
      logBtnBackgroundPath: [
        'assets/images/icon/logo_btn_bg.png',
        'assets/images/icon/logo_btn_bg.png',
        'assets/images/icon/logo_btn_bg.png',
      ].join(','),
      switchAccText: '验证码登录',
      switchOffsetY: switchY,
      switchOffsetY_B: -1,
      switchAccTextColor: '#666666',
      switchAccTextSize: 16,
      protocolOneName: '《用户协议》',
      protocolOneURL: ApiConfig.userAgreementUrl,
      protocolTwoName: '《隐私政策》',
      protocolTwoURL: ApiConfig.privacyUrl,
      protocolCustomColor: '#FF7A47',
      protocolColor: '#999999',
      protocolLayoutGravity: Gravity.centerHorizntal,
      protocolGravity: Gravity.centerHorizntal,
      privacyTextSize: 12,
      privacyMargin: 28,
      privacyBefore: '我已阅读并同意',
      privacyEnd: '',
      vendorPrivacyPrefix: '《',
      vendorPrivacySuffix: '》',
      checkBoxWidth: 15,
      checkBoxHeight: 15,
      checkboxHidden: false,
      // 用主题色勾选图，避免 SDK 默认勾选框在白色背景上看不清。
      uncheckedImgPath: 'assets/images/icon/checkbox_unchecked.png',
      checkedImgPath: 'assets/images/icon/checkbox_checked.png',
      privacyState: false,
      // 不显示 SDK 授权页内置的第三方登录按钮（微信 / 苹果）。
      isHiddenCustom: true,
      // SDK 全屏授权页背景沿用登录页的 logo-bg.png（默认 scaleAspectFill 铺满）。
      pageBackgroundPath: 'assets/images/logo-bg.png',
      backgroundImageContentMode: ContentMode.scaleAspectFill,
    );
  }

  Future<void> _launchAliAuth() async {
    if (!mounted) return;
    setState(() => _submittingSocial = _oneClickAsset);
    _startAliAuthTimeout();
    try {
      // 非延时模式（isDelay=false）下插件原生层在 initSdk 内部就已直接拉起授权页
      // （Android OneKeyLoginPublic 构造函数 → oneKeyLogin()，iOS initSdk → loginWithModel），
      // 且原生端不会回调 initSdk 的 MethodChannel result（两端都一样），
      // 所以这里不能 await（否则后续代码永不执行），也无需再调 login()
      // （login() 会走 startLogin → 先 quitLoginPage 再 getLoginToken，导致授权页被重复关闭重启）。
      // 用 unawaited + catchError 接住 _events 未就绪时的 PlatformException。
      unawaited(
        AliAuth.initSdk(_buildLoginModel()).catchError((Object e) {
          debugPrint('一键登录 initSdk 失败: $e');
          if (mounted) _dismissAliAuth();
        }),
      );
    } catch (e) {
      debugPrint('一键登录拉起失败: $e');
      _dismissAliAuth();
    }
  }

  /// 拿到运营商 token → 后端换登录态。
  Future<void> _handleMobileAuth(String token) async {
    if (!mounted) return;
    setState(() => _submittingSocial = _oneClickAsset);
    try {
      final res = await AuthService.instance.loginByMobileAuth(token);
      if (!mounted) return;
      if (res.isSuccess) {
        _mobileAuthDone = true;
        _aliAuthTimeout?.cancel();
        // 先关掉 SDK 授权页（原生 LoginAuthActivity），否则它的 loading 会盖住首页。
        // autoQuitPage 在部分机型上未生效，这里显式关闭；异常吞掉避免 MissingPlugin。
        AliAuth.quitPage().catchError((Object e) {
          debugPrint('AliAuth.quitPage(登录成功后) 不可用（忽略）: $e');
        });
        await AuthService.instance.applyMobileAuthLogin(res);
        // AuthGate 监听 AuthService，登录态一变自动切首页
      } else {
        TToast.showText(res.message, context: context);
        _dismissAliAuth();
      }
    } catch (e) {
      if (mounted) TToast.showText('一键登录异常：$e', context: context);
      _dismissAliAuth();
    }
  }

  // ---------------- 验证码登录 ----------------

  bool get _phoneValid =>
      RegExp(r'^1\d{10}$').hasMatch(_phoneController.text.trim());
  bool get _codeValid =>
      RegExp(r'^\d{4,6}$').hasMatch(_codeController.text.trim());
  bool get _passwordValid => _passwordController.text.trim().length >= 6;

  void _ensureAgreed(VoidCallback submit) {
    if (_agreed) {
      submit();
      return;
    }
    _showProtocolDialog(onAgree: submit);
  }

  Future<void> _submitCode() async {
    if (_submitting) return;
    if (!_phoneValid || !_codeValid) {
      TToast.showText('请输入正确的手机号和验证码', context: context);
      return;
    }
    _ensureAgreed(() async {
      setState(() => _submitting = true);
      final res = await AuthService.instance.loginByMobileCode(
        _phoneController.text.trim(),
        _codeController.text.trim(),
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      if (!res.isSuccess) {
        TToast.showText(res.message, context: context);
      }
    });
  }

  Future<void> _submitPassword() async {
    if (_submitting) return;
    if (!_phoneValid || !_passwordValid) {
      TToast.showText('请输入正确的手机号和密码（至少 6 位）', context: context);
      return;
    }
    _ensureAgreed(() async {
      setState(() => _submitting = true);
      final res = await AuthService.instance.loginByPassword(
        _phoneController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      if (!res.isSuccess) {
        TToast.showText(res.message, context: context);
      }
    });
  }

  /// 忘记密码：跳转重置密码页，重置成功后切回密码登录并清空旧密码。
  Future<void> _openForgotPassword() async {
    final message = await Navigator.of(context).pushNamed<String>(
      AppRoutes.forgetPassword,
      arguments: _phoneController.text.trim(),
    );
    if (!mounted || message == null) return;
    setState(() {
      _mode = _LoginMode.password;
      _passwordController.clear();
    });
    TToast.showText(
      message.isEmpty ? '密码已重置，请使用新密码登录' : message,
      context: context,
    );
  }

  Future<void> _sendCode() async {
    if (!_phoneValid) {
      TToast.showText('请输入正确的手机号', context: context);
      return;
    }
    if (_countdown > 0) return;
    setState(() => _submitting = true);
    final res = await AuthService.sendSmsCode(_phoneController.text.trim());
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.isSuccess) {
      TToast.showText(res.message, context: context);
      setState(() => _countdown = 60);
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _countdown--);
        if (_countdown <= 0) timer.cancel();
      });
    } else {
      TToast.showText(res.message, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final token = context.tTheme;
    // 整页统一浅暖白底色 + 柔和漂浮光斑背景动画，不做上下分色 / 花纹背景
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: const Color(0xFFFDFAF9),
        body: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _LoginBackgroundPainter(
                      color: token.brandColor,
                      animation: _bgController,
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minHeight: constraints.maxHeight),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 内容整体在页面垂直方向均衡居中（空白分布在上下而非中间）
                            const Spacer(flex: 2),
                            _buildBrandHeader(token),
                            const SizedBox(height: 44),
                            // 默认验证码登录；输入框右下方仅保留一个「密码登录」文字入口，
                            // 切到密码登录后相应变为「验证码登录」入口。
                            _buildCodeBody(token),
                            const SizedBox(height: 58),
                            _buildSocialLogins(token),
                            const SizedBox(height: 24),
                            _buildAgreement(token),
                            const Spacer(flex: 3),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 顶部欢迎标题区。
  Widget _buildBrandHeader(TThemeData token) {
    return const Column(
      children: [
        Text(
          '欢迎来到 JOLIPAW',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: Color(0xFF4A3F44),
            letterSpacing: 0.4,
          ),
        ),
        SizedBox(height: 8),
        Text(
          '开启智能养宠生活',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: Color(0xFF8C7F85),
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildCodeBody(TThemeData token) {
    final isCode = _mode == _LoginMode.code;
    final brand = token.brandColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PillTextField(
          prefix: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '+86',
                style: TextStyle(
                  color: const Color(0xFF4A3F44),
                  fontSize: token.fontBodyLarge?.size ?? 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: const Color(0xFFEFE1E6),
              ),
            ],
          ),
          hint: '手机号',
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          maxLength: 11,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 18),
        if (isCode)
          _PillTextField(
            hint: '验证码',
            controller: _codeController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onChanged: (_) => setState(() {}),
            suffix: GestureDetector(
              onTap: _countdown > 0 ? null : () => _sendCode(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 1,
                    height: 16,
                    margin: const EdgeInsets.only(right: 10),
                    color: const Color(0xFFEFE1E6),
                  ),
                  Text(
                    _countdown > 0 ? '${_countdown}s 后重发' : '发送验证码',
                    style: TextStyle(
                      color: _countdown > 0 ? const Color(0xFFC4B3BB) : brand,
                      fontSize: token.fontBodySmall?.size ?? 12,
                      fontWeight:
                          _countdown > 0 ? FontWeight.w400 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          _PillTextField(
            hint: '密码（至少 6 位）',
            controller: _passwordController,
            keyboardType: TextInputType.visiblePassword,
            obscureText: _obscurePassword,
            onChanged: (_) => setState(() {}),
            suffix: GestureDetector(
              onTap: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Icon(
                  _obscurePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: const Color(0xFFB3A3AB),
                ),
              ),
            ),
          ),
        // 输入框右下方：忘记密码（仅密码登录）+「密码登录 / 验证码登录」文字入口
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (!isCode) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openForgotPassword,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                    child: Text(
                      '忘记密码？',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF8C7F85),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
              ],
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _mode = isCode ? _LoginMode.password : _LoginMode.code;
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    isCode ? '密码登录' : '验证码登录',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      color: brand,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 34),
        _PrimaryButton(
          label: _submitting ? '登录中...' : (isCode ? '验证并登录' : '登 录'),
          // 按钮保持品牌色可点，格式不合法时由提交逻辑 toast 提示，
          // 避免置灰后页面发灰、用户不知道缺什么。
          onPressed: _submitting
              ? null
              : (isCode ? _submitCode : _submitPassword),
        ),
      ],
    );
  }

  // ---------------- 第三方登录 ----------------

  Future<void> _handleWechatLogin() async {
    _ensureAgreed(() async {
      try {
        final platform = WechatBridgePlatform.instance;
        final installed = await platform.isInstalled();
        if (!mounted) return;
        if (!installed) {
          TToast.showText('请先安装微信', context: context);
          return;
        }
        await platform.auth(scope: const [WechatScope.kSNSApiUserInfo]);
      } catch (e) {
        if (mounted) TToast.showText('微信登录异常：$e', context: context);
      }
    });
  }

  Future<void> _handleWechatAuth(String code) async {
    if (!mounted) return;
    setState(() => _submittingSocial = _wechatAsset);
    try {
      final res = await AuthService.instance.loginByWechat(code);
      if (!mounted) return;
      if (res.isSuccess) {
        await AuthService.instance.applyWechatLogin(LoginResult.ok(
          accessToken: res.accessToken!,
          refreshToken: res.refreshToken!,
          expiresIn: res.expiresIn ?? 1800,
          userInfo: res.userInfo,
        ));
        unregisterWechatCallback();
        return;
      }
      if (res.needsBind && res.cacheKey != null) {
        final bound = await Navigator.of(context).pushNamed<bool>(
          AppRoutes.bindMobile,
          arguments: res.cacheKey,
        );
        if (mounted && bound == true) unregisterWechatCallback();
        return;
      }
      TToast.showText(
          res.message.isEmpty ? '微信登录失败' : res.message,
          context: context);
    } finally {
      if (mounted) setState(() => _submittingSocial = null);
    }
  }

  Future<void> _handleAppleLogin() async {
    _ensureAgreed(() async {
      if (!mounted) return;
      setState(() => _submittingSocial = _appleAsset);
      try {
        final credential = await SignInWithApple.getAppleIDCredential(
          scopes: [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
        );
        final token = credential.identityToken;
        final code = credential.authorizationCode;
        final user = credential.userIdentifier;
        if (token == null ||
            token.isEmpty ||
            user == null ||
            user.isEmpty) {
          TToast.showText('苹果授权信息不完整，请重试', context: context);
          return;
        }
        final res = await AuthService.instance.loginByApple(
          identityToken: token,
          authorizationCode: code,
          userIdentifier: user,
          email: credential.email,
          givenName: credential.givenName,
          familyName: credential.familyName,
        );
        if (!mounted) return;
        if (res.isSuccess) {
          await AuthService.instance.applyWechatLogin(LoginResult.ok(
            accessToken: res.accessToken!,
            refreshToken: res.refreshToken!,
            expiresIn: res.expiresIn ?? 1800,
            userInfo: res.userInfo,
          ));
          return;
        }
        if (res.needsBind && res.cacheKey != null) {
          // 苹果账号未绑定手机号：走与微信一致的绑定手机号流程。
          await Navigator.of(context).pushNamed<bool>(
            AppRoutes.bindMobile,
            arguments: res.cacheKey,
          );
          return;
        }
        TToast.showText(res.message, context: context);
      } catch (e) {
        if (mounted) TToast.showText('苹果登录异常：$e', context: context);
      } finally {
        if (mounted) setState(() => _submittingSocial = null);
      }
    });
  }

  Widget _buildSocialLogins(TThemeData token) {
    final brand = token.brandColor;
    final items = <({String asset, String label, VoidCallback onTap})>[];

    // 仅在检测到设备支持时显示一键登录入口（点它重新拉起 SDK 全屏授权页）
    if (_oneClickSupported) {
      items.add((
        asset: _oneClickAsset,
        label: '一键登录',
        onTap: _launchAliAuth,
      ));
    }

    items.add((
      asset: _wechatAsset,
      label: '微信登录',
      onTap: _handleWechatLogin,
    ));

    if (!kIsWeb && Platform.isIOS) {
      items.add((
        asset: _appleAsset,
        label: '苹果登录',
        onTap: _handleAppleLogin,
      ));
    }

    const itemWidth = 68.0;
    const spacing = 20.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final item in items)
          Builder(builder: (context) {
            final busy = _submittingSocial == item.asset;
            return SizedBox(
              width: itemWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _submittingSocial != null ? null : item.onTap,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Image.asset(
                          item.asset,
                          width: 44,
                          height: 44,
                          opacity: AlwaysStoppedAnimation(busy ? 0.35 : 1.0),
                        ),
                        if (busy)
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: brand,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF8C7F85),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ].expand((widget) => [widget, const SizedBox(width: spacing)]).toList()
        ..removeLast(),
    );
  }

  // ---------------- 协议 ----------------

  // 只保留应用自己的两份协议。
  // 运营商的「中国移动认证服务条款」由阿里云授权页（一键登录）在 SDK 内页自行展示，
  // 验证码登录/密码登录这些自绘页面不需要（也不该）出现。
  static const List<({String name, String? url})> _agreementLinks = [
    (name: '《用户协议》', url: ApiConfig.userAgreementUrl),
    (name: '《隐私政策》', url: ApiConfig.privacyUrl),
  ];

  final List<TapGestureRecognizer> _recognizers = [];

  TapGestureRecognizer _linkRecognizer(String name, String? url) {
    final recognizer = TapGestureRecognizer()
      ..onTap = () {
        if (url != null) {
          _openUrl(url);
        } else {
          TToast.showText('查看「$name」（占位）', context: context);
        }
      };
    _recognizers.add(recognizer);
    return recognizer;
  }

  /// 用户协议 / 隐私政策 / 公司信息走应用内页面，其余链接仍交给系统浏览器。
  Future<void> _openUrl(String url) async {
    if (!mounted) return;
    try {
      await openInAppLink(context, url);
    } catch (e) {
      if (!mounted) return;
      TToast.showText('无法打开链接', context: context);
    }
  }

  void _showProtocolDialog({VoidCallback? onAgree}) {
    final brand = context.tTheme.brandColor;
    TDialog.show<void>(
      context,
      dialog: TDialog(
        content: RichText(
          textAlign: TextAlign.left,
          text: TextSpan(
            style: const TextStyle(
                fontSize: 14, color: Colors.black87, height: 1.5),
            children: [
              const TextSpan(text: '为了更好地保障您的合法权益，请你阅读'),
              TextSpan(
                text: '《隐私政策》',
                style: TextStyle(color: brand),
                recognizer: TapGestureRecognizer()
                  ..onTap = () => _openUrl(ApiConfig.privacyUrl),
              ),
              const TextSpan(text: '、'),
              TextSpan(
                text: '《用户协议》',
                style: TextStyle(color: brand),
                recognizer: TapGestureRecognizer()
                  ..onTap = () => _openUrl(ApiConfig.userAgreementUrl),
              ),
              const TextSpan(text: '，点击同意后将继续登录'),
            ],
          ),
        ),
        actions: [
          const TDialogAction(child: Text('不同意')),
          TDialogAction(
            child: const Text('同意并继续'),
            role: TDialogActionRole.primary,
            onPressed: () {
              setState(() => _agreed = true);
              onAgree?.call();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAgreement(TThemeData token) {
    final brand = token.brandColor;
    final linkStyle = TextStyle(
      color: brand,
      fontWeight: FontWeight.w500,
    );

    // 整行水平居中（内容短时居中显示，换行时仍占满宽度）；
    // 垂直方向用 center 让勾选框与文字块中线对齐，不再靠 margin 硬顶。
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          key: const ValueKey('agreement-checkbox'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _agreed = !_agreed),
          child: SizedBox(
            width: 24,
            height: 24,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: _agreed ? brand : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _agreed ? brand : const Color(0xFFC4B3BB),
                    width: 1.4,
                  ),
                ),
                child: _agreed
                    ? const Icon(Icons.check, size: 11, color: Colors.white)
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                color: const Color(0xFF8C7F85),
                fontSize: token.fontBodySmall?.size ?? 12,
                height: 1.5,
              ),
              children: [
                const TextSpan(text: '我已阅读并同意'),
                for (final link in _agreementLinks)
                  TextSpan(
                    text: link.name,
                    style: linkStyle,
                    recognizer: _linkRecognizer(link.name, link.url),
                  ),
                // 这一层是验证码登录页（一键登录由 SDK 全屏授权页覆盖），
                // 文案只到协议为止，不再补「并使用本机号码登录」。
                const TextSpan(text: '。'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------- 通用小组件 ----------------

/// 登录方式：手机号 + 验证码 / 手机号 + 密码。
enum _LoginMode { code, password }

/// 品牌色主按钮（胶囊形）。
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final token = context.tTheme;
    final disabled = onPressed == null;
    return GestureDetector(
      onTap: onPressed,
      child: Opacity(
        opacity: disabled ? 0.6 : 1,
        child: Container(
          height: 52,
          width: double.infinity,
          decoration: BoxDecoration(
            // 禁用时用灰色，置灰效果更直观。
            color: disabled ? const Color(0xFFC9BCC2) : token.brandColor,
            borderRadius: BorderRadius.circular(26),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// 白色胶囊输入框，支持前缀/后缀。
class _PillTextField extends StatelessWidget {
  const _PillTextField({
    required this.hint,
    required this.controller,
    required this.keyboardType,
    required this.onChanged,
    this.maxLength,
    this.obscureText = false,
    this.prefix,
    this.suffix,
  });

  final String hint;
  final TextEditingController controller;
  final TextInputType keyboardType;
  final ValueChanged<String> onChanged;
  final int? maxLength;
  final bool obscureText;
  final Widget? prefix;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final token = context.tTheme;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F3F4),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          ?prefix,
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              maxLength: maxLength,
              obscureText: obscureText,
              onChanged: onChanged,
              style: TextStyle(
                color: const Color(0xFF4A3F44),
                fontSize: token.fontBodyLarge?.size ?? 16,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                counterText: '',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: hint,
                hintStyle: const TextStyle(
                  color: Color(0xFFC0AEB7),
                  fontSize: 15,
                ),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }
}

/// 登录页背景动画：半透明柔光圆斑 + 淡色小爪印缓慢上浮、轻微摆动，
/// 在循环首尾淡入淡出；颜色取自项目品牌色（交替混入暖金色），
/// 绘制在内容层之下，不拦截点击。
class _LoginBackgroundPainter extends CustomPainter {
  _LoginBackgroundPainter({required this.color, required this.animation})
      : super(repaint: animation);

  final Color color;
  final Animation<double> animation;

  /// 柔光圆斑：(横向比例, 半径, 速度, 相位, 透明度, 是否暖金)
  static const List<
      ({
        double x,
        double r,
        double speed,
        double phase,
        double alpha,
        bool warm,
      })> _bubbles = [
    (x: 0.08, r: 84, speed: 0.50, phase: 0.00, alpha: 0.20, warm: false),
    (x: 0.90, r: 64, speed: 0.42, phase: 0.35, alpha: 0.18, warm: true),
    (x: 0.70, r: 30, speed: 0.78, phase: 0.15, alpha: 0.22, warm: false),
    (x: 0.22, r: 42, speed: 0.62, phase: 0.60, alpha: 0.16, warm: true),
    (x: 0.94, r: 46, speed: 0.48, phase: 0.82, alpha: 0.18, warm: false),
    (x: 0.06, r: 26, speed: 0.70, phase: 0.25, alpha: 0.16, warm: true),
  ];

  /// 漂浮小爪印：(横向比例, 尺寸, 速度, 相位, 透明度, 旋转角度, 是否暖金)
  static const List<
      ({
        double x,
        double s,
        double speed,
        double phase,
        double alpha,
        double rot,
        bool warm,
      })> _paws = [
    (x: 0.16, s: 18, speed: 0.36, phase: 0.10, alpha: 0.14, rot: -0.35, warm: false),
    (x: 0.86, s: 15, speed: 0.30, phase: 0.45, alpha: 0.13, rot: 0.40, warm: true),
    (x: 0.72, s: 22, speed: 0.28, phase: 0.72, alpha: 0.11, rot: -0.20, warm: false),
    (x: 0.32, s: 13, speed: 0.40, phase: 0.88, alpha: 0.14, rot: 0.28, warm: true),
    (x: 0.56, s: 16, speed: 0.33, phase: 0.20, alpha: 0.10, rot: 0.15, warm: false),
  ];

  static const Color _warm = Color(0xFFFFC96F);

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;

    // 柔光圆斑
    for (var i = 0; i < _bubbles.length; i++) {
      final b = _bubbles[i];
      final progress = (t * b.speed + b.phase) % 1.0;
      final cy = size.height * (1.18 - 1.36 * progress);
      final sway = math.sin((t * 2 + b.phase) * math.pi * 2 + i) * 16;
      final cx = size.width * b.x + sway;
      final fade = _edgeFade(progress);
      final base = b.warm ? Color.lerp(color, _warm, 0.55)! : color;
      final paint = Paint()
        ..color = base.withValues(alpha: b.alpha * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
      canvas.drawCircle(Offset(cx, cy), b.r, paint);
    }

    // 淡色小爪印
    for (var i = 0; i < _paws.length; i++) {
      final p = _paws[i];
      final progress = (t * p.speed + p.phase) % 1.0;
      final cy = size.height * (1.12 - 1.24 * progress);
      final sway = math.sin((t * 2 + p.phase) * math.pi * 2 + i * 1.7) * 22;
      final cx = size.width * p.x + sway;
      final fade = _edgeFade(progress);
      final base = p.warm ? Color.lerp(color, _warm, 0.5)! : color;
      final wobble =
          math.sin((t * 3 + p.phase) * math.pi * 2 + i) * 0.12;
      _drawPaw(
        canvas,
        Offset(cx, cy),
        p.s,
        base.withValues(alpha: p.alpha * fade),
        p.rot + wobble,
      );
    }
  }

  /// 循环首尾 12% 行程内淡入淡出。
  double _edgeFade(double progress) {
    if (progress < 0.12) return progress / 0.12;
    if (progress > 0.88) return (1 - progress) / 0.12;
    return 1.0;
  }

  /// 画一枚简单爪印：1 个椭圆掌垫 + 4 个圆形脚趾。
  void _drawPaw(
    Canvas canvas,
    Offset center,
    double s,
    Color c,
    double rotation,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);
    final paint = Paint()..color = c;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, s * 0.32),
        width: s * 0.95,
        height: s * 0.78,
      ),
      paint,
    );
    const toeOffsets = [
      Offset(-0.52, -0.02),
      Offset(-0.18, -0.40),
      Offset(0.18, -0.40),
      Offset(0.52, -0.02),
    ];
    for (final t in toeOffsets) {
      canvas.drawCircle(Offset(t.dx * s, t.dy * s), s * 0.19, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LoginBackgroundPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
