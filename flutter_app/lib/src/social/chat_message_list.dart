import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/dialogs.dart';
import '../design/components/states.dart';
import '../models/social.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'chat_bubble.dart';
import 'chat_store.dart';
import 'chat_timeline.dart';

/// 群聊 / 私聊共用的消息流：反向列表、日期与未读分隔、上滑补更早、
/// 引用跳转高亮、回到底部按钮、空态。
///
/// 页面只管拿数据与回调（发送、撤回、菜单），滚动与分界线的状态都在这里，
/// 两个聊天页不会各写一份。
class ChatMessageList extends StatefulWidget {
  const ChatMessageList({
    super.key,
    required this.chat,
    required this.store,
    required this.myId,
    required this.onLoadOlder,
    required this.loadingOlder,
    required this.olderError,
    required this.hasMoreBefore,
    required this.onRetry,
    required this.onRecall,
    required this.onImage,
    required this.onVideo,
    this.unreadBaseline = 0,
    this.menuBuilder,
    this.onReply,
    this.emptyLabel = '还没有消息',
    this.emptyDescription = '发第一条消息打个招呼吧。',
  });

  /// 聊天控制器（[ChangeNotifier]）：有新消息时重算「N 条新消息」。
  final Listenable chat;
  final ChatStore store;
  final int myId;

  final VoidCallback onLoadOlder;
  final bool loadingOlder;
  final String? olderError;
  final bool hasMoreBefore;

  final void Function(ChatEntry entry) onRetry;
  final void Function(ChatEntry entry) onRecall;
  final void Function(String url) onImage;
  final void Function(String url) onVideo;

  /// 进会话前的未读数：用来插「以下是新消息」分界线。
  final int unreadBaseline;

  /// 长按菜单项；null 时退回「长按自己的消息撤回」。
  final List<prism.PopupMenuItem> Function(BuildContext context, ChatEntry entry)?
  menuBuilder;

  /// 向右拖动消息时引用它；null 就没有这个手势。
  final void Function(SocialMessage message)? onReply;

  final String emptyLabel;
  final String emptyDescription;

  @override
  State<ChatMessageList> createState() => ChatMessageListState();
}

class ChatMessageListState extends State<ChatMessageList> {
  final _scroll = ScrollController();

  /// 每行按消息 id 记一个 key，引用跳转时用它定位。
  final Map<int, GlobalKey> _rowKeys = {};
  int? _highlightId;
  Timer? _highlightTimer;

  /// 未读分界落在哪条消息上；只算一次。
  int? _unreadAnchorId;

  /// 不在底部时到达的新消息数（回到底部按钮上的计数）。
  int _lastMaxId = 0;
  int _hiddenNew = 0;
  bool _atBottom = true;

