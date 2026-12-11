import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../storage/auth_store.dart';
import 'api_exception.dart';
import 'json_convert.dart';

typedef JsonMap = Map<String, dynamic>;

/// 信封客户端：`{code,msg,data}`，只有 `code == 0` 算成功（CONTRACT-NOTES.md §1）。
///
/// - 有参数 POST JSON，无参数 GET（对齐旧客户端）。
/// - 有 token 就带 `Authorization: Bearer <token>`。
/// - 401 / “登录已失效” 文案都清本地 token、回调 [onUnauthorized]，再抛
///   [UnauthorizedException]，让 UI 统一回登录页。
class ApiClient {
  ApiClient({
    required String Function() baseUrl,
    required AuthStore store,
    http.Client? client,
    this.onUnauthorized,
    this.connectTimeout = const Duration(seconds: 10),
    this.responseTimeout = const Duration(seconds: 15),
  }) : _baseUrl = baseUrl,
       _store = store,
       _client = client ?? http.Client();

  final String Function() _baseUrl;
  final AuthStore _store;
  final http.Client _client;

  /// 401 时通知 UI（清会话、回登录页）；只调用一次，重试交给上层。
  final void Function()? onUnauthorized;
  final Duration connectTimeout;
  final Duration responseTimeout;

  /// 返回信封里的 `data`，可能是数组、对象或 null。
  Future<Object?> call(String action, {Map<String, Object?>? params}) async {
    final response = await _execute(_request(action, params));
    return _decode(response);
  }

  /// multipart 上传（头像）。字段名固定 `file`，见 user_avatar 契约。
  Future<Object?> upload(
    String action, {
    required File file,
    String field = 'file',
  }) async {
    final request = http.MultipartRequest('POST', _uriFor(action))
      ..headers['Accept'] = 'application/json';
    final token = _store.token;
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.files.add(await http.MultipartFile.fromPath(field, file.path));
    final response = await _execute(request);
    return _decode(response);
  }

