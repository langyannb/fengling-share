/// 实时通道的错误分类。UI 只需要按 [kind] 决定文案/动作，不必解析字符串。
enum RealtimeErrorKind {
  /// 调用发送时还没有连上（消息已进 outbox，连上后会补发）。
  notConnected,

  /// `WebSocket.add` 失败（连接刚断）。
  writeFailed,

  /// 发出去 15 秒没等到 `ack`（服务端没收到或没处理完）。
  ackTimeout,

  /// 服务端 `error` 帧（顶层 `code`/`msg`）。
  server,

  /// token 失效（握手失败后用 HTTP 探测确认）。
  unauthorized,

  /// 握手阶段失败：连不上、或连上后迟迟没有 `hello`。
  handshake,

  /// 3 个心跳周期没有收到任何帧，判定死连接。
  heartbeatTimeout,

  /// 收到不是 JSON、或者缺 `type` 的帧。
  protocol,

  /// 补拉失败（HTTP 错误）。连接不受影响。
  catchUp,

  /// 原生前台服务被系统限额（targetSdk 37 的 dataSync 24h/6h），后台连接已暂停。
  keepalive,
}

class RealtimeException implements Exception {
  const RealtimeException(this.kind, this.message, {this.code, this.clientMsgId});

  final RealtimeErrorKind kind;
  final String message;

  /// 服务端帧里的业务码（仅 [RealtimeErrorKind.server]）。
  final int? code;

  /// 相关消息的 `client_msg_id`（仅发送相关错误）。
  final String? clientMsgId;

  bool get isUnauthorized => kind == RealtimeErrorKind.unauthorized;

  @override
  String toString() =>
      'RealtimeException(${kind.name}, code: $code, clientMsgId: $clientMsgId): $message';
}

/// 发送相关失败：消息仍在 outbox 里（[ackTimeout]/[notConnected]/[writeFailed]），
/// 连上后会自动补发；[server] 表示服务端明确拒绝。
class RealtimeSendException extends RealtimeException {
  const RealtimeSendException(
    super.kind,
    super.message, {
    super.code,
    super.clientMsgId,
  });
}

class RealtimeUnauthorizedException extends RealtimeException {
  const RealtimeUnauthorizedException([String message = '登录已失效'])
      : super(RealtimeErrorKind.unauthorized, message);
}
