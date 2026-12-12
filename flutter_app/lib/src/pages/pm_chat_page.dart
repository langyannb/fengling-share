import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:video_player/video_player.dart';

import '../browse/browse_providers.dart';
import '../config/server_config.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../design/components/states.dart';
import '../models/pm.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/chat_bubble.dart';
import '../social/chat_composer.dart';
import '../social/chat_message_list.dart';
import '../social/chat_store.dart';
import '../social/pm_chat_controller.dart';
import '../social/social_providers.dart';
import 'message_banner.dart';
import 'page_bar.dart';
import 'video_player_page.dart';

/// 私聊消息流：与群聊同一套消息列表与输入区（[ChatMessageList] /
/// [ChatComposer]），只换成私聊的接口与会话对方。
///
/// 引用、长按菜单（复制/引用/撤回）、滑动引用、日期与未读分隔、回到底部
/// 都由共用组件提供，私聊这里只负责取输入、上报已读和导航。
class PmChatPage extends ConsumerStatefulWidget {
  const PmChatPage({
    super.key,
    required this.convId,
    required this.peer,
    this.unread = 0,
  });

  /// 0 表示还没建立会话（首次私聊，用 [peer] 的用户 id 发送）。
  final int convId;
  final PmPeer peer;

  /// 进会话前的未读数：给「以下是新消息」分界线用。
  final int unread;

  @override
  ConsumerState<PmChatPage> createState() => _PmChatPageState();
}

class _PmChatPageState extends ConsumerState<PmChatPage> {
  late final PmChatController _chat;
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _listKey = GlobalKey<ChatMessageListState>();
  bool _picking = false;
  bool _videoPicking = false;

  /// 输入框上方待引用的消息；null = 不引用。
  SocialMessage? _quote;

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
    // 前台横幅据此跳过「正在看的那条」。initState 里改 provider 会命中
    // Riverpod 的 build 期断言（红屏），等这一帧画完再写。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(activeChatProvider.notifier).state = (
        convId: widget.convId,
        groupId: 0,
      );
    });
  }

  @override
  void dispose() {
    if (ref.read(activeChatProvider)?.convId == widget.convId) {
      ref.read(activeChatProvider.notifier).state = null;
    }
    _inputFocus.dispose();
    _input.dispose();
    _chat.dispose();
    super.dispose();
  }

  void _sendText() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    final quote = _quote;
    if (quote != null) setState(() => _quote = null);
    _chat.sendText(text, quote: quote);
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

  /// 长按菜单：复制 / 引用 / 撤回；私聊没有管理员权限，撤回只看是不是自己的。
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
    if (!message.isRecalled && message.userId == _chat.myId) {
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

  Future<void> _confirmRecall(int id) async {
    final confirmed = await confirmDialog(
      context,
      title: '撤回这条消息？',
      message: '撤回后这条消息会从对话里消失，5 分钟内的消息才能撤回。',
      confirmLabel: '撤回',
      destructive: true,
    );
    if (!confirmed) return;
    final error = await _chat.recall(id);
    if (error != null && mounted) {
      await showMessage(context, title: '撤回失败', message: error);
    }
  }

  Future<void> _pickImage() async {
    if (_picking || _videoPicking) return;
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

  Future<void> _pickVideo() async {
    if (_picking || _videoPicking) return;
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
      VideoPlayerPage(url: url, title: _chat.peer.displayName),
    );
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        title: _chat.peer.displayName,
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
      return const ChatListSkeleton();
    }
    if (_chat.loadError != null && !_chat.hasMessages) {
      return ErrorState(message: _chat.loadError!, onRetry: _chat.load);
    }
    return Column(
      children: [
        if (_chat.showOfflineBanner)
          ChatOfflineBanner(text: _chat.connectionText),
        Expanded(
          child: ChatMessageList(
            key: _listKey,
            chat: _chat,
            store: _chat.store,
            myId: _chat.myId,
            unreadBaseline: widget.unread,
            loadingOlder: _chat.loadingOlder,
            olderError: _chat.olderError,
            hasMoreBefore: _chat.hasMoreBefore,
            onLoadOlder: _chat.loadOlder,
            onRetry: (entry) => _chat.retry(entry.clientMsgId),
            onRecall: (entry) => _confirmRecall(entry.id),
            onImage: _openImage,
            onVideo: _openVideo,
            menuBuilder: (_, entry) => _messageMenu(entry),
            onReply: _startQuote,
            emptyLabel: '还没有消息',
            emptyDescription: '发第一条消息打个招呼吧。',
          ),
        ),
        ChatComposer(
          controller: _input,
          focusNode: _inputFocus,
          onSend: _sendText,
          onImage: _pickImage,
          onVideo: _pickVideo,
          quote: _quote,
          onQuoteClose: () => setState(() => _quote = null),
          attaching: _picking || _videoPicking,
      allowVideo: ServerConfig.config.features.videoEnabled,
        ),
      ],
    );
  }
}
