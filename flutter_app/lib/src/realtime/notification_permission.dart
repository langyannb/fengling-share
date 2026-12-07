import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'native_bridge.dart';
import 'realtime_providers.dart';

/// 原生权限状态（`MethodChannel` 的 `permissions`）。
class NativePermissions {
  const NativePermissions({
    this.notifications = false,
    this.battery = false,
    this.canRequest = false,
  });

  final bool notifications;
  final bool battery;

  /// Android 13+ 才能弹 POST_NOTIFICATIONS 的系统框。
  final bool canRequest;

  bool get allSatisfied => notifications && battery;
}

/// 一次性标记：问过用户就不再自动弹系统框（被拒后仍可在设置页手动再问）。
const notificationAskedKey = 'native_notif_permission_asked';

Future<NativePermissions> readNativePermissions() async {
  try {
    final map = await PlatformNativeBridge().permissions();
    return NativePermissions(
      notifications: map?['notifications'] == true,
      battery: map?['battery'] == true,
      canRequest: map?['canRequestNotifications'] == true,
    );
  } catch (_) {
    return const NativePermissions();
  }
}

/// 首次登录 / 首次进设置时请求一次通知权限。
///
/// 被拒绝不影响连接与后台收消息，只是不显示通知（`permissions` 会如实回报）。
/// `force` 用于设置页用户主动点「开启」。
Future<bool> ensureNotificationPermission(
  WidgetRef ref, {
  bool force = false,
}) async {
  if (!ref.read(nativeTransportAvailableProvider)) return false;

  final permissions = await readNativePermissions();
  if (permissions.notifications) return true;
  if (!permissions.canRequest) return false;

  final prefs = ref.read(sharedPreferencesProvider);
  if (!force && (prefs.getBool(notificationAskedKey) ?? false)) return false;
  if (!force) await prefs.setBool(notificationAskedKey, true);

  return PlatformNativeBridge().requestNotificationPermission();
}
