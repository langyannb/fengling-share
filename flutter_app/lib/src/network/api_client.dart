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
/// - 401 / “登录已失效” 文案都清本地 token 并抛 [UnauthorizedException]。
class ApiClient {
  ApiClient({
    required String Function() baseUrl,
    required AuthStore store,
    http.Client? client,
    this.connectTimeout = const Duration(seconds: 10),
    this.responseTimeout = const Duration(seconds: 15),
  })  : _baseUrl = baseUrl,
        _store = store,
        _client = client ?? http.Client();

  final String Function() _baseUrl;
  final AuthStore _store;
  final http.Client _client;
  final Duration connectTimeout;
  final Duration responseTimeout;

  /// 返回信封里的 `data`，可能是数组、对象或 null。
  Future<Object?> call(String action, {Map<String, Object?>? params}) async {
    final response = await _send(action, params);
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

  /// `data` 是对象的接口。
  Future<T> object<T>(
    String action,
    T Function(JsonMap json) parse, {
    Map<String, Object?>? params,
  }) async {
    final data = await call(action, params: params);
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

  Future<http.Response> _send(
    String action,
    Map<String, Object?>? params,
  ) async {
    final base = Uri.parse(_baseUrl());
    final uri = base.replace(
      queryParameters: {...base.queryParameters, 'action': action},
    );
    final token = _store.token;
    final body = (params == null || params.isEmpty) ? null : jsonEncode(params);
    final request = http.Request(body == null ? 'GET' : 'POST', uri)
      ..headers['Accept'] = 'application/json';
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = body;
    }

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
