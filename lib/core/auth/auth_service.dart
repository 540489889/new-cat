import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/api_config.dart';

/// 安全将 dynamic 转换为 int（处理 API 返回 String 类型数字的情况）
int? _toInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// 安全比较后端返回的 code 字段是否为 200（兼容 String/num 类型）
bool _isSuccess(dynamic code) {
  if (code is int) return code == 200;
  if (code is String) return code == '200';
  if (code is double) return code == 200.0;
  return false;
}

/// 通用请求结果
class AuthResult {
  final bool isSuccess;
  final String message;
  AuthResult._(this.isSuccess, this.message);
  factory AuthResult.ok(String message) => AuthResult._(true, message);
  factory AuthResult.fail(String message) => AuthResult._(false, message);
}

/// 登录结果
class LoginResult {
  final bool isSuccess;
  final String message;
  final String? accessToken;
  final String? refreshToken;
  final int? expiresIn;
  final Map<String, dynamic>? userInfo;

  LoginResult._({
    required this.isSuccess,
    required this.message,
    this.accessToken,
    this.refreshToken,
    this.expiresIn,
    this.userInfo,
  });

  factory LoginResult.ok({
    required String accessToken,
    required String refreshToken,
    int expiresIn = 1800,
    Map<String, dynamic>? userInfo,
  }) =>
      LoginResult._(
        isSuccess: true,
        message: '登录成功',
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn,
        userInfo: userInfo,
      );

  factory LoginResult.fail(String message) =>
      LoginResult._(isSuccess: false, message: message);
}

