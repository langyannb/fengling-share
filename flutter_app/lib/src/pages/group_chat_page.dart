import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, TextInputAction, TextInputType;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:video_player/video_player.dart';

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../design/components/states.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_bubble.dart';
import '../social/chat_controller.dart';
import '../social/chat_store.dart';
import '../social/chat_timeline.dart';
import '../social/group_rules.dart';
import '../social/social_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'group_info_page.dart';
import 'message_banner.dart';
import 'page_bar.dart';
import 'video_player_page.dart';

/// 群消息流：反向列表定位到最新、上滑加载更早、乐观发送、撤回、图片预览。
class GroupChatPage extends ConsumerStatefulWidget {
  const GroupChatPage({super.key, required this.group});

  final SocialGroup group;

  @override
  ConsumerState<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends ConsumerState<GroupChatPage> {
  late final ChatController _chat;
  late SocialGroup _group;
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  bool _picking = false;
  bool _videoPicking = false;
  bool _joining = false;

  /// 输入框上方待引用的消息；null = 不引用。
  SocialMessage? _quote;

  /// 这条消息要 @ 到哪些成员；发送后清空。
  final Set<int> _atIds = {};

  /// 正在输入的 @ 片段（决定是否弹成员选择器）。
  ({int start, String query})? _mention;
  List<SocialGroupMember> _members = const [];
  bool _membersLoading = false;
  bool _membersLoaded = false;

  /// 引用跳转定位：每行按消息 id 记一个 key（只给服务端消息）。
  final Map<int, GlobalKey> _rowKeys = {};
  int? _highlightId;
  Timer? _highlightTimer;

  /// 进群前的未读基线：给「以下是新消息」分界线用，不用服务端游标猜。
  int _unreadBaseline = 0;
  int? _unreadAnchorId;

  /// 不在底部时到达的新消息数（回到底部按钮上的计数）。
  int _lastMaxId = 0;
  int _hiddenNew = 0;
  bool _atBottom = true;

  @override
  void initState() {
    super.initState();
    final connection = ref.read(realtimeConnectionProvider);
    final user = ref.read(authSessionProvider).user;
    _group = widget.group;
    _unreadBaseline = widget.group.unread;
    _chat = ChatController(
      api: ref.read(fenglingApiProvider),
      group: _group,
      myId: user?.id ?? 0,
      myNickname: user?.displayName ?? '我',
      myAvatar: user?.avatarUrl ?? '',
      send: connection.send,
      events: connection.events,
      states: connection.states,
      initialState: connection.state,
      onRead: () async {
        // 已读回执同时让原生撤掉这个群的通知（前台也会弹，见 MessageService）
        connection.sendRead(groupId: _group.id, lastReadId: _chat.store.maxId);
        ref.invalidate(socialGroupsProvider);
      },
    );
    _chat.addListener(_onChatChanged);
    _chat.load().whenComplete(() {
      if (mounted) _resolveUnreadAnchor();
    });
    _input.addListener(_syncMention);
    _scroll.addListener(_onScroll);
    // 前台横幅据此跳过「正在看的那条」
    ref.read(activeChatProvider.notifier).state = (
      convId: 0,
      groupId: _group.id,
    );
  }

  @override
  void dispose() {
    if (ref.read(activeChatProvider)?.groupId == _group.id) {
      ref.read(activeChatProvider.notifier).state = null;
    }
    _highlightTimer?.cancel();
    _chat.removeListener(_onChatChanged);
    _input.removeListener(_syncMention);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _inputFocus.dispose();
    _input.dispose();
    _chat.dispose();
    super.dispose();
  }

  /// 反向列表：0 是最新，maxScrollExtent 是最早。贴到顶时补更早一页。
  void _maybeLoadOlder() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent - 240) {
      _chat.loadOlder();
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _maybeLoadOlder();
    final atBottom = _scroll.position.pixels <= 24;
    if (atBottom == _atBottom) return;
    setState(() {
      _atBottom = atBottom;
      if (atBottom) _hiddenNew = 0;
    });
  }