  @override
  void initState() {
    super.initState();
    _lastMaxId = widget.store.maxId;
    _resolveUnreadAnchor();
    widget.chat.addListener(_onChatChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ChatMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chat != widget.chat) {
      oldWidget.chat.removeListener(_onChatChanged);
      widget.chat.addListener(_onChatChanged);
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    widget.chat.removeListener(_onChatChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 首屏加载完只算一次分界线：进会话前有未读才插。
  void _resolveUnreadAnchor() {
    final entries = widget.store.entries;
    final index = unreadDividerIndex(
      entries,
      widget.unreadBaseline,
      myId: widget.myId,
    );
    if (index != null) _unreadAnchorId = entries[index].id;
  }

  /// 反向列表：0 是最新，maxScrollExtent 是最早。贴到顶时补更早一页。
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent - 240) {
      widget.onLoadOlder();
    }
    final atBottom = position.pixels <= 24;
    if (atBottom == _atBottom) return;
    setState(() {
      _atBottom = atBottom;
      if (atBottom) _hiddenNew = 0;
    });
  }

  /// 有新消息落进列表：用户不在底部时累计计数，用于「N 条新消息」。
  void _onChatChanged() {
    final maxId = widget.store.maxId;
    if (maxId <= _lastMaxId) return;
    final previous = _lastMaxId;
    _lastMaxId = maxId;
    if (previous == 0 || _atBottom) return;
    final fresh = countNewMessages(
      widget.store.messages,
      previous,
      myId: widget.myId,
    );
    if (fresh > 0) setState(() => _hiddenNew += fresh);
  }

  /// 点引用块 / 从群信息页选「跳到原消息」：定位并短暂高亮。
  Future<void> jumpToMessage(int messageId) async {
    if (!mounted) return;
    final entries = widget.store.entries;
    final index = quoteJumpIndex(entries, messageId);
    if (index == null) {
      await showMessage(
        context,
        title: '找不到原消息',
        message: '它可能已经被撤回，或者在更早、还没加载的记录里。',
      );
      return;
    }
    setState(() => _highlightId = messageId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _highlightId = null);
    });
    final built = _rowKeys[messageId]?.currentContext;
    if (built != null) {
      await Scrollable.ensureVisible(
        built,
        duration: AppMotion.exit,
        curve: AppMotion.settle,
        alignment: 0.4,
      );
      return;
    }
    // 目标行还没构建（懒加载）：按平均行高跳到大致位置，再等一帧微调。
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final max = position.maxScrollExtent;
    final average = entries.isEmpty
        ? 64.0
        : (max / entries.length).clamp(40.0, 160.0).toDouble();
    final target = (max - (index + 1) * average).clamp(0.0, max).toDouble();
    _scroll.jumpTo(target);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final landed = _rowKeys[messageId]?.currentContext;
    if (landed != null && landed.mounted) {
      await Scrollable.ensureVisible(
        landed,
        duration: AppMotion.exit,
        curve: AppMotion.settle,
        alignment: 0.4,
      );
    }
  }

  Future<void> _scrollToBottom() async {
    if (!_scroll.hasClients) return;
    setState(() => _hiddenNew = 0);
    await _scroll.animateTo(
      0,
      duration: AppMotion.release,
      curve: AppMotion.settle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.store.entries;
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 96),
          child: EmptyState(
            label: widget.emptyLabel,
            description: widget.emptyDescription,
          ),
        ),
      );
    }
    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          reverse: true,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.sm,
          ),
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index == entries.length) {
              return ChatOlderLoader(
                loading: widget.loadingOlder,
                error: widget.olderError,
                hasMore: widget.hasMoreBefore,
                onRetry: widget.onLoadOlder,
              );
            }
            final position = entries.length - 1 - index;
            final entry = entries[position];
            final previous = position > 0 ? entries[position - 1] : null;
            final time = chatEntryTime(entry);
            final dayChanged = chatNeedsDayDivider(
              time,
              previous == null ? null : chatEntryTime(previous),
            );
            return ChatMessageRow(
              key: entry.id > 0
                  ? _rowKeys.putIfAbsent(entry.id, GlobalKey.new)
                  : null,
              entry: entry,
              myId: widget.myId,
              dayLabel: dayChanged && time != null
                  ? chatDayLabel(time)
                  : null,
              showUnreadDivider:
                  _unreadAnchorId != null && entry.id == _unreadAnchorId,
              highlighted: entry.id != 0 && entry.id == _highlightId,
              showTime: chatNeedsTime(entry, previous),
              menuBuilder: widget.menuBuilder == null
                  ? null
                  : (_) => widget.menuBuilder!(context, entry),
              onQuoteTap: jumpToMessage,
              onReply: entry.message == null || widget.onReply == null
                  ? null
                  : () => widget.onReply!(entry.message!),
              onRetry: () => widget.onRetry(entry),
              onRecall: () => widget.onRecall(entry),
              onImage: widget.onImage,
              onVideo: widget.onVideo,
            );
          },
        ),
        if (!_atBottom)
          Positioned(
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: _JumpToBottomButton(
              count: _hiddenNew,
              onTap: _scrollToBottom,
            ),
          ),
      ],
    );
  }
}

/// 离开底部时右下角的回到底部按钮；有新消息时显示「N 条新消息」。
class _JumpToBottomButton extends StatelessWidget {
  const _JumpToBottomButton({required this.count, required this.onTap});

  final int count;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final label = count > 99 ? '99+ 条新消息' : '$count 条新消息';
    return GestureDetector(
      onTap: () => onTap(),
      // 浮在消息之上：玻璃；画质关掉时 GlassSurface 自己退成实心圆片。
      child: Container(
        height: 40,
        constraints: const BoxConstraints(minWidth: 40),
        child: GlassSurface(
          layer: AppGlassLayer.glass,
          radius: AppRadii.pill,
          padding: EdgeInsets.symmetric(
            horizontal: count > 0 ? AppSpacing.sm : 0,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlyphIcon(Glyphs.chevronDown, size: 18, color: scheme.onSurface),
              if (count > 0) ...[
                const SizedBox(width: AppSpacing.xxs),
                Text(
                  label,
                  style: prism.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 首屏骨架：交替左右的气泡占位。
class ChatListSkeleton extends StatelessWidget {
  const ChatListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: [
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              mainAxisAlignment: i.isEven
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.end,
              children: [
                const prism.SkeletonPill(width: 32, height: 32),
                const SizedBox(width: AppSpacing.xs),
                prism.SkeletonPill(width: 80.0 + (i % 3) * 40, height: 40),
              ],
            ),
          ),
      ],
    );
  }
}