  /// `data` 是顶层数组的接口（categories/apps/banners/contributors）。
  Future<List<T>> list<T>(
    String action,
    T Function(JsonMap json) parse, {
    Map<String, Object?>? params,
  }) async {
    final data = await call(action, params: params);
    if (data is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '响应 data 不是数组',
      );
    }
    return [
      for (final item in data) parse(JsonConvert.asMap(item) ?? const {}),
    ];
  }

  /// 强制 POST：无参数也要写请求体（如 lottery_draw），交给服务端按写操作处理。
  Future<Object?> post(String action, {Map<String, Object?>? params}) async {
    final response = await _execute(_request(action, params, forcePost: true));
    return _decode(response);
  }

  /// `data` 是对象的接口。
  Future<T> object<T>(
    String action,
    T Function(JsonMap json) parse, {
    Map<String, Object?>? params,
    bool forcePost = false,
  }) async {
    final data = forcePost
        ? await post(action, params: params)
        : await call(action, params: params);
    final map = JsonConvert.asMap(data);
    if (map == null) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '响应 data 不是对象',
      );
    }
    return parse(map);
  }

  /// `data` 为 null 的成功响应（logout/各类 update/delete，契约 §3.3）。
  Future<void> none(String action, {Map<String, Object?>? params}) async {
    await call(action, params: params);
  }

  /// REST 端点（`/api/points`）：从 api_base 根拼接，不走 `?action=`。
  Future<Object?> getPath(String path, {Map<String, Object?>? query}) async {
    final response = await _execute(_pathRequest('GET', path, query: query));
    return _decode(response);
  }

  /// REST 写端点；空 body 也发 `{}`，确保服务端按 POST 处理。
  Future<Object?> postPath(String path, {Map<String, Object?>? body}) async {
    final response = await _execute(_pathRequest('POST', path, body: body));
    return _decode(response);
  }

  Uri _pathUri(String path, Map<String, Object?>? query) {
    final base = Uri.parse(_baseUrl());
    var prefix = base.path;
    const apiPhp = '/api.php';
    if (prefix.endsWith(apiPhp)) {
      prefix = prefix.substring(0, prefix.length - apiPhp.length);
    }
    if (prefix.endsWith('/')) {
      prefix = prefix.substring(0, prefix.length - 1);
    }
    return base.replace(
      path: '$prefix$path',
      queryParameters: query == null
          ? null
          : {for (final entry in query.entries) entry.key: '${entry.value}'},
    );
  }

  http.Request _pathRequest(
    String method,
    String path, {
    Map<String, Object?>? query,
    Map<String, Object?>? body,
  }) {
    final request = http.Request(method, _pathUri(path, query))
      ..headers['Accept'] = 'application/json';
    final token = _store.token;
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (method != 'GET') {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body ?? const <String, Object?>{});
    }
    return request;
  }

  Uri _uriFor(String action) {
    final base = Uri.parse(_baseUrl());
    return base.replace(
      queryParameters: {...base.queryParameters, 'action': action},
    );
  }

  http.Request _request(
    String action,
    Map<String, Object?>? params, {
    bool forcePost = false,
  }) {
    final body = (params == null || params.isEmpty) ? null : jsonEncode(params);
    final payload = body ?? (forcePost ? '{}' : null);
    final request = http.Request(
      payload == null ? 'GET' : 'POST',
      _uriFor(action),
    )..headers['Accept'] = 'application/json';
    final token = _store.token;
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (payload != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = payload;
    }
    return request;
  }

  Future<http.Response> _execute(http.BaseRequest request) async {
    try {
      // http 没有独立的连接超时参数，拆开 send/读 body 分别计时。
      final streamed = await _client.send(request).timeout(connectTimeout);
      return await http.Response.fromStream(streamed).timeout(responseTimeout);
    } on TimeoutException {
      throw const ApiException(
        kind: ApiErrorKind.transport,
        message: '请求超时，请稍后重试',
      );
    } on SocketException {
      throw const ApiException(
        kind: ApiErrorKind.transport,
        message: '网络异常，请稍后重试',
      );
    } on http.ClientException {
      throw const ApiException(
        kind: ApiErrorKind.transport,
        message: '网络异常，请稍后重试',
      );
    }
  }

  Future<Object?> _decode(http.Response response) async {
    final status = response.statusCode;

    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw _malformed('响应不是 JSON', status);
    }
    final map = JsonConvert.asMap(decoded);
    if (map == null) throw _malformed('响应不是 {code,msg,data} 信封', status);

    final code = JsonConvert.asInt(map['code']);
    final msg = JsonConvert.asString(map['msg']);
    if (code == null) throw _malformed('信封缺少 code', status);

    // 成功 msg 是空串，不是 "ok"。
    if (code == 0) return map['data'];

    // 401 有两种文案：未登录 / 登录已失效。状态码和文案都兼容，不能只认一种。
    final signedOut = msg.contains('登录已失效') || msg.contains('未登录');
    if (status == 401 || code == 401 || signedOut) {
      await _store.clear();
      onUnauthorized?.call();
      throw UnauthorizedException(
        message: msg.isEmpty ? '登录已失效' : msg,
        code: code,
        httpStatus: status,
      );
    }

    if (status >= 500 || code == -1) {
      throw ApiException(
        kind: ApiErrorKind.server,
        message: msg.isEmpty ? '服务端异常' : msg,
        code: code,
        httpStatus: status,
      );
    }
    if (status == 400 && code == 1) {
      throw ApiException(
        kind: ApiErrorKind.badRequest,
        message: msg.isEmpty ? '参数错误' : msg,
        code: code,
        httpStatus: status,
      );
    }
    throw ApiException(
      kind: ApiErrorKind.business,
      message: msg.isEmpty ? '请求失败' : msg,
      code: code,
      httpStatus: status,
    );
  }

  ApiException _malformed(String message, int status) => ApiException(
    kind: ApiErrorKind.malformed,
    message: message,
    httpStatus: status,
  );

  void close() => _client.close();
}
