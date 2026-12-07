import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/fengling_api.dart';
import '../auth/auth_session.dart';
import '../config/server_config.dart';
import '../network/api_client.dart';
import '../storage/auth_store.dart';
import 'catchup.dart';
import 'native_bridge.dart';
import 'native_realtime_gateway.dart';
import 'outbox.dart';
import 'realtime_gateway.dart';
import 'ws_connection.dart';
import 'ws_cursor_store.dart';
import 'ws_errors.dart';
import 'ws_protocol.dart';

/// 启动时（`main.dart`）把已初始化的实例覆盖进来。
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw StateError(
    'sharedPreferencesProvider 未注入：main.dart 的 ProviderScope.overrides 必须传值',
  );
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final store = ref.watch(authStoreProvider);
  final client = ApiClient(
    baseUrl: () => ServerConfig.endpoints.api,
    store: store,
    // 回调要读当前会话，但不能 watch：否则每次改昵称/登录都会重建客户端、
    // 把实时连接一起拆掉。
    onUnauthorized: () => ref.read(authSessionProvider).handleUnauthorized(),
  );
  ref.onDispose(client.close);
  return client;
});

final authStoreProvider = Provider<AuthStore>(
  (ref) => AuthStore(ref.watch(sharedPreferencesProvider)),
);

/// 登录态的唯一可变来源。启动校验见 `auth/auth_gate.dart`。
final authSessionProvider = ChangeNotifierProvider<AuthSession>((ref) {
  final session = AuthSession(ref.watch(authStoreProvider));
  // api_base 变化时 refresh 清 token；这里同步内存登录态并回登录页。
  final sub = ServerConfig.changes.listen((_) => session.handleServerChanged());
  ref.onDispose(sub.cancel);
  return session;
});

final realtimeCursorStoreProvider = Provider<RealtimeCursorStore>(
  (ref) => RealtimeCursorStore(ref.watch(sharedPreferencesProvider)),
);

final realtimeOutboxProvider = Provider<Outbox>(
  (ref) => Outbox(ref.watch(sharedPreferencesProvider)),
);

/// 有没有原生实时层。`bootstrap()` 探测一次并由 `main.dart` 覆盖；
/// 默认 false = 桌面 / 单测 / 没编译原生层，退回 Dart 直连。
final nativeTransportAvailableProvider = Provider<bool>((ref) => false);

/// 全局唯一一条连接。UI 用 `ref.read(realtimeConnectionProvider).start()` 启动；
/// 别在 provider 里自动 start——没 token 时会白连。
///
/// 工厂二选一（永不并行，设计 §3.1）：
/// - Android 且桥可用 -> [NativeRealtimeGateway]（连接在原生，Dart 只收发）；
/// - 其它情况 -> [WsConnection]（M1b 的 Dart 直连）。
final realtimeConnectionProvider = Provider<RealtimeGateway>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final auth = AuthStore(prefs);
  final api = ref.watch(apiClientProvider);
  final outbox = ref.watch(realtimeOutboxProvider);

  if (ref.watch(nativeTransportAvailableProvider)) {
    final gateway = NativeRealtimeGateway(
      bridge: PlatformNativeBridge(),
      endpoint: () => Uri.parse(ServerConfig.endpoints.ws),
      token: () => auth.token,
      userId: () => auth.userId,
      outbox: outbox,
      catchUp: HttpCatchUpSource(api),
    );
    ref.onDispose(gateway.dispose);
    return gateway;
  }

  final connection = WsConnection(
    endpoint: () => Uri.parse(ServerConfig.endpoints.ws),
    token: () => auth.token,
    cursors: ref.watch(realtimeCursorStoreProvider),
    outbox: outbox,
    catchUp: HttpCatchUpSource(api),
    // `/ws` 握手 401 拿不到状态码，失败时用一次 user_me 确认 token 是否失效。
    verifyToken: () => FenglingApi(api).me(),
    dial: (uri, token) => WebSocket.connect(
      uri.toString(),
      headers: {'Authorization': 'Bearer $token'},
    ),
  );
  ref.onDispose(connection.dispose);
  return connection;
});

final realtimeStateProvider = StreamProvider<RealtimeState>(
  (ref) => ref.watch(realtimeConnectionProvider).states,
);

final realtimeEventsProvider = StreamProvider<RealtimeEvent>(
  (ref) => ref.watch(realtimeConnectionProvider).events,
);

final realtimeErrorsProvider = StreamProvider<RealtimeException>(
  (ref) => ref.watch(realtimeConnectionProvider).errors,
);

/// 前后台绑定：回前台重连、进后台断开。UI 根节点 `ref.watch` 一次即可生效。
///
/// 后台保持长连接要等 M4 的原生前台服务（Flutter 进程被冻结后连接必断）。
/// 另外没有接 `connectivity_plus`：心跳 3 个周期（默认 45s）能判出死连接，
/// 真要做「秒级感知网络切换」，在 [WsConnection.reconnectNow] 上加一个
/// connectivity 监听适配器即可，不必改传输层。
final realtimeLifecycleProvider = Provider<AppLifecycleListener>((ref) {
  final connection = ref.watch(realtimeConnectionProvider);
  final listener = AppLifecycleListener(
    onResume: () => connection.setAppActive(true),
    onHide: () => connection.setAppActive(false),
  );
  ref.onDispose(listener.dispose);
  return listener;
});