/// 登录态与登录接口。
///
/// - 验证码登录、发送短信对接后端 /auth/app/login/**；
/// - 一键登录（本机号码）当前无运营商 SDK，沿用 mock，接入 AliAuth 后替换；
/// - 登录态通过 ChangeNotifier 暴露给 [AuthGate]，并持久化到本地。
class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const String _tokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';

  /// 本地会话标记：一键登录 mock（无运营商 SDK、拿不到服务端令牌）用它保存
  /// 「已登录」状态，使冷启动能恢复，避免每次打开都要重新登录。
  /// 接入真实一键登录后，改回由 access_token 判定即可。
  static const String _sessionKey = 'local_logged_in';

  /// 用户信息缓存（对齐参考项目 f-cat 的 `login_user` key）：
  /// JSON 字符串，内容为登录/会员信息接口返回的 memberInfo。
  static const String _userInfoKey = 'login_user';

  /// 保存用户信息到本地（登录成功、会员信息接口返回时调用）。
  static Future<void> saveUserInfo(Map<String, dynamic> info) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userInfoKey, jsonEncode(info));
    } catch (_) {
      // 插件不可用时忽略
    }
  }

  /// 读取本地缓存的用户信息；无缓存返回 null。
  static Future<Map<String, dynamic>?> getUserInfo() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_userInfoKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> get _jsonHeaders =>
      {'Content-Type': 'application/json; charset=utf-8'};

  bool _loggedIn = false;

  /// 是否已登录。
  bool get loggedIn => _loggedIn;

  /// 单例恢复 Future：保证 main 与 AuthGate 可重复安全等待同一次恢复。
  static Future<bool>? _restoreFuture;

  /// 应用启动时恢复本地登录态，返回是否处于登录态。
  ///
  /// 参考 f-cat 的 `checkLoginStatus()`：恢复必须可 await，且完成后要
  /// `notifyListeners()` 通知 AuthGate 重建，否则首帧渲染登录页后永不刷新。
  static Future<bool> restore() {
    final running = _restoreFuture;
    if (running != null) return running;
    final future = _doRestore();
    _restoreFuture = future;
    return future;
  }

  static Future<bool> _doRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenKey);
      final hasLocalSession = prefs.getBool(_sessionKey) ?? false;
      // 有真实凭据或本地演示会话即恢复登录态；过期由 ApiClient 在请求前
      // 主动续期处理，不在启动阶段做网络刷新，避免冷启动因网络抖动被误判掉线。
      instance._loggedIn =
          (token != null && token.isNotEmpty) || hasLocalSession;
    } catch (_) {
      // 插件不可用（如测试环境）时保持未登录
      instance._loggedIn = false;
    }
    instance.notifyListeners();
    return instance._loggedIn;
  }

  /// 读取本地存储的 Access Token（供 ApiClient 自动附带）。
  static Future<String?> getAccessToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_tokenKey);
    } catch (_) {
      return null;
    }
  }

  /// 读取本地存储的 Refresh Token。
  static Future<String?> getRefreshToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_refreshTokenKey);
    } catch (_) {
      return null;
    }
  }

  /// 读取本地 Access Token 过期时间戳（毫秒），未存储返回 null。
  static Future<int?> getAccessTokenExpiresAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('${_tokenKey}_expires_at');
    } catch (_) {
      return null;
    }
  }

  /// Access Token 是否临近过期（剩余不足 60 秒）。
  ///
  /// 用于**主动续期**：在令牌彻底失效前提前刷新，减少「过期请求 → 401 →
  /// 刷新 → 重试」的一次往返。刷新凭证是 Refresh Token（对齐参考项目），
  /// 因此不受当前 Access Token 是否已过期影响。
  ///
  /// 本地无过期信息时返回 false（与 f-cat 的 `_ensureValidToken` 一致）：
  /// 这常见于一键登录 mock 会话，此时没有令牌可刷新，若返回 true 会让
  /// 每个请求都白跑一次必定失败的刷新，反而拖慢并污染日志。
  static Future<bool> isAccessTokenNearExpiry({
    Duration threshold = const Duration(seconds: 60),
  }) async {
    final exp = await getAccessTokenExpiresAt();
    if (exp == null) return false;
    final remaining = exp - DateTime.now().millisecondsSinceEpoch;
    return remaining <= threshold.inMilliseconds;
  }

  /// 持久化 Token（供 ApiClient 401 刷新后回写）。
  static Future<void> saveToken({
    required String accessToken,
    required String refreshToken,
    int expiresIn = 1800,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, accessToken);
      await prefs.setString(_refreshTokenKey, refreshToken);
      await prefs.setInt(
        '${_tokenKey}_expires_at',
        DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
      );
    } catch (_) {
      // 插件不可用时忽略
    }
  }

  /// 刷新 Access Token。
  ///
  /// 以参考项目 f-cat 为准：后端 /auth/app/token/refresh 的 Authorization 头
  /// 携带 **Refresh Token**（`Bearer $refreshToken`），且不带请求体。
  /// 这样刷新不依赖 Access Token 是否仍有效，Access Token 过期后也能续期。
  static Future<LoginResult> refreshToken(String? refreshToken) async {
    if (refreshToken == null || refreshToken.isEmpty) {
      debugPrint('[AuthService] refreshToken 跳过：Refresh Token 为空');
      return LoginResult.fail('Refresh Token 为空');
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/token/refresh');
    // 脱敏打印 refresh token，确认凭证已发出又不泄露完整令牌
    final mask = refreshToken.length > 8
        ? '${refreshToken.substring(0, 4)}…${refreshToken.substring(refreshToken.length - 4)}'
        : '***';
    debugPrint(
      '[AuthService] refreshToken 请求 url=$uri Authorization=Bearer $mask',
    );
    http.Response? response;
    try {
      response = await http
          .post(
            uri,
            headers: {'Authorization': 'Bearer $refreshToken'},
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      // 参考项目以 code==200 判定成功；保留 success==true 兼容不同响应包装。
      final successOk = response.statusCode == 200 &&
          (_isSuccess(body['code']) || body['success'] == true);
      if (successOk) {
        // 新令牌可能在 data 里（常规包装），也可能直接在响应顶层
        final dynamic payload = body['data'] ?? body;
        final tokenMap = payload is Map<String, dynamic>
            ? payload
            : const <String, dynamic>{};
        final at =
            (tokenMap['access_token'] ?? tokenMap['accessToken']) as String? ?? '';
        // 关键修复：本后端刷新接口只返回新的 access_token、不返回 refresh_token。
        // 若此处用空串覆盖，首次刷新成功后本地 refresh token 即被清空，
        // 下一次刷新（如切换宠物再次触发）会因 refresh token 为空而失败并被踢登录。
        // 故响应未返回有效 refresh_token 时，保留本地原有的 refresh token。
        final rawRt = tokenMap['refresh_token'] ?? tokenMap['refreshToken'];
        final rt =
            (rawRt is String && rawRt.isNotEmpty) ? rawRt : refreshToken;
        if (at.isNotEmpty) {
          final expiresIn =
              _toInt(tokenMap['expires_in'] ?? tokenMap['expiresIn']) ?? 1800;
          debugPrint(
            '[AuthService] refreshToken 成功 status=${response.statusCode} '
            'at.len=${at.length} rt.len=${rt.length} expiresIn=$expiresIn',
          );
          return LoginResult.ok(
            accessToken: at,
            refreshToken: rt,
            expiresIn: expiresIn,
          );
        }
        // data/顶层都没有 access_token：视为刷新失败，打印诊断
        debugPrint(
          '[AuthService] refreshToken 字段缺失 url=$uri status=${response.statusCode} '
          'body=${response.body}',
        );
      }
      debugPrint(
        '[AuthService] refreshToken 失败 url=$uri status=${response.statusCode} '
        'body=${response.body}',
      );
      return LoginResult.fail(body['msg']?.toString() ?? '刷新失败');
    } catch (e) {
      // 非 JSON 返回（如 404 HTML、代理错误）会在这里被 jsonDecode 抛异常，
      // 必须把状态码与原始 body 打出来，否则无法判断路径/服务是否正常
      debugPrint(
        '[AuthService] refreshToken 异常 url=$uri '
        'status=${response?.statusCode} body=${response?.body} error=$e',
      );
      return LoginResult.fail('网络异常：$e');
    }
  }

  /// 发送短信验证码。
  /// [flag] 用于区分业务场景，忘记密码传 `forget`（登录注册不传）。
  static Future<AuthResult> sendSmsCode(String mobile, {String? flag}) async {
    try {
      final base = Uri.parse(ApiConfig.baseUrl);
      final uri = base.replace(
        path: '/auth/app/login/smscode',
        queryParameters: {'mobile': mobile, 'flag': ?flag},
      );
      final response = await http
          .post(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        return AuthResult.ok(body['msg'] ?? '验证码已发送');
      }
      return AuthResult.fail(body['msg'] ?? '发送验证码失败');
    } catch (e) {
      return AuthResult.fail('网络异常：$e');
    }
  }

  /// 手机验证码登录。
  Future<LoginResult> loginByMobileCode(String mobile, String code) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/mobileCode');
      final response = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({'mobile': mobile, 'code': code}),
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          final result = LoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
          await _persistToken(
            result.accessToken!,
            result.refreshToken!,
            expiresIn: result.expiresIn ?? 1800,
          );
          // 登录响应里的 memberInfo 即用户信息，落本地缓存供个人中心展示
          final info = result.userInfo;
          if (info != null && info.isNotEmpty) {
            await saveUserInfo(info);
          }
          _loggedIn = true;
          notifyListeners();
          return result;
        }
      }
      return LoginResult.fail(body['msg'] ?? '登录失败');
    } catch (e) {
      return LoginResult.fail('网络异常：$e');
    }
  }

  /// 手机号 + 密码登录。
  /// 与 [loginByMobileCode] 共用同一套响应结构与登记录入逻辑，只是凭据不同。
  Future<LoginResult> loginByPassword(String mobile, String password) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/password');
      final response = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({'mobile': mobile, 'password': password}),
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          final result = LoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
          await _persistToken(
            result.accessToken!,
            result.refreshToken!,
            expiresIn: result.expiresIn ?? 1800,
          );
          final info = result.userInfo;
          if (info != null && info.isNotEmpty) {
            await saveUserInfo(info);
          }
          _loggedIn = true;
          notifyListeners();
          return result;
        }
      }
      return LoginResult.fail(body['msg'] ?? '手机号或密码错误');
    } catch (e) {
      return LoginResult.fail('网络异常：$e');
    }
  }

  /// 忘记密码：短信验证码校验通过后重置新密码。
  /// 接口：POST /auth/app/login/forgetPassword，body {mobile, code, pwd}
  /// 验证码需用 sendSmsCode(mobile, flag: 'forget') 获取。
  Future<AuthResult> forgetPassword({
    required String mobile,
    required String code,
    required String pwd,
  }) async {
    try {
      final uri =
          Uri.parse('${ApiConfig.baseUrl}/auth/app/login/forgetPassword');
      final response = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({'mobile': mobile, 'code': code, 'pwd': pwd}),
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        return AuthResult.ok(body['msg']?.toString() ?? '密码重置成功');
      }
      return AuthResult.fail(body['msg']?.toString() ?? '密码重置失败');
    } catch (e) {
      return AuthResult.fail('网络异常：$e');
    }
  }

  /// 本机号码一键登录：拿运营商标识 token 请求后端换取登录态。
  /// 对齐 f-cat 的 /auth/app/login/mobileAuth?accessToken=...
  Future<LoginResult> loginByMobileAuth(String token) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/mobileAuth')
          .replace(queryParameters: {'accessToken': token});
      final response = await http
          .post(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          return LoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
        }
      }
      return LoginResult.fail(body['msg'] ?? '一键登录失败');
    } catch (e) {
      return LoginResult.fail('网络异常：$e');
    }
  }

  /// 一键登录成功后落地登录态（持久化 token + 用户信息 + 通知刷新）。
  /// 登录页通过 [loginByMobileAuth] 拿到 [LoginResult] 后调用本方法。
  Future<void> applyMobileAuthLogin(LoginResult result) async {
    await _persistToken(
      result.accessToken!,
      result.refreshToken!,
      expiresIn: result.expiresIn ?? 1800,
    );
    final info = result.userInfo;
    if (info != null && info.isNotEmpty) {
      await saveUserInfo(info);
    }
    _loggedIn = true;
    notifyListeners();
  }

  // ==================== 微信登录 ====================

  /// 微信授权登录：拿微信返回的 code 请求后端换取登录态。
  /// 后端可能返回「需绑定手机号」（message == 'bindMobile'），
  /// 此时由调用方跳绑定手机号页并携带 cacheKey。
  /// 对齐参考项目 f-cat 的 AuthService.loginByWechat。
  Future<WechatLoginResult> loginByWechat(String code) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/weixin')
          .replace(queryParameters: {'code': code});
      final response = await http
          .post(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          if (data['message'] == 'bindMobile') {
            return WechatLoginResult.needsBind(
                cacheKey: data['cacheKey'] as String? ?? '');
          }
          return WechatLoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
        }
      }
      return WechatLoginResult.fail(body['msg'] ?? '微信登录失败');
    } catch (e) {
      return WechatLoginResult.fail('网络异常：$e');
    }
  }

  /// 微信登录后绑定手机号：cacheKey 来自 [loginByWechat] 的 needsBind 结果。
  Future<LoginResult> bindMobile({
    required String cacheKey,
    required String mobile,
    required String code,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/bindMobile');
      final response = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'cacheKey': cacheKey,
              'mobile': mobile,
              'code': code,
            }),
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          return LoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
        }
      }
      return LoginResult.fail(body['msg'] ?? '绑定手机号失败');
    } catch (e) {
      return LoginResult.fail('网络异常：$e');
    }
  }

  // ==================== 苹果登录 ====================

  /// 苹果授权登录：把 Apple 返回的凭证交给后端校验并换取登录态。
  /// 接口：POST /auth/app/login/apple
  /// 仅在 iOS 且系统 >= 13 时可调用（Android 无 Sign in with Apple 原生弹窗）。
  /// 后端可能返回「需绑定手机号」（data.message == 'bindMobile'，携带 cacheKey），
  /// 与微信登录一致，由调用方跳绑定手机号页。
  Future<WechatLoginResult> loginByApple({
    required String identityToken,
    required String authorizationCode,
    required String userIdentifier,
    String? email,
    String? givenName,
    String? familyName,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/auth/app/login/apple');
      // 后端以 @RequestParam 接收（报错 Required request parameter
      // 'identityToken'），故用 form-urlencoded 提交，不能放 JSON body。
      // http 包传 Map 会自动加 application/x-www-form-urlencoded 头；
      // 这样 identityToken 也不会出现在 URL 日志里。
      final response = await http
          .post(
            uri,
            body: {
              'identityToken': identityToken,
              'authorizationCode': authorizationCode,
              'userIdentifier': userIdentifier,
              if (email != null && email.isNotEmpty) 'email': email,
              if (givenName != null && givenName.isNotEmpty)
                'givenName': givenName,
              if (familyName != null && familyName.isNotEmpty)
                'familyName': familyName,
            },
          )
          .timeout(const Duration(seconds: ApiConfig.connectTimeout));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && _isSuccess(body['code'])) {
        final data = body['data'] as Map<String, dynamic>?;
        if (data != null) {
          // 苹果账号未绑定手机号：后端返回 message=bindMobile + cacheKey，走绑定流程。
          if (data['message'] == 'bindMobile') {
            return WechatLoginResult.needsBind(
                cacheKey: data['cacheKey'] as String? ?? '');
          }
          return WechatLoginResult.ok(
            accessToken: data['access_token'] as String? ?? '',
            refreshToken: data['refresh_token'] as String? ?? '',
            expiresIn: _toInt(data['expires_in']) ?? 1800,
            userInfo: data['memberInfo'] as Map<String, dynamic>?,
          );
        }
      }
      return WechatLoginResult.fail(body['msg'] ?? '苹果登录失败');
    } catch (e) {
      return WechatLoginResult.fail('网络异常：$e');
    }
  }

  /// 微信登录成功后落地登录态（令牌 + 本地用户信息 + 通知监听者）。
  Future<void> applyWechatLogin(LoginResult result) async {
    await _persistToken(
      result.accessToken!,
      result.refreshToken!,
      expiresIn: result.expiresIn ?? 1800,
    );
    final info = result.userInfo;
    if (info != null && info.isNotEmpty) {
      await saveUserInfo(info);
    }
    _loggedIn = true;
    notifyListeners();
  }

  /// 退出登录（清除本地登录态）。
  Future<void> logout() async {
    // 先同步置为未登录并通知：让 AuthGate 立即跳转登录页、
    // 并让进行中的请求（及 PetState 等轮询）立刻短路，避免对已失效会话反复打网络。
    _loggedIn = false;
    // 清掉恢复缓存：否则下次 restore() 会直接复用登出前的 true，
    // 导致登出后重建 AuthGate 又显示为已登录（测试用例间也会互相污染）。
    _restoreFuture = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenKey);
      await prefs.remove(_refreshTokenKey);
      await prefs.remove('${_tokenKey}_expires_at');
      await prefs.remove(_sessionKey);
      await prefs.remove(_userInfoKey);
    } catch (_) {
      // 插件不可用（如测试环境）时忽略本地清理
    }
  }

  static Future<void> _persistToken(
    String accessToken,
    String refreshToken, {
    int expiresIn = 1800,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, accessToken);
      await prefs.setString(_refreshTokenKey, refreshToken);
      await prefs.setInt(
        '${_tokenKey}_expires_at',
        DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
      );
    } catch (_) {
      // 插件不可用时忽略本地持久化
    }
  }
}

