import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show GlyphIcon, Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/app_dock.dart';
import '../design/components/content_list_row.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../design/components/unread_badge.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/group_list_rules.dart';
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

  /// 置顶只在本机生效：服务端 `social_group_public` 没有置顶字段（免打扰有）。
  Set<int> _pinned = {};

  @override
  void initState() {
    super.initState();
    _loadPins();
  }

  String get _pinKey =>
      'group_pins_${ref.read(authSessionProvider).user?.id ?? 0}';

  Future<void> _loadPins() async {
    final raw =
        ref.read(sharedPreferencesProvider).getStringList(_pinKey) ??
        const <String>[];
    final pins = raw.map(int.tryParse).whereType<int>().toSet();
    if (!mounted) return;
    setState(() => _pinned = pins);
  }

  Future<void> _togglePin(int groupId) async {
    final next = {..._pinned};
    if (!next.remove(groupId)) next.add(groupId);
    setState(() => _pinned = next);
    await ref.read(sharedPreferencesProvider).setStringList(_pinKey, [
      for (final id in next) '$id',
    ]);
  }

  Future<void> _setMuted(SocialGroup group, bool muted) async {
    try {
      await ref
          .read(fenglingApiProvider)
          .socialMuteSet(groupId: group.id, muted: muted);
      if (!mounted) return;
      ref.invalidate(socialGroupsProvider);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '设置失败', message: messageOf(error));
    }
  }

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
                onChanged: (value) async {
                  if (value == 1 && !ref.read(authSessionProvider).isSignedIn) {
                    final ok = await requireSignIn(
                      context,
                      ref,
                      action: '使用私聊',
                    );
                    if (!ok) return;
                    if (!mounted) return;
                  }
                  setState(() => _tab = value);
                },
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
                    groups: _pinnedFirst(list),
                    pinned: _pinned,
                    onRefresh: () async {
                      ref.invalidate(socialGroupsProvider);
                      await ref.read(socialGroupsProvider.future);
                    },
                    onOpen: _open,
                    onJoin: _join,
                    onTogglePin: _togglePin,
                    onToggleMute: (group) => _setMuted(group, group.muted != 1),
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

  /// 置顶在前；两组内部都保持服务端顺序（sort_order / 最后消息时间）。
  List<SocialGroup> _pinnedFirst(List<SocialGroup> list) => [
    ...list.where((group) => _pinned.contains(group.id)),
    ...list.where((group) => !_pinned.contains(group.id)),
  ];

  Future<void> _join(SocialGroup group) async {
    if (!ref.read(authSessionProvider).isSignedIn) {
      final ok = await requireSignIn(context, ref, action: '加入群聊');
      if (!ok) return;
      if (!mounted) return;
    }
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
    // 群消息接口要登录（游客只能看公开的群列表）。
    if (!ref.read(authSessionProvider).isSignedIn) {
      final ok = await requireSignIn(context, ref, action: '查看群消息和发言');
      if (!ok) return;
      if (!mounted) return;
    }
    await prism.BaseNavigator.push(context, GroupChatPage(group: group));
    if (!mounted) return;
    // 资料页可能改过置顶；回到列表时重新读本机 prefs。
    await _loadPins();
    if (!mounted) return;
    // 退出后列表未读数归零：进群时已 social_read，回来再拉一次群列表。
    ref.invalidate(socialGroupsProvider);
  }
}

class _GroupsBody extends StatelessWidget {
  const _GroupsBody({
    required this.groups,
    required this.pinned,
    required this.onRefresh,
    required this.onOpen,
    required this.onJoin,
    required this.onTogglePin,
    required this.onToggleMute,
  });

  final List<SocialGroup> groups;
  final Set<int> pinned;
  final Future<void> Function() onRefresh;
  final void Function(SocialGroup group) onOpen;
  final void Function(SocialGroup group) onJoin;
  final void Function(int groupId) onTogglePin;
  final void Function(SocialGroup group) onToggleMute;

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
                        padding: const EdgeInsets.only(bottom: AppSpacing.card),
                        child: _GroupRow(
                          group: group,
                          pinned: pinned.contains(group.id),
                          onTap: () => onOpen(group),
                          onJoin: () => onJoin(group),
                          onTogglePin: () => onTogglePin(group.id),
                          onToggleMute: () => onToggleMute(group),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: AppDock.insetOf(context))),
        ],
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.pinned,
    required this.onTap,
    required this.onJoin,
    required this.onTogglePin,
    required this.onToggleMute,
  });

  final SocialGroup group;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onJoin;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final last = group.lastMessage;
    final preview = last == null
        ? (group.description.isEmpty ? '还没有消息' : group.description)
        : last.summary.isEmpty
        ? '${last.nickname}：[消息]'
        : '${last.nickname}：${last.summary}';
    final card = AppCard(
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
        showChevron: false,
        trailing: _GroupTrailing(group: group, pinned: pinned, onJoin: onJoin),
      ),
    );
    if (!group.joined) return card;
    // 左滑免打扰 / 置顶，参照微信会话列表；未加入的群没有这两个操作。
    return _SwipeRow(
      actions: [
        _SwipeAction(
          label: group.muted == 1 ? '取消免打扰' : '免打扰',
          icon: (color) => Icon(
            group.muted == 1 ? CupertinoIcons.bell : CupertinoIcons.bell_slash,
            size: 18,
            color: color,
          ),
          tone: _SwipeTone.neutral,
          onTap: onToggleMute,
        ),
        _SwipeAction(
          label: pinned ? '取消置顶' : '置顶',
          icon: (color) => GlyphIcon(Glyphs.pin, size: 18, color: color),
          tone: _SwipeTone.primary,
          onTap: onTogglePin,
        ),
      ],
      child: card,
    );
  }
}

