import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_controller.dart';
import '../social/chat_store.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 群消息流：反向列表定位到最新、上滑加载更早、乐观发送、撤回、图片预览。
class GroupChatPage extends ConsumerStatefulWidget {
  const GroupChatPage({super.key, required this.group});

  final SocialGroup group;

  @override
  ConsumerState<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends ConsumerState<GroupChatPage> {
  late final ChatController _chat;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final connection = ref.read(realtimeConnectionProvider);
    final user = ref.read(authSessionProvider).user;
    _chat = ChatController(
      api: ref.read(fenglingApiProvider),
      group: widget.group,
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

  void _sendText() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    _chat.sendText(text);
  }

  Future<void> _pickImage() async {
    if (_picking || !widget.group.joined) return;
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

  void _openImage(String url) {
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (context, _, _) => _ImageViewer(url: url),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        title: widget.group.name,
        leading: PageBar.back(context),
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
      return BrowseErrorView(
        message: _chat.loadError!,
        onRetry: _chat.load,
      );
    }
    return Column(
      children: [
        if (_chat.showOfflineBanner) _OfflineBanner(text: _chat.connectionText),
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
          child: BrowseEmptyView(
            label: '还没有消息',
            description: '发第一条，或者下拉聊天看看群里聊了什么。',
          ),
        ),
      );
    }
    return ListView.builder(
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
        final entry = entries[entries.length - 1 - index];
        return _MessageRow(
          entry: entry,
          myId: _chat.myId,
          onRetry: () => _chat.retry(entry.clientMsgId),
          onRecall: () => _confirmRecall(entry.id),
          onImage: _openImage,
        );
      },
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

  Widget _composer(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (!widget.group.joined) {
      return SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          color: scheme.surfaceContainerHigh,
          child: Text(
            '你还没有加入这个群。加入/退群功能在下一批（M3c-2）实现。',
            textAlign: TextAlign.center,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.xs,
        ),
        color: scheme.surfaceContainerHigh,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            prism.IconButton(
              onPressed: _picking ? null : _pickImage,
              icon: const Icon(CupertinoIcons.photo, size: 22),
              tooltip: '发送图片',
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
    required this.onRetry,
    required this.onRecall,
    required this.onImage,
  });

  final ChatEntry entry;
  final int myId;
  final VoidCallback onRetry;
  final VoidCallback onRecall;
  final void Function(String url) onImage;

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

    return Container(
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
                const SizedBox(height: 2),
                _statusLine(context, time: time),
              ],
            ),
          ),
          if (mine) const SizedBox(width: AppSpacing.xs),
          if (mine) _Avatar(url: _avatarUrl(message), name: nickname),
        ],
      ),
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
          maxWidth: MediaQuery.sizeOf(context).width * (pending?.isImage == true || (message?.hasImage ?? false) ? 0.62 : 0.72),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: AppRadii.circular(AppRadii.md),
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

  Widget _statusLine(BuildContext context, {required String time}) {
    final scheme = prism.Theme.of(context).colorScheme;
    final failed = entry.status == SendStatus.failed;
    final pending = entry.status == SendStatus.pending;
    final error = entry.pending?.error ?? '';
    final label = failed
        ? '发送失败 · 点击重试'
        : pending
        ? '发送中…'
        : time;
    return Row(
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
    );
  }
}

String _avatarUrl(SocialMessage? message) =>
    message == null ? '' : message.avatar;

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
    return RemoteImage(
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

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: SizedBox.expand(
                  child: RemoteImage(
                    url: url,
                    fit: BoxFit.contain,
                    radius: 0,
                  ),
                ),
              ),
            ),
            Positioned(
              top: AppSpacing.xs,
              right: AppSpacing.xs,
              child: prism.IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  CupertinoIcons.xmark_circle_fill,
                  color: Color(0xCCFFFFFF),
                  size: 30,
                ),
                tooltip: '关闭',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
