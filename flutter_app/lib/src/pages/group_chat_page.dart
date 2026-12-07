import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:video_player/video_player.dart';

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../browse/widgets/remote_image.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_controller.dart';
import '../social/chat_store.dart';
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
        if (_chat.showOfflineBanner) _OfflineBanner(text: _chat.connectionText),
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
          return _MessageRow(
            entry: entry,
            myId: _chat.myId,
            showTime: _needsTime(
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

  Widget _olderLoader(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (_chat.loadingOlder) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: prism.SkeletonText(width: 80)),
      );
    }
    if (_chat.olderError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(
          child: prism.TonalButton(
            label: '加载更早的消息失败，点此重试',
            onPressed: _chat.loadOlder,
          ),
        ),
      );
    }
    if (_chat.hasMoreBefore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(child: prism.SkeletonText(width: 60)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Center(
        child: Text(
          '没有更早的消息了',
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }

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

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs + 1),
      color: scheme.errorContainer,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GlyphIcon(Glyphs.eyeOff, size: 12, color: scheme.onErrorContainer),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            text,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onErrorContainer),
          ),
        ],
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.entry,
    required this.myId,
    required this.showTime,
    required this.onRetry,
    required this.onRecall,
    required this.onImage,
    required this.onVideo,
  });

  final ChatEntry entry;
  final int myId;

  /// 与上一条（更早）消息相隔 5 分钟以上时，在气泡上方显示一次时间。
  final bool showTime;
  final VoidCallback onRetry;
  final VoidCallback onRecall;
  final void Function(String url) onImage;
  final void Function(String url) onVideo;

  @override
  Widget build(BuildContext context) {
    final message = entry.message;
    final pending = entry.pending;
    final scheme = prism.Theme.of(context).colorScheme;

    if (message != null && message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(
          child: Text(
            message.content.isEmpty
                ? '${message.nickname} 加入/退出了群聊'
                : message.content,
            textAlign: TextAlign.center,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    // pending 都是自己发的（服务端消息才有 userId）；否则自己的 pending 会跑到左边。
    final mine = message == null || message.userId == myId;
    final nickname = message?.nickname ?? pending?.nickname ?? '';
    final atMe = message?.atMe(myId) ?? false;
    final time = message?.displayTime ??
        (pending != null && pending.createdAt.length >= 16
            ? pending.createdAt.substring(11, 16)
            : '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTime && time.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Center(
              child: Text(
                time,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          padding: atMe
              ? const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                )
              : EdgeInsets.zero,
          decoration: atMe
              ? BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.08),
                  borderRadius: AppRadii.circular(AppRadii.sm),
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment:
                mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              if (!mine) ...[
                _Avatar(url: _avatarUrl(message), name: nickname),
                const SizedBox(width: AppSpacing.xs),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment:
                      mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (!mine)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2, left: 2),
                        child: Text(
                          nickname,
                          style: prism.AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    if (atMe)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '@你',
                          style: prism.AppTextStyle.caption2
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.primary),
                        ),
                      ),
                    _bubble(context, mine: mine),
                    _statusLine(context, time: time, showTime: showTime),
                  ],
                ),
              ),
              if (mine) const SizedBox(width: AppSpacing.xs),
              if (mine) _Avatar(url: _avatarUrl(message), name: nickname),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bubble(BuildContext context, {required bool mine}) {
    final message = entry.message;
    final pending = entry.pending;
    final scheme = prism.Theme.of(context).colorScheme;
    final recalled = message?.isRecalled ?? false;
    final failed = entry.status == SendStatus.failed;
    final background = mine ? scheme.primary : scheme.surfaceContainerHigh;
    final foreground = mine ? scheme.onPrimary : scheme.onSurface;

    Widget content;
    if (recalled) {
      content = Text(
        '已撤回',
        style: prism.AppTextStyle.footnote.of(context).copyWith(
              color: foreground.withValues(alpha: 0.7),
              fontStyle: FontStyle.italic,
            ),
      );
    } else if (pending != null && pending.isImage && pending.localImagePath.isNotEmpty) {
      content = ClipRRect(
        borderRadius: AppRadii.circular(AppRadii.sm),
        child: Image.file(
          File(pending.localImagePath),
          width: 180,
          height: 180,
          fit: BoxFit.cover,
        ),
      );
    } else if (message != null && message.hasImage) {
      final size = _imageSize(message.imageW, message.imageH);
      content = GestureDetector(
        onTap: () => onImage(message.image),
        child: RemoteImage(
          url: message.image,
          width: size.width,
          height: size.height,
          radius: AppRadii.sm,
        ),
      );
    } else if (message != null && message.isVideo) {
      content = _VideoThumb(
        width: message.videoW,
        height: message.videoH,
        duration: message.videoDuration,
        onTap: () => onVideo(message.video),
      );
    } else if (pending != null && pending.isVideo) {
      content = _VideoThumb(
        width: pending.videoW,
        height: pending.videoH,
        duration: pending.videoDuration,
        onTap: pending.video.isEmpty || failed
            ? null
            : () => onVideo(pending.video),
      );
    } else {
      final text = message?.content ?? pending?.content ?? '';
      content = Text(
        text,
        style: prism.AppTextStyle.callout
            .of(context)
            .copyWith(color: foreground),
      );
    }

    final hasQuote = message != null &&
        message.quoteId > 0 &&
        message.quoteNickname.isNotEmpty &&
        !recalled;
    final bubble = GestureDetector(
      onTap: failed ? onRetry : null,
      onLongPress: mine && message != null && !recalled && !failed
          ? onRecall
          : null,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width *
              (pending?.isImage == true ||
                      pending?.isVideo == true ||
                      (message?.hasImage ?? false) ||
                      (message?.isVideo ?? false)
                  ? 0.62
                  : 0.72),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(mine ? AppRadii.md : AppRadii.xs),
            topRight: Radius.circular(mine ? AppRadii.xs : AppRadii.md),
            bottomLeft: const Radius.circular(AppRadii.md),
            bottomRight: const Radius.circular(AppRadii.md),
          ),
          border: failed
              ? Border.all(color: scheme.error, width: 1.5)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasQuote) ...[
              Container(
                padding: const EdgeInsets.all(AppSpacing.xxs + 2),
                margin: const EdgeInsets.only(bottom: AppSpacing.xxs),
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.08),
                  borderRadius: AppRadii.circular(AppRadii.xs),
                ),
                child: Text(
                  '${message.quoteNickname}：${message.quoteContent}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: foreground.withValues(alpha: 0.8)),
                ),
              ),
            ],
            content,
          ],
        ),
      ),
    );

    return entry.status == SendStatus.pending
        ? Opacity(opacity: 0.7, child: bubble)
        : bubble;
  }

  Widget _statusLine(
    BuildContext context, {
    required String time,
    required bool showTime,
  }) {
    final scheme = prism.Theme.of(context).colorScheme;
    final failed = entry.status == SendStatus.failed;
    final pending = entry.status == SendStatus.pending;
    final error = entry.pending?.error ?? '';
    final label = failed
        ? '发送失败 · 点击重试'
        : pending
        ? '发送中…'
        : (showTime ? '' : time);
    if (label.isEmpty && error.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label.isNotEmpty)
            Text(
              label,
              style: prism.AppTextStyle.caption2
                  .of(context, emphasized: failed)
                  .copyWith(
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
            ),
          if (failed && error.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _avatarUrl(SocialMessage? message) =>
    message == null ? '' : message.avatar;

DateTime? _entryTime(ChatEntry entry) {
  final raw = entry.message?.createdAt ?? entry.pending?.createdAt ?? '';
  return DateTime.tryParse(raw.replaceFirst(' ', 'T'));
}

/// 与更早一条相隔 5 分钟以上才另起一个时间标签。
bool _needsTime(ChatEntry entry, ChatEntry? previous) {
  if (previous == null) return true;
  final current = _entryTime(entry);
  final before = _entryTime(previous);
  if (current == null || before == null) return current != before;
  return current.difference(before).inMinutes >= 5;
}

Size _imageSize(int width, int height) {
  const maxWidth = 200.0;
  const maxHeight = 260.0;
  final w = width > 0 ? width.toDouble() : 4;
  final h = height > 0 ? height.toDouble() : 3;
  var outWidth = maxWidth;
  var outHeight = outWidth * h / w;
  if (outHeight > maxHeight) {
    outHeight = maxHeight;
    outWidth = outHeight * w / h;
  }
  return Size(outWidth, outHeight);
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim().substring(0, 1);
    return FadeInImageBox(
      url: url,
      width: 32,
      height: 32,
      radius: 16,
      fallback: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Text(
          initial,
          style: prism.AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: scheme.primary),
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

class _VideoThumb extends StatelessWidget {
  const _VideoThumb({
    required this.width,
    required this.height,
    required this.duration,
    this.onTap,
  });

  final int width;
  final int height;
  final int duration;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = _imageSize(width <= 0 ? 16 : width, height <= 0 ? 9 : height);
    final total = duration > 0
        ? '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}'
        : '';
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: AppRadii.circular(AppRadii.sm),
        child: Container(
          width: size.width,
          height: size.height,
          color: const Color(0xFF202124),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(
                CupertinoIcons.play_circle_fill,
                size: 40,
                color: Color(0xCCFFFFFF),
              ),
              if (total.isNotEmpty)
                Positioned(
                  right: AppSpacing.xxs,
                  bottom: AppSpacing.xxs,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: AppRadii.circular(AppRadii.xs),
                    ),
                    child: Text(
                      total,
                      style: const TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
