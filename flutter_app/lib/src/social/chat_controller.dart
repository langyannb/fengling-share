import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../config/server_config.dart';
import '../models/social.dart';
import 'group_rules.dart';
import '../network/api_exception.dart';
import '../realtime/ws_connection.dart';
import '../realtime/ws_errors.dart';
import '../realtime/ws_protocol.dart';
import 'chat_store.dart';

/// 单个群的消息状态机：首次分页、加载更早、乐观发送、撤回、WS 插入、已读上报。
///
/// 页面只负责渲染，所有顺序/去重逻辑在 [ChatStore] 里（纯逻辑，有单测）。
/// 发送走 M1b 的 WS：只有 WS 发送会触发服务端 fanout，HTTP social_send 不会推送；
/// 失败留在 outbox，重试用同一个 `client_msg_id` 幂等补发。
class ChatController extends ChangeNotifier {
  ChatController({
    required this.api,
    required this.group,
    required this.myId,
    required this.myNickname,
    this.myAvatar = '',
    required Future<SendAck> Function(OutgoingSend) send,
    required Stream<RealtimeEvent> events,
    required Stream<RealtimeState> states,
    RealtimeState initialState = const RealtimeState(
      status: RealtimeStatus.offline,
    ),
    Future<void> Function()? onRead,
    this.pageSize = 30,
  }) : _send = send,
       _onRead = onRead,
       _connectionState = initialState {
    _eventsSub = events.listen(_onEvent);
    _statesSub = states.listen(_onState);
  }

  final FenglingApi api;
  SocialGroup group;
  final int myId;
  final String myNickname;
  final String myAvatar;
  final int pageSize;

  final Future<SendAck> Function(OutgoingSend) _send;
  final Future<void> Function()? _onRead;
  final ChatStore store = ChatStore();

  late final StreamSubscription<RealtimeEvent> _eventsSub;
  late final StreamSubscription<RealtimeState> _statesSub;
  RealtimeState _connectionState;
  Timer? _readTimer;
  bool _disposed = false;
  VideoConfig? _videoConfig;

  bool loading = true;
  String? loadError;
  bool loadingOlder = false;
  String? olderError;
  bool hasMoreBefore = false;
  int unread = 0;

  bool get hasMessages => store.entries.isNotEmpty;

  /// 断线时列表顶部那条细提示条；connected 时不显示。
  bool get showOfflineBanner =>
      _connectionState.status == RealtimeStatus.reconnecting ||
      _connectionState.status == RealtimeStatus.connecting;

  String get connectionText => _connectionState.status == RealtimeStatus.connecting
      ? '正在连接实时通道…'
      : '连接已断开，正在重连…';

