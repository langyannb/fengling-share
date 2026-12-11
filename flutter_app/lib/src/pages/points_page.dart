import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../browse/widgets/dialogs.dart' show showMessage;
import '../design/components/states.dart';
import '../design/motion/format_count.dart';
import '../models/points.dart';
import '../points/points_controller.dart';
import '../points/points_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 游客在「我的」或积分页点入口时的统一动作：先登录，再进积分中心。
Future<void> openPointsPage(BuildContext context, WidgetRef ref) async {
  final ok = await requireSignIn(context, ref, action: '查看积分');
  if (!ok || !context.mounted) return;
  await prism.BaseNavigator.push(context, const PointsPage());
}

/// 积分中心：余额 + 今日积分 + 连续签到 + 签到按钮 + 明细分页。
class PointsPage extends ConsumerWidget {
  const PointsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authSessionProvider).isSignedIn;
    final controller = ref.watch(pointsProvider);
    return prism.PrismScaffold(
      bar: PageBar(title: '积分中心', leading: PageBar.back(context)),
      body: PageBody(
        child: signedIn
            ? _PointsBody(controller: controller)
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.page),
                children: const [
                  SignInHint(
                    message: '登录后查看积分余额、签到和明细。',
                    action: '查看积分',
                  ),
                ],
              ),
      ),
    );
  }
}

class _PointsBody extends StatelessWidget {
  const _PointsBody({required this.controller});

  final PointsController controller;

  @override
  Widget build(BuildContext context) {
    final summary = controller.summary;
    if (summary == null) {
      if (controller.loading || controller.loadError == null) {
        return const _PointsSkeleton();
      }
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.page),
        children: [
          SizedBox(
            height: 320,
            child: ErrorState(
              message: controller.loadError!,
              onRetry: controller.load,
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        128,
      ),
      children: [
        _BalanceCard(controller: controller, summary: summary),
        const SizedBox(height: AppSpacing.section),
        SectionTitle(
          '积分明细',
          trailing: controller.logs.isEmpty
              ? null
              : '共 ${controller.logs.length} 条',
        ),
        _Logs(controller: controller),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '积分由签到和活动发放，明细以服务端记录为准。',
          textAlign: TextAlign.center,
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: prism.Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _BalanceCard extends ConsumerWidget {
  const _BalanceCard({required this.controller, required this.summary});

  final PointsController controller;
  final PointsSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    final earned = controller.lastEarned;
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '当前积分',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _AnimatedPoints(
                  value: summary.balance,
                  style: prism.AppTextStyle.display
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ),
              AnimatedSwitcher(
                duration: AppMotion.release,
                switchInCurve: AppMotion.settle,
                switchOutCurve: AppMotion.fade,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.85,
                      end: 1,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: earned == null
                    ? const SizedBox(key: ValueKey('no-earned'))
                    : Container(
                        key: ValueKey(earned),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: 2,
                        ),
                        decoration: ShapeDecoration(
                          color: scheme.primaryContainer,
                          shape: prism.AppShape.all(AppRadii.sm),
                        ),
                        child: Text(
                          '+${formatCount(earned)}',
                          style: prism.AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  label: '今日可得',
                  value: '+${formatCount(summary.todayPoints)}',
                ),
              ),
              Expanded(
                child: _Stat(
                  label: '连续签到',
                  value: '${summary.streak} 天',
                ),
              ),
            ],
          ),
          if (summary.rules.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            for (final rule in summary.rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '·',
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        rule,
                        style: prism.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: prism.FilledButton(
              onPressed: summary.checked || controller.checking
                  ? null
                  : () async {
                      final error = await controller.checkin();
                      if (error == null || !context.mounted) return;
                      await showMessage(
                        context,
                        title: '签到失败',
                        message: error,
                      );
                    },
              child: Text(
                controller.checking
                    ? '签到中…'
                    : summary.checked
                    ? '已签到'
                    : '签到',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedPoints extends StatelessWidget {
  const _AnimatedPoints({required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: AppMotion.count,
      curve: AppMotion.fade,
      builder: (context, current, _) => Text(
        formatCount(current.round()),
        style: style,
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: prism.AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
      ],
    );
  }
}

class _Logs extends StatelessWidget {
  const _Logs({required this.controller});

  final PointsController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.logsLoading && controller.logs.isEmpty) {
      return const _LogSkeleton();
    }
    if (controller.logsError != null && controller.logs.isEmpty) {
      return SizedBox(
        height: 220,
        child: ErrorState(
          message: controller.logsError!,
          onRetry: () => controller.loadLogs(),
        ),
      );
    }
    if (controller.logs.isEmpty) {
      return const SizedBox(
        height: 240,
        child: EmptyState(
          label: '还没有积分记录',
          description: '签到后积分变动会显示在这里。',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prism.generateGroup([
          for (final log in controller.logs) _LogRow(log: log),
        ]),
        if (controller.hasMoreLogs)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: prism.TonalButton(
                label: controller.logsLoadingMore ? '加载中…' : '加载更多',
                size: prism.TonalButtonSize.compact,
                onPressed: controller.logsLoadingMore
                    ? null
                    : () => controller.loadLogs(refresh: false),
              ),
            ),
          ),
        if (controller.logsError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              controller.logsError!,
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption1.of(context).copyWith(
                color: prism.Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.log});

  final PointsLog log;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final positive = log.amount >= 0;
    return prism.DecorationListItem(
      title: Text(log.title),
      subtitle: Text(log.createdAt),
      trailing: Text(
        '${positive ? '+' : ''}${formatCount(log.amount)}',
        style: prism.AppTextStyle.body
            .of(context, emphasized: true)
            .copyWith(color: positive ? scheme.primary : scheme.error),
      ),
    );
  }
}

class _PointsSkeleton extends StatelessWidget {
  const _PointsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: const [
        prism.Card(
          inert: true,
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              prism.SkeletonText(width: 80),
              SizedBox(height: AppSpacing.sm),
              prism.SkeletonPill(width: 160, height: 40),
              SizedBox(height: AppSpacing.md),
              prism.SkeletonText(width: 220),
              SizedBox(height: AppSpacing.lg),
              prism.SkeletonPill(width: 320, height: 40),
            ],
          ),
        ),
        SizedBox(height: AppSpacing.lg),
        _LogSkeleton(),
      ],
    );
  }
}

class _LogSkeleton extends StatelessWidget {
  const _LogSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        for (var i = 0; i < 4; i++)
          Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: prism.Card(
              inert: true,
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(child: prism.SkeletonText(width: 140)),
                  prism.SkeletonText(width: 48),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