/// 右侧尾随：时间 / @我 / 未读徽标（免打扰只显示圆点）/ 置顶小图钉。
class _GroupTrailing extends StatelessWidget {
  const _GroupTrailing({
    required this.group,
    required this.pinned,
    required this.onJoin,
  });

  final SocialGroup group;
  final bool pinned;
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
    final muted = group.muted == 1;
    final atMe = group.atMe == 1 || group.atAll == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatSessionTime(group.lastTime),
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xxs,
          children: [
            if (pinned)
              GlyphIcon(
                Glyphs.pin,
                size: 12,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            if (atMe) const _AtMeMark(),
            if (group.unread > 0)
              muted ? const _UnreadDot() : UnreadBadge(count: group.unread)
            else
              const SizedBox(height: 18),
          ],
        ),
      ],
    );
  }
}

/// 「@我」小标记：不占数徽标的位置，独立一眼看出被点名。
class _AtMeMark extends StatelessWidget {
  const _AtMeMark();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        '@我',
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

/// 免打扰群的未读：只给一个圆点，不抢注意力。
class _UnreadDot extends StatelessWidget {
  const _UnreadDot();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _GroupAvatarFallback extends StatelessWidget {
  const _GroupAvatarFallback({required this.group});

  final SocialGroup group;

  @override
  Widget build(BuildContext context) {
    final brightness = prism.Theme.of(context).brightness;
    return Container(
      alignment: Alignment.center,
      color: groupAvatarColor(group.name, brightness),
      child: Text(
        groupInitial(group.name),
        style: prism.AppTextStyle.headline
            .of(context, emphasized: true)
            .copyWith(color: groupAvatarTextColor(group.name, brightness)),
      ),
    );
  }
}

enum _SwipeTone { neutral, primary }

class _SwipeAction {
  const _SwipeAction({
    required this.label,
    required this.onTap,
    required this.tone,
    required this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final _SwipeTone tone;

  /// 按钮图标按前景色绘制（色调由 [tone] 决定）。
  final Widget Function(Color color) icon;
}

/// 会话行左滑露出操作按钮；点按钮或点行其他位置收起。
class _SwipeRow extends StatefulWidget {
  const _SwipeRow({required this.child, required this.actions});

  final Widget child;
  final List<_SwipeAction> actions;

  @override
  State<_SwipeRow> createState() => _SwipeRowState();
}

class _SwipeRowState extends State<_SwipeRow> {
  static const double _actionWidth = 76;

  double _dx = 0;
  bool _dragging = false;

  double get _openX => -_actionWidth * widget.actions.length;

  void _close() {
    if (_dx == 0) return;
    setState(() => _dx = 0);
  }

  void _drag(double delta) {
    final next = (_dx + delta).clamp(_openX, 0.0).toDouble();
    setState(() {
      _dragging = true;
      _dx = next;
    });
  }

  void _settle() {
    setState(() {
      _dragging = false;
      _dx = _dx <= _openX / 2 ? _openX : 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppRadii.circular(AppRadii.card),
      child: Stack(
        children: [
          // 玻璃卡片是半透明的：收起时不能把操作按钮垫在下面，否则会透出来。
          if (_dx != 0)
            Positioned.fill(
              child: Row(
                children: [
                  const Spacer(),
                  for (final action in widget.actions)
                    _SwipeButton(
                      action: action,
                      width: _actionWidth,
                      onDone: _close,
                    ),
                ],
              ),
            ),
          GestureDetector(
            onHorizontalDragUpdate: (details) => _drag(details.delta.dx),
            onHorizontalDragEnd: (_) => _settle(),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: _dx),
              duration: _dragging ? Duration.zero : AppMotion.press,
              curve: AppMotion.fade,
              builder: (context, value, child) =>
                  Transform.translate(offset: Offset(value, 0), child: child),
              // 左滑是水平位移，不是滚动：别让卡片继续走「滚动中玻璃降级」，
              // 拖动时直接按纯色画，避免背景糊斑和下层按钮透出来。
              child: ScrollGlassScope(
                scrolling: _dx != 0,
                child: widget.child,
              ),
            ),
          ),
          if (_dx != 0)
            // 只盖住卡片本身；右侧露出的操作按钮要能点到，不能被这层挡住。
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              right: -_dx,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                onHorizontalDragUpdate: (details) => _drag(details.delta.dx),
                onHorizontalDragEnd: (_) => _settle(),
              ),
            ),
        ],
      ),
    );
  }
}

class _SwipeButton extends StatelessWidget {
  const _SwipeButton({
    required this.action,
    required this.width,
    required this.onDone,
  });

  final _SwipeAction action;
  final double width;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final primary = action.tone == _SwipeTone.primary;
    final background = primary
        ? scheme.primaryContainer
        : scheme.secondaryContainer;
    final foreground = primary
        ? scheme.onPrimaryContainer
        : scheme.onSecondaryContainer;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        action.onTap();
        onDone();
      },
      child: Container(
        width: width,
        alignment: Alignment.center,
        color: background,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            action.icon(foreground),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              action.label,
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption2
                  .of(context, emphasized: true)
                  .copyWith(color: foreground),
            ),
          ],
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
