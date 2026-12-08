import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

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
    final scheme = prism.Theme.of(context).colorScheme;
    final supported = ref.watch(nativeTransportAvailableProvider);
    final permissions = _permissions;
    final notifications = permissions?.notifications;
    final battery = permissions?.battery;
    final canRequest = permissions?.canRequest ?? false;

    final caption = prism.AppTextStyle.caption1
        .of(context)
        .copyWith(color: scheme.onSurfaceVariant);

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
            Text(
              widget.onboarding ? '按需开启，全部跳过也能正常使用' : '按需开启，随时可以再来检查',
              style: prism.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              '这些权限只影响消息提醒，以及「下载完直接安装」。'
              '不给也能浏览、下载，只是对应那一步要手动去系统设置里开。',
              style: caption.copyWith(height: 1.5),
            ),
            const SizedBox(height: AppSpacing.md),
            if (!supported)
              Text('当前平台没有需要检查的系统权限。', style: caption)
            else
              prism.Card(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  children: [
                    _CheckRow(
                      title: '通知权限',
                      status: _status(notifications),
                      detail: notifications == true
                          ? '新消息能弹出提醒'
                          : canRequest
                          ? '点「开启」在系统弹框里允许'
                          : '在系统设置里打开通知',
                      granted: notifications,
                      actionLabel: notifications == true
                          ? '系统设置'
                          : canRequest
                          ? '开启'
                          : '去设置',
                      enabled: !_busy,
                      onPressed: _notifications,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _CheckRow(
                      title: '安装未知应用',
                      status: _status(_canInstall),
                      detail: _canInstall == true
                          ? '下载的安装包能直接安装'
                          : '下载的 APK 需要这个权限才装得上',
                      granted: _canInstall,
                      actionLabel: '去设置',
                      enabled: !_busy,
                      onPressed: _installPermission,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _CheckRow(
                      title: '电池优化',
                      status: _status(battery),
                      detail: battery == true
                          ? '后台连接不容易被系统冻结'
                          : '建议放行，否则后台收消息可能断',
                      granted: battery,
                      actionLabel: '去设置',
                      enabled: !_busy,
                      onPressed: _battery,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _CheckRow(
                      title: '自启动',
                      status: _status(null),
                      detail: 'ColorOS / MIUI / 华为等要手动允许，'
                          '划掉后台后才容易恢复连接',
                      granted: null,
                      actionLabel: '去设置',
                      enabled: !_busy,
                      onPressed: _autoStart,
                    ),
                  ],
                ),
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
            ] else ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                '入口在「设置 → 权限检查」，随时能再打开。',
                style: caption,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 一行权限：勾（已开）/ 空框（未开 / 查不到）+ 状态 + 跳转按钮。
class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.title,
    required this.status,
    required this.detail,
    required this.granted,
    required this.actionLabel,
    required this.enabled,
    required this.onPressed,
  });

  final String title;
  final String status;
  final String detail;

  /// null = 没有可查的状态。
  final bool? granted;
  final String actionLabel;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 22,
          child: granted == true
              ? GlyphIcon(Glyphs.check, size: 16, color: scheme.primary)
              : null,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$title · $status',
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                detail,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        prism.TonalButton(
          label: actionLabel,
          size: prism.TonalButtonSize.compact,
          onPressed: enabled ? onPressed : null,
        ),
      ],
    );
  }
}
