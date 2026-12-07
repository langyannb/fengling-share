import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../models/social.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'group_chat_page.dart';
import 'page_bar.dart';

/// 「群组」tab：群列表（最后一条摘要、时间、未读数），下拉刷新，点进消息流。
class GroupsPage extends ConsumerStatefulWidget {
  const GroupsPage({super.key});

  @override
  ConsumerState<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends ConsumerState<GroupsPage> {
  bool _joining = false;

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(socialGroupsProvider);
    return PageBody(
      child: groups.when(
        loading: () => const _GroupsSkeleton(),
        error: (error, _) => BrowseErrorView(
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
    return CustomScrollView(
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
              child: BrowseEmptyView(
                label: '还没有群组',
                description: '管理员创建群组后会出现在这里，下拉可以刷新。',
              ),
            ),
          )
        else
          SliverList.separated(
            itemCount: groups.length,
            separatorBuilder: (context, _) => const SizedBox(
              height: AppSpacing.xs,
            ),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.page,
                right: AppSpacing.page,
              ),
              child: _GroupRow(
                group: groups[index],
                onTap: () => onOpen(groups[index]),
                onJoin: () => onJoin(groups[index]),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 128)),
      ],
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
    final scheme = prism.Theme.of(context).colorScheme;
    final last = group.lastMessage;
    final preview = last == null
        ? (group.description.isEmpty ? '还没有消息' : group.description)
        : '${last.nickname}：${last.summary}';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: AppRadii.circular(AppRadii.md),
        ),
        child: Row(
          children: [
            _GroupAvatar(group: group),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.callout
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onSurface),
                        ),
                      ),
                      if (group.joined && group.atMe == 1) ...[
                        const SizedBox(width: AppSpacing.xxs),
                        const prism.Chip(label: '@我'),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!group.joined)
                  prism.TonalButton(
                    label: '加入',
                    size: prism.TonalButtonSize.compact,
                    onPressed: onJoin,
                  )
                else ...[
                  Text(
                    formatGroupTime(group.lastTime),
                    style: prism.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  if (group.unread > 0)
                    _UnreadBadge(count: group.unread)
                  else
                    const SizedBox(height: 18),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupAvatar extends StatelessWidget {
  const _GroupAvatar({required this.group});

  final SocialGroup group;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = group.name.trim().isEmpty
        ? '群'
        : group.name.trim().substring(0, 1);
    return RemoteImage(
      url: group.icon,
      width: 48,
      height: 48,
      radius: AppRadii.md,
      fallback: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        color: scheme.primary.withValues(alpha: 0.14),
        child: Text(
          initial,
          style: prism.AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: scheme.primary),
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: prism.AppTextStyle.caption2.of(context, emphasized: true).copyWith(
              color: scheme.onError,
            ),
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
