import 'package:flutter/services.dart';

/// 原生实时层（`RealtimeBridge.kt`）的通道形状。
///
/// 抽成接口只为一件事：单测用假实现驱动 `NativeRealtimeGateway`，不必碰
/// binaryMessenger。线上实现见 [PlatformNativeBridge]。
abstract interface class NativeBridge {
  /// EventChannel `fengling/realtime`：服务端原始帧 + `{"type":"state"}`。
  Stream<dynamic> get frames;

  Future<Map<Object?, Object?>?> status();

  Future<bool> start({
    required String token,
    required int userId,
    required String endpoint,
  });

  Future<void> stop();

  Future<void> send(Map<String, dynamic> payload);

  Future<void> read({
    int convId = 0,
    int groupId = 0,
    required int lastReadId,
  });

  Future<void> typing({int convId = 0, int groupId = 0});

  /// 原生侧游标（冷启动补拉用）。
  Future<({int pmId, int groupId})> cursor();

  /// 补拉之后把见到过的最大 id 写回原生（只增不减）。
  Future<void> setCursor({required int pmId, required int groupId});

  Future<void> requestReconnect(String reason);

  Future<Map<Object?, Object?>?> permissions();

  Future<bool> openSettings(String target);

  /// 请求 POST_NOTIFICATIONS（Android 13+）；已授予或低版本直接返回 true。
  Future<bool> requestNotificationPermission();

  /// 取走「点击通知进入」的目标；没有目标时 null。只消费一次。
  Future<({int pmConvId, int groupId})?> consumeLaunchIntent();

  /// 播放一次系统通知音（前台横幅用）。
  ///
  /// EMUI 在前台时会把本应用的通知吞掉（不显示也不响），前台只能自己出声。
  Future<void> playAlert();
}

/// 真实的 MethodChannel / EventChannel 实现。
class PlatformNativeBridge implements NativeBridge {
  static const methodChannelName = 'fengling/transport';
  static const eventChannelName = 'fengling/realtime';

  static const _methods = MethodChannel(methodChannelName);
  static const _events = EventChannel(eventChannelName);

  Stream<dynamic>? _frames;

  /// 原生层在不在：`status` 能返回就说明 `MainActivity` 注册了桥。
  ///
  /// 启动期探一次（`bootstrap`），没有原生层就退回 Dart 直连，桌面与单测不受影响。
  static Future<bool> probe() async {
    try {
      await _methods
          .invokeMethod<Map<Object?, Object?>>('status')
          .timeout(const Duration(seconds: 1));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<dynamic> get frames =>
      _frames ??= _events.receiveBroadcastStream();

  @override
  Future<Map<Object?, Object?>?> status() =>
      _methods.invokeMethod<Map<Object?, Object?>>('status');

  @override
  Future<bool> start({
    required String token,
    required int userId,
    required String endpoint,
  }) async {
    final result = await _methods.invokeMethod<Map<Object?, Object?>>(
      'start',
      {'token': token, 'userId': userId, 'endpoint': endpoint},
    );
    return result?['running'] == true;
  }

  @override
  Future<void> stop() => _methods.invokeMethod<void>('stop');

  @override
  Future<void> send(Map<String, dynamic> payload) =>
      _methods.invokeMethod<void>('send', {'payload': payload});

  @override
  Future<void> read({
    int convId = 0,
    int groupId = 0,
    required int lastReadId,
  }) =>
      _methods.invokeMethod<void>('read', {
        'convId': convId,
        'groupId': groupId,
        'lastReadId': lastReadId,
      });

  @override
  Future<void> typing({int convId = 0, int groupId = 0}) =>
      _methods.invokeMethod<void>('typing', {
        'convId': convId,
        'groupId': groupId,
      });

  @override
  Future<({int pmId, int groupId})> cursor() async {
    final result = await _methods
        .invokeMethod<Map<Object?, Object?>>('cursor');
    return (
      pmId: (result?['pmId'] as num?)?.toInt() ?? 0,
      groupId: (result?['groupId'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<void> setCursor({required int pmId, required int groupId}) =>
      _methods.invokeMethod<void>('setCursor', {
        'pmId': pmId,
        'groupId': groupId,
      });

  @override
  Future<void> requestReconnect(String reason) =>
      _methods.invokeMethod<void>('requestReconnect', {'reason': reason});

  @override
  Future<Map<Object?, Object?>?> permissions() =>
      _methods.invokeMethod<Map<Object?, Object?>>('permissions');

  @override
  Future<bool> openSettings(String target) async {
    final result = await _methods
        .invokeMethod<Map<Object?, Object?>>('openSettings', {'target': target});
    return result?['opened'] == true;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      // 系统对话框可能一直挂着（用户没点），30 秒后按「没给」处理，别卡住设置页
      return await _methods
              .invokeMethod<bool>('requestNotificationPermission')
              .timeout(const Duration(seconds: 30), onTimeout: () => false) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<({int pmConvId, int groupId})?> consumeLaunchIntent() async {
    try {
      final result = await _methods
          .invokeMethod<Map<Object?, Object?>>('consumeLaunchIntent');
      if (result == null) return null;
      final pmConvId = (result['pmConvId'] as num?)?.toInt() ?? 0;
      final groupId = (result['groupId'] as num?)?.toInt() ?? 0;
      if (pmConvId <= 0 && groupId <= 0) return null;
      return (pmConvId: pmConvId, groupId: groupId);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> playAlert() async {
    try {
      await _methods.invokeMethod<void>('playAlert');
    } catch (_) {
      // 没有原生层 / 系统不给声音都不影响横幅
    }
  }
}
