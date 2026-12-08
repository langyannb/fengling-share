import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../design/components/app_card.dart';
import '../design/components/app_dock.dart';
import '../design/components/content_list_row.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../design/components/unread_badge.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../models/pm.dart';
import '../models/social.dart' show formatGroupTime;
import '../social/pm_conversations_controller.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'pm_chat_page.dart';

/// 「群组」tab 里「私聊」分段的内容：会话列表 + 下拉刷新 + 翻页。
///
/// 嵌在 [GroupsPage] 的 `PageBody` 里，所以自己不再包一层 PageBody。
class PmConversationsList extends ConsumerWidget {
  const PmConversationsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(authSessionProvider).isSignedIn) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.md,
          AppSpacing.page,
          AppSpacing.page,
        ),
        child: SignInHint(
          message: '私聊需要登录：登录后才能看会话和发消息。',
          action: '使用私聊',
        ),
      );
    }
    final controller = ref.watch(pmConversationsProvider);
    if (controller.loading && controller.items.isEmpty) {
      return const _PmSkeleton();
    }
    if (controller.loadError != null && controller.items.isEmpty) {
      return ErrorState(
        message: controller.loadError!,
        onRetry: controller.refresh,
      );
    }
    final items = controller.items;
    return ScrollGlassWatcher(
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical &&
              notification.metrics.extentAfter < 240) {
            controller.loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            CupertinoSliverRefreshControl(onRefresh: controller.refresh),
            if (items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(label: '还没有私聊', description: '收到的私信会出现在这里。'),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.sm,
                    AppSpacing.page,
                    0,
                  ),
                  child: StaggerList(
                    children: [
                      for (final conversation in items)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.card,
                          ),
                          child: _PmConversationRow(
                            conversation: conversation,
                            onTap: () => _open(context, ref, conversation),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(child: _footer(context, controller)),
            SliverToBoxAdapter(
              child: SizedBox(height: AppDock.insetOf(context)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, PmConversationsController controller) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (controller.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: prism.SkeletonText(width: 80)),
      );
    }
    if (controller.moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(
          child: prism.TonalButton(
            label: '加载更多失败，点此重试',
            onPressed: controller.loadMore,
          ),
        ),
      );
    }
    if (!controller.hasMore && controller.items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(
          child: Text(
            '没有更多会话了',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    PmConversation conversation,
  ) async {
    await prism.BaseNavigator.push(
      context,
      PmChatPage(convId: conversation.convId, peer: conversation.peer),
    );
    if (!context.mounted) return;
    final controller = ref.read(pmConversationsProvider);
    // 进会话已 pm_read，返回时本地先清未读，再拉一次服务端确认。
    controller.applyRead(conversation.convId);
    await controller.refresh();
  }
}

class _PmConversationRow extends StatelessWidget {
  const _PmConversationRow({required this.conversation, required this.onTap});

  final PmConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final peer = conversation.peer;
    final summary = conversation.last?.summary ?? '';
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: ContentListRow(
        minHeight: 72,
        leading: SizedBox.square(
          dimension: 48,
          child: FadeInImageBox(
            url: peer.avatar,
            radius: 24,
            fallback: _PeerAvatarFallback(peer: peer),
          ),
        ),
        title: peer.displayName,
        subtitle: summary.isEmpty ? '还没有消息' : summary,
        showChevron: false,
        trailing: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatGroupTime(conversation.lastTime),
              style: prism.AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.xxs),
            if (conversation.unread > 0)
              UnreadBadge(count: conversation.unread)
            else
              const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }
}

class _PeerAvatarFallback extends StatelessWidget {
  const _PeerAvatarFallback({required this.peer});

  final PmPeer peer;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.center,
      color: scheme.primary.withValues(alpha: 0.14),
      child: Text(
        peer.initial,
        style: prism.AppTextStyle.headline
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

class _PmSkeleton extends StatelessWidget {
  const _PmSkeleton();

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
