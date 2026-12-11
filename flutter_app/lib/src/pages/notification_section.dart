import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/components/settings_group.dart';
import '../realtime/native_bridge.dart';
import '../realtime/notification_permission.dart';
import '../realtime/realtime_providers.dart';

/// 设置页「消息通知」区块（M4-2）：权限状态 + 系统设置入口。
///
/// 通知本身由原生前台服务弹（Dart 不在后台运行），这里只负责把状态讲清楚、
/// 把用户送到系统页面。没有原生层（桌面 / 单测）时整块不显示。
class NotificationSection extends ConsumerStatefulWidget {
  const NotificationSection({super.key});

  @override
  ConsumerState<NotificationSection> createState() =>
      _NotificationSectionState();
}

class _NotificationSectionState extends ConsumerState<NotificationSection>
    with WidgetsBindingObserver {
  NativePermissions? _permissions;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_initial()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置页回来，状态可能变了
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _initial() async {
    if (!ref.read(nativeTransportAvailableProvider)) return;
    // 首次进设置时问一次；被拒过就不再自动弹
    await ensureNotificationPermission(ref);
    await _load();
  }

  Future<void> _load() async {
    final permissions = await readNativePermissions();
    if (!mounted) return;
    setState(() => _permissions = permissions);
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    try {
      await ensureNotificationPermission(ref, force: true);
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String target) async {
    await PlatformNativeBridge().openSettings(target);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(nativeTransportAvailableProvider)) {
      return const SizedBox.shrink();
    }
    final permissions = _permissions;
    final notifications = permissions?.notifications ?? false;
    final battery = permissions?.battery ?? false;
    final canRequest = permissions?.canRequest ?? false;

    return SettingsGroup(
      title: '消息通知',
      children: [
        SettingsRow(
          icon: CupertinoIcons.bell,
          title: '通知权限',
          value: notifications ? '已开启' : '未开启',
          onTap: !_busy
              ? (notifications
                    ? () => _open('notifications')
                    : canRequest
                    ? _request
                    : () => _open('notifications'))
              : null,
        ),
        SettingsRow(
          icon: CupertinoIcons.checkmark_shield,
          title: '电池优化',
          value: battery ? '已允许' : '未设置',
          onTap: () => _open('battery'),
        ),
        SettingsRow(
          icon: CupertinoIcons.arrow_2_circlepath,
          title: '自启动',
          value: '需手动确认',
          onTap: () => _open('autoStart'),
        ),
      ],
    );
  }
}
