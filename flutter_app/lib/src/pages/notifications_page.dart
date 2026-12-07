import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSliverRefreshControl;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show messageOf, showMessage;
import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../models/notification.dart';
import '../models/pm.dart';
import '../models/social.dart' show formatGroupTime;
import '../social/notification_controller.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'group_chat_page.dart';
import 'lottery_page.dart';
import 'keepalive_guide.dart';
import 'page_bar.dart';
import 'pm_chat_page.dart';
import 'web_page.dart';

/// 通知中心：系统/群聊/私聊/抽奖通知，分页、已读、左滑删除、抽奖卡密复制。
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final Set<int> _copied = {};

  Future<void> _markAll(NotificationsController controller) async {
    if (controller.unread <= 0) return;
    final ok = await controller.markAllRead();
    if (!ok && mounted) {
      await showMessage(context, title: '操作失败', message: '全部已读失败，请稍后重试');
    }
  }

  Future<void> _copy(
    NotificationsController controller,
    AppNotification item,
  ) async {
    final code = item.lotteryCode;
    if (code.isEmpty) {
      await showMessage(context, title: '没有卡密', message: '这条通知里没有可复制的卡密。');
      return;
    }
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _copied.add(item.id));
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(notificationsProvider);
    return prism.PrismScaffold(
      bar: PageBar(
        title: '通知',
        leading: PageBar.back(context),
        actions: [
          prism.TextButton(
            onPressed: controller.unread > 0
                ? () => _markAll(controller)
                : null,
            child: const Text('全部已读'),
          ),
        ],
      ),
      body: PageBody(child: _body(context, controller)),
    );
  }

  Widget _body(BuildContext context, NotificationsController controller) {
    if (controller.loading && controller.items.isEmpty) {
      return const _NotificationSkeleton();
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
            const SliverToBoxAdapter(child: KeepAliveBanner()),
            CupertinoSliverRefreshControl(onRefresh: controller.refresh),
            if (items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  label: '还没有通知',
                  description: '系统消息、群聊提醒和中奖通知会出现在这里。',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.sm,
                  AppSpacing.page,
                  0,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index >= items.length) return null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.card),
                      child: _dismissible(context, controller, items[index]),
                    );
                  }, childCount: items.length),
                ),
              ),
            SliverToBoxAdapter(child: _footer(context, controller)),
            const SliverToBoxAdapter(child: SizedBox(height: 128)),
          ],
        ),
      ),
    );
  }

  Widget _dismissible(
    BuildContext context,
    NotificationsController controller,
    AppNotification item,
  ) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('notification-${item.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        final ok = await controller.delete(item.id);
        if (!ok && context.mounted) {
          await showMessage(context, title: '删除失败', message: '请稍后重试。');
        }
        return ok;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.lg),
        decoration: BoxDecoration(
          color: scheme.error,
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Icon(CupertinoIcons.delete, color: scheme.onError),
      ),
      child: _NotificationCard(
        item: item,
        copied: _copied.contains(item.id),
        onTap: () => _open(item),
        onCopy: () => _copy(controller, item),
      ),
    );
  }

  Widget _footer(BuildContext context, NotificationsController controller) {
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
            '没有更多通知了',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// 先标已读，再按类型/深链跳转；跳不了的类型只标已读。
  Future<void> _open(AppNotification item) async {
    await ref.read(notificationsProvider).markRead(item.id);
    if (!mounted) return;
    final link = item.link;
    if (item.type == 'lottery') {
      await prism.BaseNavigator.push(context, const LotteryPage());
      return;
    }
    if (link.startsWith('msg:') ||
        link.startsWith('notice:') ||
        link.startsWith('group:')) {
      final gid = _groupLinkId(link);
      if (gid > 0) await _openGroup(gid);
      return;
    }
    if (link.startsWith('pm:')) {
      final cid = _pmLinkConvId(link);
      if (cid > 0) await _openPm(cid);
      return;
    }
    if (link.startsWith('http')) {
      await prism.BaseNavigator.push(
        context,
        WebPage(url: link, title: item.title),
      );
    }
  }

  Future<void> _openGroup(int groupId) async {
    try {
      final group = await ref.read(fenglingApiProvider).socialGroup(groupId);
      if (!mounted) return;
      await prism.BaseNavigator.push(context, GroupChatPage(group: group));
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '打不开群聊', message: messageOf(error));
    }
  }

  Future<void> _openPm(int convId) async {
    try {
      PmPeer? peer;
      for (final conversation in ref.read(pmConversationsProvider).items) {
        if (conversation.convId == convId) {
          peer = conversation.peer;
          break;
        }
      }
      peer ??=
          (await ref
                  .read(fenglingApiProvider)
                  .pmMessages(convId: convId, limit: 1))
              .other;
      if (!mounted) return;
      if (peer == null) {
        await showMessage(context, title: '打不开私聊', message: '会话不存在或已失效。');
        return;
      }
      await prism.BaseNavigator.push(
        context,
        PmChatPage(convId: convId, peer: peer),
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '打不开私聊', message: messageOf(error));
    }
  }
}

int _groupLinkId(String link) {
  final rest = link.startsWith('msg:')
      ? link.substring(4)
      : link.startsWith('notice:')
      ? link.substring(7)
      : link.substring(6);
  return int.tryParse(rest.split(':').first.trim()) ?? 0;
}

int _pmLinkConvId(String link) {
  final rest = link.substring(3);
  return int.tryParse(rest.split(':').first) ?? 0;
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.item,
    required this.copied,
    required this.onTap,
    required this.onCopy,
  });

  final AppNotification item;
  final bool copied;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final code = item.type == 'lottery' ? item.lotteryCode : '';
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ContentListRow(
            minHeight: 76,
            leading: _TypeIcon(type: item.type),
            title: item.title.isEmpty ? '通知' : item.title,
            subtitle: item.content,
            subtitleMaxLines: 3,
            showChevron: false,
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatGroupTime(item.createdAt),
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.xxs),
                _ReadDot(unread: !item.isRead),
              ],
            ),
          ),
          if (code.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: scheme.onSurface,
                            fontFamily: 'monospace',
                          ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  prism.TonalButton(
                    label: copied ? '已复制' : '复制卡密',
                    size: prism.TonalButtonSize.compact,
                    onPressed: onCopy,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ReadDot extends StatelessWidget {
  const _ReadDot({required this.unread});

  final bool unread;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: unread ? scheme.error : const Color(0x00000000),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _TypeIcon extends StatelessWidget {
  const _TypeIcon({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final (icon, color) = switch (type) {
      'admin' => (CupertinoIcons.person_badge_plus, scheme.error),
      'social' => (CupertinoIcons.bubble_left, scheme.primary),
      'pm' => (CupertinoIcons.envelope, scheme.tertiary),
      'lottery' => (CupertinoIcons.gift, scheme.secondary),
      _ => (CupertinoIcons.bell, scheme.primary),
    };
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

class _NotificationSkeleton extends StatelessWidget {
  const _NotificationSkeleton();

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
            padding: const EdgeInsets.only(bottom: AppSpacing.card),
            child: Row(
              children: [
                const prism.SkeletonPill(width: 40, height: 40),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const prism.SkeletonText(width: 140),
                      const SizedBox(height: AppSpacing.xs),
                      const prism.SkeletonText(width: 220),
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
