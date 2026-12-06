/// 统一错误分类，规则见 fengling-server/openapi/CONTRACT-NOTES.md §1。
enum ApiErrorKind {
  /// HTTP 400 + code 1：参数/业务校验失败。
  badRequest,

  /// HTTP 401，或 msg 文案表明登录已失效（本层已顺手清 token）。
  unauthorized,

  /// HTTP 5xx 或 code -1：服务端异常。
  server,

  /// 其它非 0 业务码（403/404/429/500+code 500 等）。
  business,

  /// 连接失败/超时，没有拿到信封。
  transport,

  /// 拿到了响应，但不是 {code,msg,data}。
  malformed,
}

class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.message,
    this.code,
    this.httpStatus,
  });

  final ApiErrorKind kind;
  final String message;

  /// 信封里的 `code`；传输层失败时为 null。
  final int? code;

  /// HTTP 状态码；传输层失败时为 null。
  final int? httpStatus;

  @override
  String toString() =>
      'ApiException(${kind.name}, code: $code, http: $httpStatus): $message';
}

/// 401：调用方应把用户送回登录页；token 已由 [ApiClient] 清掉。
class UnauthorizedException extends ApiException {
  // kind 必须由本类固定，无法把三个参数全改成 super 参数。
  // ignore: use_super_parameters
  const UnauthorizedException({
    required String message,
    int? code,
    int? httpStatus,
  }) : super(
          kind: ApiErrorKind.unauthorized,
          message: message,
          code: code,
          httpStatus: httpStatus,
        );
}
