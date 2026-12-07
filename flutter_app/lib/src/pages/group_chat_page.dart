import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:video_player/video_player.dart';

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_bubble.dart';
import '../social/chat_controller.dart';
import '../social/group_rules.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'group_info_page.dart';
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
  final _scroll = ScrollController();
  bool _picking = false;
  bool _videoPicking = false;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    final connection = ref.read(realtimeConnectionProvider);
    final user = ref.read(authSessionProvider).user;
    _group = widget.group;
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
      onRead: () async => ref.invalidate(socialGroupsProvider),
    );
    _chat.load();
    _scroll.addListener(_maybeLoadOlder);
  }

  @override
  void dispose() {
    _scroll.removeListener(_maybeLoadOlder);
    _scroll.dispose();
    _input.dispose();
    _chat.dispose();
    super.dispose();
  }

  /// 反向列表：0 是最新，maxScrollExtent 是最早。快贴到顶时补更早一页。
  void _maybeLoadOlder() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent - 240) {
      _chat.loadOlder();
    }
  }

  bool get _isAdmin =>
      ref.read(authSessionProvider).user?.role == 'admin';

  void _sendText() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    _chat.sendText(text);
  }

  Future<void> _openInfo() async {
    await prism.BaseNavigator.push(
      context,
      GroupInfoPage(
        group: _group,
        isAdmin: _isAdmin,
        myId: _chat.myId,
      ),
    );
    if (!mounted) return;
    try {
      final latest = await ref
          .read(fenglingApiProvider)
          .socialGroup(_group.id);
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
      final latest = await ref
          .read(fenglingApiProvider)
          .socialGroup(_group.id);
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
      await _chat.sendImage(File(picked.path));
    } catch (error) {
      if (!mounted) return;
      await showMessage(
        context,
        title: '图片发送失败',
        message: messageOf(error),
      );
    } finally {
      _picking = false;
    }
  }

  Future<void> _confirmRecall(int id) async {
    final confirmed = await confirmDialog(
      context,
      title: '撤回这条消息？',
      message: '撤回后群里会显示「已撤回」，5 分钟内的消息才能撤回。',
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
      await _chat.sendVideo(file, durationSeconds: await _videoDuration(file));
    } catch (error) {
      if (!mounted) return;
      await showMessage(
        context,
        title: '视频发送失败',
        message: messageOf(error),
      );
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
      return ErrorState(
        message: _chat.loadError!,
        onRetry: _chat.load,
      );
    }
    return Column(
      children: [
        if (_chat.showOfflineBanner) ChatOfflineBanner(text: _chat.connectionText),
        if (_group.notice.trim().isNotEmpty)
          _NoticeBar(
            notice: _group.notice,
            onTap: () => _showNotice(context),
          ),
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
    return ScrollGlassWatcher(
      child: ListView.builder(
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
          return ChatMessageRow(
            entry: entry,
            myId: _chat.myId,
            showTime: chatNeedsTime(
              entry,
              position > 0 ? entries[position - 1] : null,
            ),
            onRetry: () => _chat.retry(entry.clientMsgId),
            onRecall: () => _confirmRecall(entry.id),
            onImage: _openImage,
            onVideo: _openVideo,
          );
        },
      ),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  prism.IconButton(
                    onPressed: _picking ? null : _pickImage,
                    icon: const Icon(CupertinoIcons.photo, size: 22),
                    tooltip: '发送图片',
                  ),
                  prism.IconButton(
                    onPressed: _videoPicking ? null : _pickVideo,
                    icon: const Icon(CupertinoIcons.videocam, size: 24),
                    tooltip: '发送视频',
                  ),
                  Expanded(
                    child: prism.TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 500,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendText(),
                      decoration: const prism.InputDecoration(
                        hintText: '说点什么…',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  prism.TonalButton(
                    label: '发送',
                    size: prism.TonalButtonSize.bar,
                    onPressed: _sendText,
                  ),
                ],
              ),
            ),
          ],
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
              mainAxisAlignment:
                  i.isEven ? MainAxisAlignment.start : MainAxisAlignment.end,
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
            Icon(
              CupertinoIcons.chevron_right,
              size: 12,
              color: scheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}
