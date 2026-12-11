import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../design/components/states.dart';
import '../models/pm.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_bubble.dart';
import '../social/pm_chat_controller.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'message_banner.dart';
import 'page_bar.dart';
import 'video_player_page.dart';

/// 私聊消息流：反向列表定位到最新、上滑加载更早、乐观发送图片/文字、长按撤回。
///
/// 气泡与群聊共用 [ChatMessageRow]，消息状态全部在 [PmChatController] 里的
/// [ChatStore]；这里只负责拿输入、上报已读和导航。
class PmChatPage extends ConsumerStatefulWidget {
  const PmChatPage({super.key, required this.convId, required this.peer});

  /// 0 表示还没建立会话（首次私聊，用 [peer] 的用户 id 发送）。
  final int convId;
  final PmPeer peer;

  @override
  ConsumerState<PmChatPage> createState() => _PmChatPageState();
}

class _PmChatPageState extends ConsumerState<PmChatPage> {
  late final PmChatController _chat;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final connection = ref.read(realtimeConnectionProvider);
    final user = ref.read(authSessionProvider).user;
    _chat = PmChatController(
      api: ref.read(fenglingApiProvider),
      convId: widget.convId,
      peer: widget.peer,
      myId: user?.id ?? 0,
      myNickname: user?.displayName ?? '我',
      myAvatar: user?.avatarUrl ?? '',
      send: connection.send,
      events: connection.events,
      states: connection.states,
      initialState: connection.state,
      onRead: (convId) async {
        // 已读回执同时让原生撤掉这条会话的通知（前台也会弹，见 MessageService）
        connection.sendRead(convId: convId, lastReadId: _chat.store.maxId);
        ref.read(pmConversationsProvider).applyRead(convId);
      },
    );
    _chat.load();
    _scroll.addListener(_maybeLoadOlder);
    // 前台横幅据此跳过「正在看的那条」
    ref.read(activeChatProvider.notifier).state = (
      convId: widget.convId,
      groupId: 0,
    );
  }

  @override
  void dispose() {
    if (ref.read(activeChatProvider)?.convId == widget.convId) {
      ref.read(activeChatProvider.notifier).state = null;
    }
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
    FocusScope.of(context).unfocus();
    _chat.sendText(text);
  }

  Future<void> _pickImage() async {
    if (_picking) return;
    _picking = true;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      await _chat.sendImage(File(picked.path));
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
      message: '撤回后对方会看到「已撤回」，5 分钟内的消息才能撤回。',
      confirmLabel: '撤回',
      destructive: true,
    );
    if (!confirmed) return;
    final error = await _chat.recall(id);
    if (error != null && mounted) {
      await showMessage(context, title: '撤回失败', message: error);
    }
  }

  void _openImage(String url) => FullScreenImage.open(context, url);

  void _openVideo(String url) {
    if (url.isEmpty) return;
    prism.BaseNavigator.push(
      context,
      VideoPlayerPage(url: url, title: _chat.peer.displayName),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _chat,
      builder: (context, _) => prism.PrismScaffold(
        bar: PageBar(
          title: _chat.peer.displayName,
          leading: PageBar.back(context),
        ),
        body: PageBody(child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_chat.loading && !_chat.hasMessages) {
      return const _PmChatSkeleton();
    }
    if (_chat.loadError != null && !_chat.hasMessages) {
      return ErrorState(message: _chat.loadError!, onRetry: _chat.load);
    }
    return Column(
      children: [
        if (_chat.showOfflineBanner)
          ChatOfflineBanner(text: _chat.connectionText),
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
          child: EmptyState(label: '还没有消息', description: '发第一条消息打个招呼吧。'),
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
        if (index == entries.length) {
          return ChatOlderLoader(
            loading: _chat.loadingOlder,
            error: _chat.olderError,
            hasMore: _chat.hasMoreBefore,
            onRetry: _chat.loadOlder,
          );
        }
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
    );
  }

  Widget _composer(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Container(
        color: scheme.surfaceContainerHigh,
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
            Expanded(
              child: prism.TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                maxLength: 500,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendText(),
                decoration: const prism.InputDecoration(
                  hintText: '发消息…',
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

class _PmChatSkeleton extends StatelessWidget {
  const _PmChatSkeleton();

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