/// 微信授权登录结果（对齐 f-cat）：
/// 成功拿到令牌 / 需要绑定手机号 / 失败。
class WechatLoginResult {
  final bool isSuccess;
  final bool needsBind;
  final String message;
  final String? cacheKey;
  final String? accessToken;
  final String? refreshToken;
  final int? expiresIn;
  final Map<String, dynamic>? userInfo;

  WechatLoginResult._({
    required this.isSuccess,
    required this.needsBind,
    required this.message,
    this.cacheKey,
    this.accessToken,
    this.refreshToken,
    this.expiresIn,
    this.userInfo,
  });

  factory WechatLoginResult.ok({
    required String accessToken,
    required String refreshToken,
    int expiresIn = 1800,
    Map<String, dynamic>? userInfo,
  }) =>
      WechatLoginResult._(
        isSuccess: true,
        needsBind: false,
        message: '登录成功',
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn,
        userInfo: userInfo,
      );

  factory WechatLoginResult.needsBind({required String cacheKey}) =>
      WechatLoginResult._(
        isSuccess: false,
        needsBind: true,
        message: 'bindMobile',
        cacheKey: cacheKey,
      );

  factory WechatLoginResult.fail(String message) => WechatLoginResult._(
        isSuccess: false,
        needsBind: false,
        message: message,
      );
}
