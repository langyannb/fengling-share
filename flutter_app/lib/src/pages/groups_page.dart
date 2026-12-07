import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../design/components/unread_badge.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../models/social.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'group_chat_page.dart';
import 'page_bar.dart';
import 'pm_conversations_list.dart';

/// 「群组」tab：顶部「群组 / 私聊」分段；群列表与私聊会话列表共用这块 PageBody。
class GroupsPage extends ConsumerStatefulWidget {
  const GroupsPage({super.key});

  @override
  ConsumerState<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends ConsumerState<GroupsPage> {
  bool _joining = false;

  /// 0 = 群聊，1 = 私聊（与旧版 LiquidSegmentedBar 的默认落点一致）。
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(socialGroupsProvider);
    return PageBody(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.xs,
              AppSpacing.page,
              AppSpacing.xs,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: prism.SegmentedControl<int>(
                segments: const <(int, String)>[(0, '群组'), (1, '私聊')],
                value: _tab,
                onChanged: (value) => setState(() => _tab = value),
                size: prism.TonalButtonSize.compact,
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                groups.when(
                  loading: () => const _GroupsSkeleton(),
                  error: (error, _) => ErrorState(
                    message: messageOf(error),
                    onRetry: () => ref.invalidate(socialGroupsProvider),
                  ),
                  data: (list) => _GroupsBody(
                    groups: list,
                    onRefresh: () async {
                      ref.invalidate(socialGroupsProvider);
                      await ref.read(socialGroupsProvider.future);
                    },
                    onOpen: _open,
                    onJoin: _join,
                  ),
                ),
                const PmConversationsList(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _join(SocialGroup group) async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await ref.read(fenglingApiProvider).socialGroupJoin(group.id);
      ref.invalidate(socialGroupsProvider);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '加入失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _open(SocialGroup group) async {
    await prism.BaseNavigator.push(
      context,
      GroupChatPage(group: group),
    );
    if (!mounted) return;
    // 退出后列表未读数归零：进群时已 social_read，回来再拉一次群列表。
    ref.invalidate(socialGroupsProvider);
  }
}

class _GroupsBody extends StatelessWidget {
  const _GroupsBody({
    required this.groups,
    required this.onRefresh,
    required this.onOpen,
    required this.onJoin,
  });

  final List<SocialGroup> groups;
  final Future<void> Function() onRefresh;
  final void Function(SocialGroup group) onOpen;
  final void Function(SocialGroup group) onJoin;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return ScrollGlassWatcher(
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: onRefresh),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '群聊',
                      style: prism.AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                  ),
                  if (groups.isNotEmpty)
                    Text(
                      '${groups.length} 个群',
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          if (groups.isEmpty)
            const SliverToBoxAdapter(
              child: SizedBox(
                height: 320,
                child: EmptyState(
                  label: '还没有群组',
                  description: '管理员创建群组后会出现在这里，下拉可以刷新。',
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: StaggerList(
                  children: [
                    for (final group in groups)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppSpacing.card,
                        ),
                        child: _GroupRow(
                          group: group,
                          onTap: () => onOpen(group),
                          onJoin: () => onJoin(group),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 128)),
        ],
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.onTap,
    required this.onJoin,
  });

  final SocialGroup group;
  final VoidCallback onTap;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final last = group.lastMessage;
    final preview = last == null
        ? (group.description.isEmpty ? '还没有消息' : group.description)
        : '${last.nickname}：${last.summary}';
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: ContentListRow(
        minHeight: 72,
        leading: SizedBox.square(
          dimension: 48,
          child: FadeInImageBox(
            url: group.icon,
            radius: AppRadii.md,
            fallback: _GroupAvatarFallback(group: group),
          ),
        ),
        title: group.name,
        subtitle: preview,
        badge: group.joined && group.atMe == 1 ? '@我' : null,
        showChevron: false,
        trailing: _GroupTrailing(group: group, onJoin: onJoin),
      ),
    );
  }
}

class _GroupTrailing extends StatelessWidget {
  const _GroupTrailing({required this.group, required this.onJoin});

  final SocialGroup group;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (!group.joined) {
      return prism.TonalButton(
        label: '加入',
        size: prism.TonalButtonSize.compact,
        onPressed: onJoin,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatGroupTime(group.lastTime),
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xxs),
        if (group.unread > 0)
          UnreadBadge(count: group.unread)
        else
          const SizedBox(height: 18),
      ],
    );
  }
}

class _GroupAvatarFallback extends StatelessWidget {
  const _GroupAvatarFallback({required this.group});

  final SocialGroup group;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = group.name.trim().isEmpty
        ? '群'
        : group.name.trim().substring(0, 1);
    return Container(
      alignment: Alignment.center,
      color: scheme.primary.withValues(alpha: 0.14),
      child: Text(
        initial,
        style: prism.AppTextStyle.headline
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

class _GroupsSkeleton extends StatelessWidget {
  const _GroupsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.page,
      ),
      children: [
        for (var i = 0; i < 6; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(
              children: [
                const prism.SkeletonPill(width: 48, height: 48),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const prism.SkeletonText(width: 120),
                      const SizedBox(height: AppSpacing.xs),
                      const prism.SkeletonText(width: 200),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