  Future<void> load() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      final page = await api.socialMessages(
        groupId: group.id,
        limit: pageSize,
      );
      store.merge(page.list);
      hasMoreBefore = page.hasMoreBefore;
      unread = page.unread;
      loading = false;
      _notify();
      await _markRead();
    } catch (error) {
      loadError = _messageOf(error);
      loading = false;
      _notify();
    }
  }

  /// 上滑到顶时加载更早一页。已有 WS 消息不受影响（merge 按 id 去重）。
  Future<void> loadOlder() async {
    if (loadingOlder || !hasMoreBefore) return;
    final messages = store.messages;
    if (messages.isEmpty) return;
    final oldest = messages.first.id;
    loadingOlder = true;
    olderError = null;
    _notify();
    try {
      final page = await api.socialMessages(
        groupId: group.id,
        beforeId: oldest,
        limit: pageSize,
      );
      store.merge(page.list);
      // 服务端说没有了，或者这一页是空的：都别继续请求。
      hasMoreBefore = page.hasMoreBefore && page.list.isNotEmpty;
    } catch (error) {
      olderError = _messageOf(error);
    } finally {
      loadingOlder = false;
      _notify();
    }
  }

  /// 发文字：气泡立即出现，等回执再换成服务端消息。
  ///
  /// [quote] 是待引用的原消息（服务端只存 id，昵称/内容用于本地气泡）；
  /// [at] 是 @ 到的成员 id（0 表示所有人）。两者都随 WS 帧一起发。
  Future<void> sendText(
    String text, {
    SocialMessage? quote,
    List<int> at = const [],
  }) async {
    final content = text.trim();
    if (content.isEmpty || !group.joined) return;
    final pending = store.addPending(
      clientMsgId: newClientMsgId(),
      userId: myId,
      nickname: myNickname,
      avatar: myAvatar,
      content: content,
      createdAt: _nowText(),
      at: [
        for (final id in at)
          if (id > 0 && id != myId) id,
      ],
      quoteId: quote?.id ?? 0,
      quoteNickname: quote?.nickname ?? '',
      quoteContent: quote?.preview ?? '',
    );
    _notify();
    await _deliver(pending);
  }

  /// 群信息页改了公告/全体禁言后，聊天页同步最新快照。
  void updateGroup(SocialGroup next) {
    group = next;
    _notify();
  }

  /// 发图片：先展示本地文件（pending），上传成功后再发，失败可点气泡重试。
  Future<void> sendImage(File file, {SocialMessage? quote}) async {
    if (!group.joined) return;
    final maxMb = ServerConfig.imageMaxMb;
    if (file.lengthSync() > maxMb * 1024 * 1024) {
      final pending = store.addPending(
        clientMsgId: newClientMsgId(),
        userId: myId,
        nickname: myNickname,
        avatar: myAvatar,
        localImagePath: file.path,
        createdAt: _nowText(),
        quoteId: quote?.id ?? 0,
        quoteNickname: quote?.nickname ?? '',
        quoteContent: quote?.preview ?? '',
      );
      store.markFailed(pending.clientMsgId, '图片不能超过 $maxMb MB');
      _notify();
      return;
    }
    final pending = store.addPending(
      clientMsgId: newClientMsgId(),
      userId: myId,
      nickname: myNickname,
      avatar: myAvatar,
      localImagePath: file.path,
      createdAt: _nowText(),
      quoteId: quote?.id ?? 0,
      quoteNickname: quote?.nickname ?? '',
      quoteContent: quote?.preview ?? '',
    );
    _notify();
    await _uploadThenDeliver(pending, file);
  }

  /// 发视频：先按 video_config 校验开关与大小（超限直接标红，不静默失败），
  /// 再上传拿地址，最后走 WS 发送。
  Future<void> sendVideo(
    File file, {
    int durationSeconds = 0,
    SocialMessage? quote,
  }) async {
    if (!group.joined) return;
    final pending = store.addPending(
      clientMsgId: newClientMsgId(),
      userId: myId,
      nickname: myNickname,
      avatar: myAvatar,
      localVideoPath: file.path,
      createdAt: _nowText(),
      quoteId: quote?.id ?? 0,
      quoteNickname: quote?.nickname ?? '',
      quoteContent: quote?.preview ?? '',
    );
    _notify();

    var config = _videoConfig;
    if (config == null) {
      try {
        final loaded = await api.videoConfig();
        _videoConfig = loaded;
        config = loaded;
      } catch (error) {
        if (store.markFailed(pending.clientMsgId, _messageOf(error))) _notify();
        return;
      }
    }
    final cfg = config;
    if (!cfg.isEnabled) {
      if (store.markFailed(pending.clientMsgId, '视频消息功能未开启')) _notify();
      return;
    }
    final tooLong = videoDurationError(durationSeconds);
    if (tooLong != null) {
      if (store.markFailed(pending.clientMsgId, tooLong)) _notify();
      return;
    }
    final limit = videoSizeError(
      maxMb: ServerConfig.videoMaxMb,
      bytes: file.lengthSync(),
    );
    if (limit != null) {
      if (store.markFailed(pending.clientMsgId, limit)) _notify();
      return;
    }
    await _uploadThenDeliverVideo(pending, file);
  }

  Future<void> retry(String clientMsgId) async {
    final pending = store.pendingOf(clientMsgId);
    if (pending == null || pending.status != SendStatus.failed) return;
    store.markPending(clientMsgId);
    _notify();
    if (pending.isImage && pending.image.isEmpty) {
      await _uploadThenDeliver(pending, File(pending.localImagePath));
      return;
    }
    if (pending.isVideo && pending.video.isEmpty) {
      await _uploadThenDeliverVideo(pending, File(pending.localVideoPath));
      return;
    }
    await _deliver(pending);
  }

  /// 撤回：成功把这条从列表移除；失败返回人话给页面弹窗。
  Future<String?> recall(int id) async {
    try {
      await api.socialRecall(id);
      if (store.recall(id)) _notify();
      return null;
    } catch (error) {
      return _messageOf(error);
    }
  }

  Future<void> _uploadThenDeliver(PendingMessage pending, File file) async {
    try {
      final uploaded = await api.socialImageUpload(file);
      final next = pending.copyWith(
        image: uploaded.url,
        imageW: uploaded.width,
        imageH: uploaded.height,
      );
      if (!store.updatePending(next)) return;
      _notify();
      await _deliver(next);
    } catch (error) {
      if (store.markFailed(pending.clientMsgId, _messageOf(error))) _notify();
    }
  }

  Future<void> _uploadThenDeliverVideo(
    PendingMessage pending,
    File file,
  ) async {
    try {
      final uploaded = await api.socialVideoUpload(file);
      final next = pending.copyWith(
        video: uploaded.url,
        videoW: uploaded.width,
        videoH: uploaded.height,
        videoDuration: uploaded.duration,
        videoSize: uploaded.size,
      );
      if (!store.updatePending(next)) return;
      _notify();
      await _deliver(next);
    } catch (error) {
      if (store.markFailed(pending.clientMsgId, _messageOf(error))) _notify();
    }
  }

  Future<void> _deliver(PendingMessage pending) async {
    try {
      final ack = await _send(
        OutgoingSend(
          clientMsgId: pending.clientMsgId,
          groupId: group.id,
          content: pending.content,
          image: pending.image,
          imageW: pending.imageW,
          imageH: pending.imageH,
          video: pending.video,
          videoW: pending.videoW,
          videoH: pending.videoH,
          videoDuration: pending.videoDuration,
          videoSize: pending.videoSize,
          msgType: pending.isVideo ? 'video' : '',
          at: pending.at,
          quoteId: pending.quoteId,
        ),
      );
      if (ack.id <= 0) {
        store.markFailed(pending.clientMsgId, '服务端没有返回消息 id');
      } else {
        store.markSent(
          pending.clientMsgId,
          id: ack.id,
          createdAt: ack.createdAt,
        );
      }
    } on RealtimeException catch (error) {
      store.markFailed(pending.clientMsgId, error.message);
    } catch (_) {
      store.markFailed(pending.clientMsgId, '发送失败，请重试');
    }
    _notify();
  }

  void _onEvent(RealtimeEvent event) {
    if (event is RecallEvent) {
      // 私聊撤回（conv_id）留给 M3d；这里只认当前群。
      if (event.groupId != group.id) return;
      if (store.markRecalled(event.messageId)) _notify();
      return;
    }
    if (event is! GroupMessageEvent) return;
    if (event.groupId != group.id || event.id <= 0) return;
    // 自己的消息走本地乐观链路；服务端 fanout 也不发给自己。
    if (event.userId == myId) return;
    store.merge([_fromEvent(event)]);
    _notify();
    if (!loading) _scheduleRead();
  }

  void _onState(RealtimeState state) {
    _connectionState = state;
    _notify();
  }

  SocialMessage _fromEvent(GroupMessageEvent event) => SocialMessage(
    id: event.id,
    groupId: event.groupId,
    userId: event.userId,
    nickname: event.nickname,
    avatar: '',
    msgType: event.msgType,
    content: event.content,
    image: event.image,
    imageW: event.imageW,
    imageH: event.imageH,
    video: event.video,
    videoW: event.videoW,
    videoH: event.videoH,
    videoDuration: event.videoDuration,
    at: [
      if (event.atAll) 0 else if (event.atMe) myId,
    ],
    quoteId: 0,
    quoteNickname: '',
    quoteContent: '',
    isRecalled: false,
    createdAt: event.createdAt,
    timeText: '',
  );

  void _scheduleRead() {
    _readTimer?.cancel();
    // 连发多条时合并成一次 social_read，避免每帧一条请求。
    _readTimer = Timer(const Duration(milliseconds: 800), _markRead);
  }

  Future<void> _markRead() async {
    if (!group.joined) return;
    try {
      await api.socialRead(groupId: group.id, lastId: store.maxId);
      unread = 0;
      if (!_disposed) await _onRead?.call();
    } catch (_) {
      // 已读失败不打断聊天；列表下次刷新会再上报。
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _readTimer?.cancel();
    _eventsSub.cancel();
    _statesSub.cancel();
    super.dispose();
  }
}

String _messageOf(Object error) =>
    error is ApiException ? error.message : error.toString();

String _nowText() {
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}:${two(now.minute)}:00';
}
