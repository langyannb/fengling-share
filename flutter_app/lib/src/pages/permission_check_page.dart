import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/settings_group.dart';
import '../download/download_providers.dart';
import '../realtime/native_bridge.dart';
import '../realtime/notification_permission.dart';
import '../realtime/realtime_providers.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 首次打开的一次性标记：同意隐私政策后引导过一遍权限就不再自动弹。
const permissionOnboardingDoneKey = 'permission_onboarding_done';

/// 首次进主界面前的权限引导门。
///
/// 放在 `PrivacyConsentGate` 的 child 里，所以一定在同意之后；走完（或跳过）写
/// [permissionOnboardingDoneKey]，之后启动直接进 [child]。没有原生层（桌面 / 单测）
/// 就没有系统权限可引导，直接放行。
class PermissionOnboardingGate extends ConsumerStatefulWidget {
  const PermissionOnboardingGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PermissionOnboardingGate> createState() =>
      _PermissionOnboardingGateState();
}

class _PermissionOnboardingGateState
    extends ConsumerState<PermissionOnboardingGate> {
  late bool _done;

  @override
  void initState() {
    super.initState();
    _done =
        !ref.read(nativeTransportAvailableProvider) ||
        (ref
                .read(sharedPreferencesProvider)
                .getBool(permissionOnboardingDoneKey) ??
            false);
  }

  Future<void> _finish() async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(permissionOnboardingDoneKey, true);
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;
    return PermissionCheckPage(
      onboarding: true,
      onFinish: () => unawaited(_finish()),
    );
  }
}

/// 权限检查：逐项报真实状态并跳到对应的系统页。首次引导与设置里的入口共用。
///
/// 全部跳过也能用：这些权限只影响消息提醒和「下载完直接安装」，
/// 真正用到时各页面自己还有兜底（下载中心会带你去开安装权限）。
class PermissionCheckPage extends ConsumerStatefulWidget {
  const PermissionCheckPage({super.key, this.onboarding = false, this.onFinish});

  /// 首次引导：没有返回按钮，底部是「完成 / 跳过」，两个都算走完。
  final bool onboarding;

  /// 走完（或跳过）时调用；设置里进来时为空。
  final VoidCallback? onFinish;

  @override
  ConsumerState<PermissionCheckPage> createState() =>
      _PermissionCheckPageState();
}

class _PermissionCheckPageState extends ConsumerState<PermissionCheckPage>
    with WidgetsBindingObserver {
  NativePermissions? _permissions;

  /// null = 还没查到（原生层不在时一直是 null，不谎报「未开启」）。
  bool? _canInstall;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统权限页回来，状态可能变了。
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (!ref.read(nativeTransportAvailableProvider)) return;
    final permissions = await readNativePermissions();
    if (!mounted) return;
    bool? canInstall;
    try {
      canInstall = await ref.read(downloadPlatformProvider).canInstall();
    } catch (_) {
      canInstall = null;
    }
    if (!mounted) return;
    setState(() {
      _permissions = permissions;
      _canInstall = canInstall;
    });
  }

  /// 点一下、去系统页、回来再读一遍状态；连点只算一次。
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        unawaited(_load());
      }
    }
  }

  Future<void> _notifications() => _run(() async {
    final permissions = _permissions;
    if (permissions?.notifications == true) {
      await PlatformNativeBridge().openSettings('notifications');
    } else if (permissions?.canRequest == true) {
      // Android 13+ 能直接弹系统框；低版本只能去系统设置里关/开。
      await ensureNotificationPermission(ref, force: true);
    } else {
      await PlatformNativeBridge().openSettings('notifications');
    }
  });

  Future<void> _installPermission() => _run(() async {
    try {
      await ref.read(downloadPlatformProvider).openInstallSettings();
    } catch (_) {
      // 原生层不在就什么也开不了，按钮本来也不该点到这里。
    }
  });

  Future<void> _battery() =>
      _run(() => PlatformNativeBridge().openSettings('battery'));

  Future<void> _autoStart() =>
      _run(() => PlatformNativeBridge().openSettings('autoStart'));

  /// 已开 / 未开 / 查不到（自启动没有公开 API，只能让用户自己看）。
  static String _status(bool? granted) => granted == null
      ? '需手动确认'
      : granted
      ? '已开启'
      : '未开启';

  @override
  Widget build(BuildContext context) {
    final supported = ref.watch(nativeTransportAvailableProvider);
    final permissions = _permissions;
    final notifications = permissions?.notifications;
    final battery = permissions?.battery;

    return prism.PrismScaffold(
      bar: PageBar(
        title: widget.onboarding ? '开启权限' : '权限检查',
        leading: widget.onboarding ? null : PageBar.back(context),
      ),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            if (!supported)
              const SettingsGroup(
                title: '系统权限',
                children: [
                  SettingsRow(
                    title: '当前平台',
                    value: '无需检查',
                    showChevron: false,
                  ),
                ],
              )
            else
              SettingsGroup(
                title: '系统权限',
                children: [
                  SettingsRow(
                    icon: CupertinoIcons.bell,
                    title: '通知权限',
                    value: _status(notifications),
                    onTap: _busy ? null : _notifications,
                  ),
                  SettingsRow(
                    icon: CupertinoIcons.arrow_down_circle,
                    title: '安装未知应用',
                    value: _status(_canInstall),
                    onTap: _busy ? null : _installPermission,
                  ),
                  SettingsRow(
                    icon: CupertinoIcons.checkmark_shield,
                    title: '电池优化',
                    value: _status(battery),
                    onTap: _busy ? null : _battery,
                  ),
                  SettingsRow(
                    icon: CupertinoIcons.arrow_2_circlepath,
                    title: '自启动',
                    value: _status(null),
                    onTap: _busy ? null : _autoStart,
                  ),
                ],
              ),
            if (widget.onboarding) ...[
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: prism.TonalButton(
                  label: '完成',
                  onPressed: widget.onFinish,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Center(
                child: prism.TextButton(
                  onPressed: widget.onFinish,
                  child: const Text('跳过，稍后在设置里检查'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
