import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../auth/auth_service.dart';

/// 统一 API 请求客户端（带 Token 自动附加与 401 自动刷新）。
///
/// 用法：
/// ```dart
/// final res = await ApiClient.instance.get('/app/pet/list');
/// if (res.isSuccess) {
///   final list = res.asList;
/// }
/// ```
class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  final http.Client _client = http.Client();

  Map<String, String> get _jsonHeaders =>
      {'Content-Type': 'application/json; charset=utf-8'};

  Uri _buildUri(String path, [Map<String, dynamic>? queryParams]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    if (queryParams != null && queryParams.isNotEmpty) {
      return uri.replace(
        queryParameters:
            queryParams.map((k, v) => MapEntry(k, v.toString())),
      );
    }
    return uri;
  }

  Future<ApiResponse> get(String path,
      {Map<String, dynamic>? queryParams}) async {
    return _request('GET', _buildUri(path, queryParams), null);
  }

  Future<ApiResponse> post(String path, {Map<String, dynamic>? body}) async {
    return _request('POST', _buildUri(path), body);
  }

  Future<ApiResponse> put(String path, {Map<String, dynamic>? body}) async {
    return _request('PUT', _buildUri(path), body);
  }

  Future<ApiResponse> patch(String path, {Map<String, dynamic>? body}) async {
    return _request('PATCH', _buildUri(path), body);
  }

  Future<ApiResponse> delete(String path,
      {Map<String, dynamic>? queryParams}) async {
    return _request('DELETE', _buildUri(path, queryParams), null);
  }

  /// 文件上传（对齐参考项目 f-cat 的 `uploadFile`）。
  ///
  /// 接口：`POST /app/user/file/upload`，multipart 字段名 `file`，
  /// 可通过 [extraFields] 附加表单域（如 `scene=avatar`）。
  /// 用字节流而非 `MultipartFile.fromPath`，避免依赖 dart:io，兼容 Web 端。
  Future<ApiResponse> uploadFile(
    String path, {
    required List<int> bytes,
    required String filename,
    String fileField = 'file',
    Map<String, String>? extraFields,
  }) async {
    if (!AuthService.instance.loggedIn) {
      return ApiResponse.unauthorized('登录已过期，请重新登录');
    }
    try {
      Future<http.Response> send() async {
        final req = http.MultipartRequest('POST', _buildUri(path));
        final token = await AuthService.getAccessToken();
        if (token != null && token.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer $token';
        }
        req.files.add(
          http.MultipartFile.fromBytes(fileField, bytes, filename: filename),
        );
        if (extraFields != null && extraFields.isNotEmpty) {
          req.fields.addAll(extraFields);
        }
        final streamed = await _client
            .send(req)
            .timeout(const Duration(seconds: ApiConfig.receiveTimeout));
        return http.Response.fromStream(streamed);
      }

      var response = await send();
      // 令牌失效：刷新后重试一次（与普通请求一致）
      if (response.statusCode == 401) {
        final refreshed = await _tryRefresh();
        if (refreshed) {
          response = await send();
        } else {
          _onSessionExpired();
        }
      }
      return _parseResponse(response);
    } catch (e) {
      return ApiResponse.fail('上传失败：$e');
    }
  }

  Future<ApiResponse> _request(
    String method,
    Uri uri,
    Map<String, dynamic>? body,
  ) async {
    // 已登出（令牌已失效并触发 logout）：直接短路，不再对已失效会话反复打网络/刷新，
    // 杜绝「401 → 刷新 → 失败 → 又 401」的无限重试风暴。
    if (!AuthService.instance.loggedIn) {
      return ApiResponse.unauthorized('登录已过期，请重新登录');
    }
    try {
      // 主动续期：Access Token 临近过期时先刷新再发请求，减少 401 往返。
      // 刷新凭证为 Refresh Token（对齐参考项目），不依赖当前 Access Token 有效性。
      final current = await AuthService.getAccessToken();
      if (current != null &&
          current.isNotEmpty &&
          await AuthService.isAccessTokenNearExpiry()) {
        await _tryRefresh();
      }
      final headers = <String, String>{..._jsonHeaders};
      final token = await AuthService.getAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      final bodyStr = body != null ? jsonEncode(body) : null;
      final response = await _send(method, uri, headers, bodyStr);
      final parsed = _parseResponse(response);

      // 令牌失效：HTTP 401，或后端在 200 体内返回业务码 401。
      // 注意：不要涵盖 403 —— 业务上的「无权限/未开通/风控拒绝」也会用 403，
      // 一律当成令牌失效会误触发刷新，刷新失败就把用户踢回登录页（参考 f-cat
      // 只认 HTTP 401，完全没有 403 判断）。
      final isTokenInvalid =
          response.statusCode == 401 || parsed.code == 401;
      if (isTokenInvalid) {
        print(
          '[ApiClient] 检测到令牌失效 status=${response.statusCode} '
          'code=${parsed.code} msg=${parsed.message} → 尝试刷新',
        );
        final refreshed = await _tryRefresh();
        print('[ApiClient] 刷新结果 refreshed=$refreshed');
        if (refreshed) {
          final newToken = await AuthService.getAccessToken();
          if (newToken != null && newToken.isNotEmpty) {
            headers['Authorization'] = 'Bearer $newToken';
          }
          final retry = await _send(method, uri, headers, bodyStr);
          return _parseResponse(retry);
        }
        // 刷新失败：会话已彻底失效，强制回登录页
        _onSessionExpired();
        return ApiResponse.unauthorized(parsed.message);
      }
      return parsed;
    } catch (e) {
      return ApiResponse.fail('网络异常：$e');
    }
  }

  Future<http.Response> _send(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
  ) async {
    final request = http.Request(method, uri)
      ..headers.addAll(headers);
    if (body != null) request.body = body;
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: ApiConfig.receiveTimeout));
    return http.Response.fromStream(streamed);
  }

  /// 并发刷新去重：同一时刻只跑一次刷新，其余 401 复用其结果，
  /// 避免多个请求各自刷新导致 refresh token 被轮换而互相失败、误踢登录。
  Future<bool>? _refreshFuture;

  /// 刷新 Token，成功回写本地；返回是否刷新成功。
  /// 并发的 401 会复用同一次刷新（防止多请求各自刷新轮换 refresh token 而互相失败）。
  Future<bool> _tryRefresh() async {
    _refreshFuture ??= _doRefresh();
    try {
      return await _refreshFuture!;
    } finally {
      _refreshFuture = null;
    }
  }

  Future<bool> _doRefresh() async {
    final refresh = await AuthService.getRefreshToken();
    // 以 Refresh Token 作为刷新凭证（参考项目 f-cat 的契约）；
    // 为空时 refreshToken 内部会直接返回失败，无需在此重复拦截。
    final result = await AuthService.refreshToken(refresh);
    if (result.isSuccess && (result.accessToken?.isNotEmpty ?? false)) {
      // 防御：刷新响应未携带新 refresh_token 时，保留本地原有 refresh token，
      // 切勿用空串覆盖（否则下一次刷新会直接失败并踢登录）。
      await AuthService.saveToken(
        accessToken: result.accessToken!,
        refreshToken: result.refreshToken ?? refresh ?? '',
        expiresIn: result.expiresIn ?? 1800,
      );
      return true;
    }
    return false;
  }

  /// 会话失效（401 且刷新失败）：仅「真实令牌会话」才回登录页。
  ///
  /// 一键登录当前是 mock，本地没有 access/refresh token，请求必然拿不到
  /// Authorization 而返回 401；若此时强制 logout，用户一登录进来就被踢回
  /// 登录页，表现为「老是需要重新登录」。故无本地令牌时只让本次请求失败，
  /// 不做全局登出；真实登录（有令牌）且刷新彻底失败才登出。
  void _onSessionExpired() {
    if (!AuthService.instance.loggedIn) return;
    unawaited(_logoutIfHasToken());
  }

  Future<void> _logoutIfHasToken() async {
    final token = await AuthService.getAccessToken();
    if (token == null || token.isEmpty) return;
    if (AuthService.instance.loggedIn) {
      await AuthService.instance.logout();
    }
  }

  ApiResponse _parseResponse(http.Response response) {
    if (response.statusCode != 200) {
      return ApiResponse.fail('请求失败(${response.statusCode})');
    }
    final bodyStr = response.body;
    if (bodyStr.isEmpty) return ApiResponse.fail('服务器返回空响应');
    try {
      final body = jsonDecode(bodyStr) as Map<String, dynamic>;
      final code = body['code'];
      final msg = body['msg'] as String? ?? '';
      if (code is int && code == 200 || code is String && code == '200') {
        // 后端成功响应常把 msg 返回成 null/空串，直接透传会弹出「空 toast」，
        // 这里统一回落到「成功」，具体业务文案由页面按需覆盖。
        return ApiResponse.ok(body['data'], msg.isEmpty ? null : msg);
      }
      final bizCode = code is int
          ? code
          : (code is String ? int.tryParse(code) : null);
      return ApiResponse.fail(msg, bizCode);
    } on FormatException {
      return ApiResponse.fail('响应格式异常');
    }
  }
}

/// 统一 API 响应。
class ApiResponse {
  final bool isSuccess;
  final String message;
  final dynamic data;

  /// 是否为「登录失效」（401 且刷新失败），用于触发回登录页。
  final bool isUnauthorized;

  /// 后端业务码（如 401/403 表示令牌失效），用于识别令牌过期。
  final int? code;

  ApiResponse._({
    required this.isSuccess,
    required this.message,
    this.data,
    this.isUnauthorized = false,
    this.code,
  });

  factory ApiResponse.ok(dynamic data, [String? msg]) =>
      ApiResponse._(isSuccess: true, message: msg ?? '成功', data: data);

  factory ApiResponse.fail([String? msg, int? code]) =>
      ApiResponse._(isSuccess: false, message: msg ?? '请求失败', code: code);

  factory ApiResponse.unauthorized([String? msg]) => ApiResponse._(
        isSuccess: false,
        message: msg ?? '登录已过期，请重新登录',
        isUnauthorized: true,
      );

  bool get isMap => data is Map<String, dynamic>;

  Map<String, dynamic> get asMap =>
      (data is Map<String, dynamic>) ? data as Map<String, dynamic> : {};

  List<dynamic> get asList =>
      (data is List<dynamic>) ? data as List<dynamic> : [];
}
