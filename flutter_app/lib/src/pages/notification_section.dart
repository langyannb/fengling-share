import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/tokens.dart';
import '../realtime/native_bridge.dart';
import '../realtime/notification_permission.dart';
import '../realtime/realtime_providers.dart';
import 'keepalive_guide.dart';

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
    final scheme = prism.Theme.of(context).colorScheme;
    final permissions = _permissions;
    final notifications = permissions?.notifications ?? false;
    final battery = permissions?.battery ?? false;
    final canRequest = permissions?.canRequest ?? false;

    return Column(
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '消息通知',
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                notifications && battery
                    ? '权限齐全，退到后台也能收到提醒。'
                    : '后台提醒依赖通知权限与电池优化，建议都打开。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              _Row(
                title: '通知权限',
                subtitle: notifications ? '已开启' : '未开启：后台收不到提醒，但消息仍会同步',
                actionLabel: notifications
                    ? '系统设置'
                    : canRequest
                        ? '开启'
                        : '系统设置',
                enabled: !_busy,
                onPressed: notifications
                    ? () => _open('notifications')
                    : canRequest
                        ? _request
                        : () => _open('notifications'),
              ),
              const SizedBox(height: AppSpacing.xs),
              _Row(
                title: '电池优化',
                subtitle: battery ? '已允许后台运行' : '未设置：系统可能冻结后台连接',
                actionLabel: '去设置',
                enabled: true,
                onPressed: () => _open('battery'),
              ),
              const SizedBox(height: AppSpacing.xs),
              _Row(
                title: '自启动',
                subtitle: 'ColorOS / MIUI 等需要手动允许，划掉后才容易恢复连接',
                actionLabel: '去设置',
                enabled: true,
                onPressed: () => _open('autoStart'),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        prism.Card(
          padding: EdgeInsets.zero,
          onPressed: () =>
              prism.BaseNavigator.push(context, const KeepAliveGuidePage()),
          child: const ContentListRow(
            title: '后台保活引导',
            subtitle: '电池优化、自启动与最近任务锁定',
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.enabled,
    required this.onPressed,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                subtitle,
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
