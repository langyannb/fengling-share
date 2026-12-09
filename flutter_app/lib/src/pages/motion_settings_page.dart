import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/settings_group.dart';
import '../design/tokens.dart';
import '../nav/page_motion.dart';
import '../theme/theme_controller.dart';
import 'page_bar.dart';

/// 动画设置：一个全局强度 + 五类页面的覆盖。
///
/// 已接入的页面：设置（横向层级）、详情（容器变换）、群聊/私聊（自下而上）。
/// 其余页面这一轮不改，下一轮按同一套 [PageMotionKind] 铺开。
class MotionSettingsPage extends StatelessWidget {
  const MotionSettingsPage({super.key, required this.controller});

  final ThemeController controller;

  void _update(PageMotionSettings next) =>
      controller.update(controller.state.copyWith(motion: next));

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(
        title: '动画',
        leading: PageBar.circleBack(context),
        titleStyle: prism.AppTextStyle.headline,
      ),
      body: PageBody(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final motion = controller.state.motion;
            final reduce = disableAnimationsOf(context);
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              children: [
                Text(
                  '动画',
                  style: prism.AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '所有转场用同一组 AppMotion 参数。关 = 全部瞬时；'
                  '每一类页面也可以单独覆盖。',
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                if (reduce) ...[
                  const SizedBox(height: AppSpacing.sm),
                  prism.Card(
                    radius: AppRadii.xl,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      '系统已开启「减少动效」，所有档位都按关执行。',
                      style: prism.AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                _LevelCard(
                  title: '强度',
                  subtitle: '全局默认，页面没有单独覆盖时用它',
                  level: motion.level,
                  onChanged: (level) => _update(motion.withLevel(level)),
                ),
                SettingsGroup(
                  title: '按页面类型覆盖',
                  children: [
                    for (final kind in PageMotionKind.values)
                      _OverrideRow(
                        kind: kind,
                        value: motion.overrides[kind],
                        onChanged: (level) =>
                            _update(motion.withOverride(kind, level)),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({
    required this.title,
    required this.subtitle,
    required this.level,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final PageMotionLevel level;
  final ValueChanged<PageMotionLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: AppRadii.xl,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: prism.AppTextStyle.body
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          prism.SegmentedControl<PageMotionLevel>(
            key: const ValueKey('motion-level'),
            segments: [
              for (final value in PageMotionLevel.values) (value, value.label),
            ],
            value: level,
            onChanged: onChanged,
            size: prism.TonalButtonSize.compact,
            stretches: true,
          ),
        ],
      ),
    );
  }
}

class _OverrideRow extends StatelessWidget {
  const _OverrideRow({
    required this.kind,
    required this.value,
    required this.onChanged,
  });

  final PageMotionKind kind;
  final PageMotionLevel? value;
  final ValueChanged<PageMotionLevel?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            kind.label,
            style: prism.AppTextStyle.body
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            kind.pages,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          prism.SegmentedControl<PageMotionLevel?>(
            key: ValueKey('motion-${kind.name}'),
            segments: [
              (null, '跟随'),
              for (final level in PageMotionLevel.values) (level, level.label),
            ],
            value: value,
            onChanged: onChanged,
            size: prism.TonalButtonSize.compact,
            stretches: true,
          ),
        ],
      ),
    );
  }
}
