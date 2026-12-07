import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/dialogs.dart' show showMessage;
import '../design/components/app_card.dart';
import '../design/tokens.dart';
import '../realtime/native_bridge.dart';
import '../realtime/notification_permission.dart';
import '../realtime/realtime_providers.dart';
import 'page_bar.dart';

/// 提示条「已关闭」标记。只写一次，之后不再出现。
const keepAliveBannerDismissedKey = 'keepalive_banner_dismissed';

/// 提示条显示条件：用户没关过，且电池优化还没开。
bool shouldShowKeepAliveBanner({
  required bool dismissed,
  required bool battery,
}) => !dismissed && !battery;

/// 后台保活引导（M4-4）：电池优化、自启动、最近任务锁定三项设置。
///
/// 前两项只能跳系统页，第三项没有 API 也没有厂商入口，只能讲做法。
/// 状态只有电池优化能检测，所以从系统页回来时重新读一次。
class KeepAliveGuidePage extends ConsumerStatefulWidget {
  const KeepAliveGuidePage({super.key});

  @override
  ConsumerState<KeepAliveGuidePage> createState() => _KeepAliveGuidePageState();
}

class _KeepAliveGuidePageState extends ConsumerState<KeepAliveGuidePage>
    with WidgetsBindingObserver {
  NativePermissions? _permissions;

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
    // 从系统设置 / 系统弹框回来，电池优化状态可能已经变了
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final permissions = await readNativePermissions();
    if (!mounted) return;
    setState(() => _permissions = permissions);
  }

  Future<void> _open(String target) async {
    await PlatformNativeBridge().openSettings(target);
  }

  Future<void> _lockHelp() {
    return showMessage(
      context,
      title: '锁定最近任务',
      message:
          '打开最近任务（多任务）界面，找到风铃分享的卡片：ColorOS 上按住卡片向下拉，'
          '出现小锁图标就是锁上了；其它系统通常是长按卡片后点「锁定」。\n\n'
          '锁定后，系统一键清理内存时不会把本应用划掉。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final permissions = _permissions;
    final battery = permissions?.battery;
    return prism.PrismScaffold(
      bar: PageBar(title: '后台保活', leading: PageBar.back(context)),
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
              '国产系统会冻结后台应用，消息可能晚到。下面三项能明显减少被冻结，但不保证彻底解决。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            _StepCard(
              index: 1,
              icon: CupertinoIcons.battery_100,
              title: '忽略电池优化',
              description: '允许本应用在后台持续运行，不被系统省电策略冻结。',
              status: battery == null
                  ? const _Status.unknown()
                  : battery
                      ? const _Status('已开启', _StatusTone.ok)
                      : const _Status('未开启', _StatusTone.warn),
              actionLabel: battery == true ? '系统设置' : '去开启',
              onAction: () => _open('battery'),
            ),
            const SizedBox(height: AppSpacing.card),
            _StepCard(
              index: 2,
              icon: CupertinoIcons.arrow_clockwise,
              title: '允许自启动',
              description: '被系统清理后还能自己恢复连接；ColorOS、MIUI 等需要手动允许。',
              status: const _Status('需手动确认', _StatusTone.manual),
              actionLabel: '去设置',
              onAction: () => _open('autoStart'),
            ),
            const SizedBox(height: AppSpacing.card),
            _StepCard(
              index: 3,
              icon: CupertinoIcons.pin,
              title: '锁定最近任务',
              description: '在最近任务里锁定卡片，一键清理时不会把本应用划掉。',
              status: const _Status('需手动确认', _StatusTone.manual),
              actionLabel: '怎么做',
              onAction: _lockHelp,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '说实话',
                    style: prism.AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    '不同 ROM、不同省电模式下效果差别很大，三项全开也可能有延迟，'
                    '这里没法承诺「一定能秒收」。',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '打开 App 时会自动补拉期间的消息，不会丢。',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 通知中心顶部提示条：电池优化没开才出现，关掉一次就不再弹。
///
/// 没原生层（桌面 / 单测）时始终不显示。
class KeepAliveBanner extends ConsumerStatefulWidget {
  const KeepAliveBanner({super.key});

  @override
  ConsumerState<KeepAliveBanner> createState() => _KeepAliveBannerState();
}

class _KeepAliveBannerState extends ConsumerState<KeepAliveBanner>
    with WidgetsBindingObserver {
  bool _visible = false;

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
    // 用户可能刚从引导页 / 系统页回来
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (!ref.read(nativeTransportAvailableProvider)) return;
    final dismissed = ref
            .read(sharedPreferencesProvider)
            .getBool(keepAliveBannerDismissedKey) ??
        false;
    final permissions = await readNativePermissions();
    if (!mounted) return;
    setState(
      () => _visible = shouldShowKeepAliveBanner(
        dismissed: dismissed,
        battery: permissions.battery,
      ),
    );
  }

  Future<void> _dismiss() async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(keepAliveBannerDismissedKey, true);
    if (!mounted) return;
    setState(() => _visible = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xs,
        AppSpacing.page,
        0,
      ),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
        ),
        onTap: () =>
            prism.BaseNavigator.push(context, const KeepAliveGuidePage()),
        child: Row(
          children: [
            Icon(CupertinoIcons.bell, size: 18, color: scheme.primary),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                '后台消息可能被系统冻结，点这里做三项设置',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
            ),
            prism.IconButton(
              onPressed: _dismiss,
              icon: Icon(CupertinoIcons.xmark, size: 16),
              tooltip: '不再提示',
            ),
          ],
        ),
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.index,
    required this.icon,
    required this.title,
    required this.description,
    required this.status,
    required this.actionLabel,
    required this.onAction,
  });

  final int index;
  final IconData icon;
  final String title;
  final String description;
  final _Status status;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '$index. $title',
                  style: prism.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _StatusPill(status: status),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            description,
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: prism.TonalButton(
              label: actionLabel,
              size: prism.TonalButtonSize.compact,
              onPressed: onAction,
            ),
          ),
        ],
      ),
    );
  }
}

enum _StatusTone { ok, warn, manual }

class _Status {
  const _Status(this.label, this.tone);
  const _Status.unknown() : this('检测中', _StatusTone.manual);

  final String label;
  final _StatusTone tone;
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final _Status status;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final (background, foreground) = switch (status.tone) {
      _StatusTone.ok => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _StatusTone.warn => (scheme.errorContainer, scheme.onErrorContainer),
      _StatusTone.manual => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        status.label,
        maxLines: 1,
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: foreground),
      ),
    );
  }
}
