import 'ws_errors.dart';

/// 实时连接的状态类型。
///
/// 单独一个文件是因为它现在有两个实现（Dart 直连的 `WsConnection` 与原生桥
/// `NativeRealtimeGateway`）；`ws_connection.dart` 仍然 re-export，老的 import 不用改。
enum RealtimeStatus {
  /// 没在跑（还没 start、已 stop、或在后台）。
  offline,

  /// 第一次连接中。
  connecting,

  /// 已连上并收到 hello。
  connected,

  /// 断了，等退避后重连。
  reconnecting,

  /// token 失效，已停止自动重连；重新登录后调 `start()`。
  unauthorized,
}

class RealtimeState {
  const RealtimeState({
    required this.status,
    this.attempt = 0,
    this.nextRetry,
    this.lastError,
  });

  final RealtimeStatus status;

  /// 连续失败次数（连上后归零）。
  final int attempt;

  /// [RealtimeStatus.reconnecting] 时下一次重连的等待时长。
  final Duration? nextRetry;

  final RealtimeException? lastError;

  bool get isOnline => status == RealtimeStatus.connected;

  @override
  String toString() => 'RealtimeState(${status.name}, attempt: $attempt, '
      'next: ${nextRetry?.inMilliseconds}ms, error: $lastError)';
}
