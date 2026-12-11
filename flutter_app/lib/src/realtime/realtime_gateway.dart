import 'realtime_state.dart';
import 'ws_errors.dart';
import 'ws_protocol.dart';

/// 实时通道的对外形状。
///
/// 页面与 `ChatController` 只认这一组方法/流，不关心连接长在 Dart 还是原生：
/// - Android 有原生层时用 `NativeRealtimeGateway`（设计 §3.1 方案 C：单一连接在原生）；
/// - 桌面 / 单测 / 未编译原生层时用 `WsConnection`（M1b 的 Dart 直连）。
///
/// 两者**永不并行**，由 `realtimeConnectionProvider` 的工厂二选一。
abstract interface class RealtimeGateway {
  RealtimeState get state;

  /// 连接状态流（broadcast，不重放）。
  Stream<RealtimeState> get states;

  /// 消息 / 回执流（broadcast，不重放）。
  Stream<RealtimeEvent> get events;

  /// 错误流。
  Stream<RealtimeException> get errors;

  /// 开始连接。重复调用幂等；token 失效后重新登录也用它。
  void start();

  /// 断开并停止自动重连；原生实现同时清掉原生侧 token。
  Future<void> stop();

  /// 前后台切换。原生模式下由原生 Activity 计数决定，这里的调用是无害空操作。
  Future<void> setAppActive(bool active);

  /// 立刻重连（不等退避）。
  Future<void> reconnectNow();

  /// 发一条消息：先落 outbox，收到 `ack` 才删。
  Future<SendAck> send(OutgoingSend message);

  /// 已读回执，fire-and-forget。
  bool sendRead({int convId = 0, int groupId = 0, required int lastReadId});

  /// 输入中，fire-and-forget。
  bool sendTyping({int convId = 0, int groupId = 0});

  Future<void> dispose();
}
