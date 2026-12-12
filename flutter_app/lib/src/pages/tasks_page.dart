import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import '../auth/require_auth.dart';
import '../browse/widgets/dialogs.dart' show messageOf, showMessage;
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../design/components/states.dart';
import '../design/motion/format_count.dart';
import '../models/rewards.dart';
import '../points/points_providers.dart';
import '../points/rewards_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

Future<void> openTasksPage(BuildContext context, WidgetRef ref) async {
  final ok = await requireSignIn(context, ref, action: '查看任务');
  if (!ok || !context.mounted) return;
  await prism.BaseNavigator.push(context, const TasksPage());
}

class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key});

  @override
  ConsumerState<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends ConsumerState<TasksPage> {
  String? _claiming;

  Future<void> _claim(TaskItem task) async {
    if (_claiming != null) return;
    setState(() => _claiming = task.key);
    try {
      final result = await ref.read(fenglingApiProvider).taskClaim(task.key);
      if (!mounted) return;
      ref.invalidate(tasksProvider);
      ref.invalidate(pointsProvider);
      prism.BannerHost.maybeOf(
        context,
      )?.show('领取成功 +${formatCount(result.earned)} 积分', level: prism.BannerLevel.success);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '领取失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _claiming = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authSessionProvider).isSignedIn;
    final tasks = ref.watch(tasksProvider);
    return prism.PrismScaffold(
      bar: PageBar(title: '任务', leading: PageBar.back(context)),
      body: PageBody(
        child: !signedIn
            ? ListView(
                padding: const EdgeInsets.all(AppSpacing.page),
                children: const [
                  SignInHint(message: '登录后做任务、领积分。', action: '查看任务'),
                ],
              )
            : tasks.when(
                loading: () => const _TasksSkeleton(),
                error: (error, _) => Padding(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  child: SizedBox(
                    height: 320,
                    child: ErrorState(
                      message: messageOf(error),
                      onRetry: () => ref.invalidate(tasksProvider),
                    ),
                  ),
                ),
                data: (data) => _content(data),
              ),
      ),
    );
  }

  Widget _content(TasksData data) {
    final scheme = prism.Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.xl,
      ),
      children: [
        GlassSurface(
          layer: AppGlassLayer.glass,
          radius: AppRadii.card,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '当前积分',
                  style: prism.AppTextStyle.body
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              Text(
                formatCount(data.balance),
                style: prism.AppTextStyle.title2
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.primary),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionTitle('任务', trailing: '${data.items.length} 个'),
        if (data.items.isEmpty)
          const SizedBox(
            height: 220,
            child: EmptyState(
              label: '暂无任务',
              description: '管理员配置任务后会显示在这里。',
            ),
          )
        else
          for (final task in data.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: _TaskCard(
                task: task,
                busy: _claiming == task.key,
                onClaim: () => _claim(task),
              ),
            ),
      ],
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.busy,
    required this.onClaim,
  });

  final TaskItem task;
  final bool busy;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final done = task.claimed;
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.name,
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                if (task.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    task.description,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  task.progressText,
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                Text(
                  '+${formatCount(task.points)} 积分',
                  style: prism.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (done)
            Text(
              '已领取',
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            )
          else
            prism.FilledButton(
              onPressed: task.claimable && !busy ? onClaim : null,
              child: Text(
                busy
                    ? '领取中…'
                    : task.claimable
                    ? '领取'
                    : '未完成',
              ),
            ),
        ],
      ),
    );
  }
}

class _TasksSkeleton extends StatelessWidget {
  const _TasksSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppSpacing.page),
    children: const [
      prism.Card(
        inert: true,
        padding: EdgeInsets.all(AppSpacing.md),
        child: prism.SkeletonText(width: 220),
      ),
      SizedBox(height: AppSpacing.md),
      prism.Card(
        inert: true,
        padding: EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            prism.SkeletonText(width: 120),
            SizedBox(height: AppSpacing.xs),
            prism.SkeletonText(width: 200),
            SizedBox(height: AppSpacing.sm),
            prism.SkeletonPill(width: 80, height: 32),
          ],
        ),
      ),
    ],
  );
}