  /// 有新消息落进列表：用户不在底部时累计计数，用于「N 条新消息」。
  void _onChatChanged() {
    final maxId = _chat.store.maxId;
    if (maxId <= _lastMaxId) return;
    final previous = _lastMaxId;
    _lastMaxId = maxId;
    if (previous == 0 || _atBottom) return;
    final fresh = countNewMessages(
      _chat.store.messages,
      previous,
      myId: _chat.myId,
    );
    if (fresh > 0) setState(() => _hiddenNew += fresh);
  }

  /// 首屏加载完只算一次分界线：进群前有未读才插。
  void _resolveUnreadAnchor() {
    if (_unreadAnchorId != null || _chat.loading) return;
    final entries = _chat.store.entries;
    final index = unreadDividerIndex(
      entries,
      _unreadBaseline,
      myId: _chat.myId,
    );
    if (index != null) {
      setState(() => _unreadAnchorId = entries[index].id);
    }
  }

  bool get _isAdmin => ref.read(authSessionProvider).user?.role == 'admin';

  void _sendText() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    final quote = _quote;
    final at = _atIds.toList();
    setState(() {
      _quote = null;
      _atIds.clear();
      _mention = null;
    });
    _chat.sendText(text, quote: quote, at: at);
    // 发送后键盘和焦点留在输入框：清空内容但不下沉。
    if (!_inputFocus.hasFocus) _inputFocus.requestFocus();
  }

  void _startQuote(SocialMessage message) {
    setState(() => _quote = message);
    _inputFocus.requestFocus();
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// 长按菜单：按消息类型与权限显示，不做「删除本地记录」（服务端没有这个语义）。
  List<prism.PopupMenuItem> _messageMenu(ChatEntry entry) {
    final message = entry.message;
    if (message == null || message.isSystem) return const [];
    final items = <prism.PopupMenuItem>[];
    if (!message.isRecalled && message.content.trim().isNotEmpty) {
      items.add(
        prism.PopupMenuItem(
          label: '复制',
          glyph: Glyphs.copy,
          onPressed: () => _copyText(message.content),
        ),
      );
    }
    if (!message.isRecalled) {
      items.add(
        prism.PopupMenuItem(label: '引用', onPressed: () => _startQuote(message)),
      );
    }
    if (!message.isRecalled && (message.userId == _chat.myId || _isAdmin)) {
      items.add(
        prism.PopupMenuItem(
          label: '撤回',
          danger: true,
          onPressed: () => _confirmRecall(message.id),
        ),
      );
    }
    return items;
  }

  /// 点引用块：定位到原消息并短暂高亮。原消息不在已加载范围时给提示。
  Future<void> _jumpToQuote(int quoteId) async {
    if (!mounted) return;
    final entries = _chat.store.entries;
    final index = quoteJumpIndex(entries, quoteId);
    if (index == null) {
      await showMessage(
        context,
        title: '找不到原消息',
        message: '它可能已经被撤回，或者在更早、还没加载的记录里。',
      );
      return;
    }
    setState(() => _highlightId = quoteId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _highlightId = null);
    });
    final built = _rowKeys[quoteId]?.currentContext;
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
    final landed = _rowKeys[quoteId]?.currentContext;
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

  /// 输入框末尾出现 `@查询词` 时弹成员选择器（只拉一次成员）。
  void _syncMention() {
    final match = mentionQueryOf(_input.text);
    if (_mention?.start == match?.start && _mention?.query == match?.query) {
      return;
    }
    setState(() => _mention = match);
    if (match != null) _ensureMembers();
  }

  Future<void> _ensureMembers() async {
    if (_membersLoaded || _membersLoading) return;
    _membersLoading = true;
    try {
      final page = await ref
          .read(fenglingApiProvider)
          .socialGroupMembers(groupId: _group.id, pageSize: 100);
      _members = page.list;
      _membersLoaded = true;
    } catch (_) {
      // 成员拉不到就不弹选择器，输入框里的 @ 照常能发。
    } finally {
      _membersLoading = false;
      if (mounted) setState(() {});
    }
  }

  void _pickMention(SocialGroupMember member) {
    final mention = _mention;
    if (mention == null) return;
    final next = insertMention(_input.text, mention.start, member.displayName);
    _input.value = TextEditingValue(
      text: next.text,
      selection: TextSelection.collapsed(offset: next.cursor),
    );
    setState(() {
      _atIds.add(member.id);
      _mention = null;
    });
    _inputFocus.requestFocus();
  }

  List<SocialGroupMember> get _mentionCandidates {
    final mention = _mention;
    if (mention == null) return const [];
    return filterMentionCandidates(
      _members,
      mention.query,
      excludeId: _chat.myId,
    );
  }

  Future<void> _openInfo() async {
    final result = await prism.BaseNavigator.push<Object?>(
      context,
      GroupInfoPage(
        group: _group,
        isAdmin: _isAdmin,
        myId: _chat.myId,
        chatMessages: _chat.store.messages,
      ),
    );
    if (!mounted) return;
    if (result is int) {
      await _jumpToQuote(result);
      return;
    }
    if (result == GroupInfoResult.left) {
      Navigator.of(context).pop();
      return;
    }
    try {
      final latest = await ref.read(fenglingApiProvider).socialGroup(_group.id);
      if (!mounted) return;
      if (_group.joined && !latest.joined) {
        Navigator.of(context).pop();
        return;
      }
      setState(() => _group = latest);
      _chat.updateGroup(latest);
    } catch (_) {
      // 群信息刷新失败不打断聊天；下次进群会重拉。
    }
  }

  Future<void> _joinGroup() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await ref.read(fenglingApiProvider).socialGroupJoin(_group.id);
      final latest = await ref.read(fenglingApiProvider).socialGroup(_group.id);
      if (!mounted) return;
      setState(() => _group = latest);
      _chat.updateGroup(latest);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '加入失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _pickImage() async {
    if (_picking || !_group.joined) return;
    _picking = true;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final quote = _quote;
      if (quote != null) setState(() => _quote = null);
      await _chat.sendImage(File(picked.path), quote: quote);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '图片发送失败', message: messageOf(error));
    } finally {
      _picking = false;
    }
  }

  Future<void> _confirmRecall(int id) async {
    final confirmed = await confirmDialog(
      context,
      title: '撤回这条消息？',
      message: '撤回后这条消息会从群里消失，5 分钟内的消息才能撤回。',
      confirmLabel: '撤回',
      destructive: true,
    );
    if (!confirmed) return;
    final error = await _chat.recall(id);
    if (error != null && mounted) {
      await showMessage(context, title: '撤回失败', message: error);
    }
  }

  Future<void> _pickVideo() async {
    if (_videoPicking || !_group.joined) return;
    _videoPicking = true;
    try {
      final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (picked == null) return;
      final file = File(picked.path);
      final quote = _quote;
      if (quote != null) setState(() => _quote = null);
      await _chat.sendVideo(
        file,
        durationSeconds: await _videoDuration(file),
        quote: quote,
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '视频发送失败', message: messageOf(error));
    } finally {
      _videoPicking = false;
    }
  }

  /// 用 video_player 读时长；读不出（0）就交给服务端兜底。
  Future<int> _videoDuration(File file) async {
    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      return controller.value.duration.inSeconds;
    } catch (_) {
      return 0;
    } finally {
      await controller.dispose();
    }
  }

  void _openImage(String url) => FullScreenImage.open(context, url);

  void _openVideo(String url) {
    if (url.isEmpty) return;
    prism.BaseNavigator.push(
      context,
      VideoPlayerPage(url: url, title: _group.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        title: _group.name,
        leading: PageBar.back(context),
        actions: [
          prism.IconButton(
            onPressed: _openInfo,
            icon: const Icon(CupertinoIcons.person_2, size: 22),
            tooltip: '群信息',
          ),
        ],
      ),
      body: PageBody(
        child: ListenableBuilder(
          listenable: _chat,
          builder: (context, _) => _body(context),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_chat.loading && !_chat.hasMessages) {
      return const _ChatSkeleton();
    }
    if (_chat.loadError != null && !_chat.hasMessages) {
      return ErrorState(message: _chat.loadError!, onRetry: _chat.load);
    }
    return Column(
      children: [
        if (_chat.showOfflineBanner)
          ChatOfflineBanner(text: _chat.connectionText),
        if (_group.notice.trim().isNotEmpty)
          _NoticeBar(notice: _group.notice, onTap: () => _showNotice(context)),
        Expanded(child: _messageList(context)),
        _composer(context),
      ],
    );
  }

  Widget _messageList(BuildContext context) {
    final entries = _chat.store.entries;
    if (entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.only(bottom: 96),
          child: EmptyState(
            label: '还没有消息',
            description: '发第一条，或者下拉聊天看看群里聊了什么。',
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
            if (index == entries.length) return _olderLoader(context);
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
              myId: _chat.myId,
              dayLabel: dayChanged && time != null
                  ? chatDayLabel(time)
                  : null,
              showUnreadDivider:
                  _unreadAnchorId != null && entry.id == _unreadAnchorId,
              highlighted: entry.id != 0 && entry.id == _highlightId,
              showTime: chatNeedsTime(entry, previous),
              menuBuilder: (_) => _messageMenu(entry),
              onQuoteTap: _jumpToQuote,
              onReply: entry.message == null
                  ? null
                  : () => _startQuote(entry.message!),
              onRetry: () => _chat.retry(entry.clientMsgId),
              onRecall: () => _confirmRecall(entry.id),
              onImage: _openImage,
              onVideo: _openVideo,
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

  Widget _olderLoader(BuildContext context) => ChatOlderLoader(
    loading: _chat.loadingOlder,
    error: _chat.olderError,
    hasMore: _chat.hasMoreBefore,
    onRetry: _chat.loadOlder,
  );

  void _showNotice(BuildContext context) {
    prism.showFloatingDialog<void>(
      context: context,
      child: prism.AlertDialog(
        title: '群公告',
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: Text(noticeText(_group.notice)),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (!_group.joined) {
      return SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          color: scheme.surfaceContainerHigh,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '你还没有加入这个群，加入后就能发言。',
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              prism.TonalButton(
                label: _joining ? '加入中…' : '加入群聊',
                onPressed: _joining ? null : _joinGroup,
              ),
            ],
          ),
        ),
      );
    }
    if (_group.allMuted == 1 && !_isAdmin) {
      return SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          color: scheme.surfaceContainerHigh,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.speaker_slash,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '全员禁言中',
                style: prism.AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    final quote = _quote;
    final mention = _mention;
    final candidates = _mentionCandidates;
    final showMention =
        mention != null && (candidates.isNotEmpty || _membersLoading);
    return SafeArea(
      top: false,
      child: Container(
        color: scheme.surfaceContainerHigh,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_group.allMuted == 1 && _isAdmin)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text(
                  '全员禁言中（管理员仍可发言）',
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (showMention)
              _MentionPanel(
                candidates: candidates,
                loading: _membersLoading,
                onPick: _pickMention,
              ),
            if (quote != null)
              _ComposerQuoteBar(
                quote: quote,
                onClose: () => setState(() => _quote = null),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _AttachButton(
                    enabled: !_picking && !_videoPicking,
                    onImage: _pickImage,
                    onVideo: _pickVideo,
                  ),
                  Expanded(child: _inputPill(context, scheme)),
                  const SizedBox(width: AppSpacing.xs),
                  _SendButton(controller: _input, onSend: _sendText),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 圆角输入区：多行自适应（1~6 行），超出后在框内滚动。
  Widget _inputPill(BuildContext context, prism.ColorScheme scheme) {
    return prism.Surface(
      color: scheme.surface,
      shape: prism.AppShape.full,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 1,
        ),
        child: prism.TextField(
          controller: _input,
          focusNode: _inputFocus,
          minLines: 1,
          maxLines: 6,
          maxLength: 500,
          // 移动端回车换行，不发送；发送只走右边那颗按钮。
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          style: prism.AppTextStyle.callout
              .of(context)
              .copyWith(color: scheme.onSurface),
          decoration: const prism.InputDecoration(
            hintText: '消息',
            counterText: '',
            isDense: true,
            filled: false,
            border: prism.NoInputBorder(),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}

/// 附件入口：一个回形针，点开是「图片 / 视频」。
class _AttachButton extends StatelessWidget {
  const _AttachButton({
    required this.enabled,
    required this.onImage,
    required this.onVideo,
  });

  final bool enabled;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  @override
  Widget build(BuildContext context) {
    return prism.PopupAnchor(
      targetBuilder: (open) => prism.IconButton(
        onPressed: enabled ? open : null,
        icon: const Icon(CupertinoIcons.paperclip, size: 22),
        tooltip: '附件',
      ),
      popupBuilder: (_) => prism.PopupMenu(
        items: [
          prism.PopupMenuItem(label: '图片', onPressed: onImage),
          prism.PopupMenuItem(label: '视频', onPressed: onVideo),
        ],
      ),
    );
  }
}

/// 发送键：有内容才点亮（Telegram 的圆形箭头），点完保持焦点。
class _SendButton extends StatelessWidget {
  const _SendButton({required this.controller, required this.onSend});

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final ready = value.text.trim().isNotEmpty;
        return prism.IconButton.filled(
          onPressed: ready ? onSend : null,
          icon: const Icon(CupertinoIcons.paperplane_fill, size: 18),
          tooltip: '发送',
        );
      },
    );
  }
}

/// 输入框上方待引用的缩略条：头像 + 昵称 + 原文摘要，点 × 取消引用。
class _ComposerQuoteBar extends StatelessWidget {
  const _ComposerQuoteBar({required this.quote, required this.onClose});

  final SocialMessage quote;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = quote.nickname.trim().isEmpty
        ? '?'
        : quote.nickname.trim().substring(0, 1);
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        0,
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.xxs,
        AppSpacing.xxs,
        AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: AppRadii.circular(AppRadii.sm),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 28,
            child: FadeInImageBox(
              url: quote.avatar,
              radius: 14,
              fallback: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initial,
                  style: prism.AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Container(
            width: 2,
            height: 30,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: AppRadii.circular(AppRadii.pill),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '引用 ${quote.nickname}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
                Text(
                  quote.preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            // 36dp 的点击区：图标本身 18dp，手指很难点准。
            child: SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: Icon(
                  CupertinoIcons.xmark_circle_fill,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 输入 `@` 时弹出的成员选择器（微信 / Telegram 的 @ 面板）。
class _MentionPanel extends StatelessWidget {
  const _MentionPanel({
    required this.candidates,
    required this.loading,
    required this.onPick,
  });

  final List<SocialGroupMember> candidates;
  final bool loading;
  final void Function(SocialGroupMember member) onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxHeight: 208),
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        0,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: AppRadii.circular(AppRadii.sm),
      ),
      child: loading && candidates.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: Center(child: prism.SkeletonText(width: 96)),
            )
          : ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              itemCount: candidates.length,
              itemBuilder: (context, index) {
                final member = candidates[index];
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(member),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs + 2,
                    ),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: 28,
                          child: FadeInImageBox(
                            url: member.avatar,
                            radius: 14,
                            fallback: _MentionAvatarFallback(
                              name: member.displayName,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            member.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: prism.AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: scheme.onSurface),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _MentionAvatarFallback extends StatelessWidget {
  const _MentionAvatarFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim().substring(0, 1);
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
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

class _ChatSkeleton extends StatelessWidget {
  const _ChatSkeleton();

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

class _NoticeBar extends StatelessWidget {
  const _NoticeBar({required this.notice, required this.onTap});

  final String notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        color: scheme.primary.withValues(alpha: 0.08),
        child: Row(
          children: [
            Icon(CupertinoIcons.bell, size: 14, color: scheme.primary),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                noticeText(notice),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.primary),
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 12, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}
