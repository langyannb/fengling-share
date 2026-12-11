import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../config/server_config.dart';
import '../models/pm.dart';
import '../models/social.dart';
import '../network/api_exception.dart';
import '../realtime/ws_connection.dart';
import '../realtime/ws_errors.dart';
import '../realtime/ws_protocol.dart';
import 'chat_store.dart';
import 'group_rules.dart';

/// 单个私聊会话的状态机：分页、乐观发送、撤回、WS 插入、已读上报。
///
/// 与群聊 [ChatController] 共用 [ChatStore]（排序/去重/分页合并全在那里）、
/// 共用 [OutgoingSend] 与 WS 回执；差异只有接口（pm_messages / pm_read /
/// pm_recall）、conv_id 与会话对方信息。WS 帧解析在 `ws_protocol.dart` 里早已
/// 完成（[PmMessageEvent] / [RecallEvent]），这里只按 conv_id 过滤。
class PmChatController extends ChangeNotifier {
  PmChatController({
    required this.api,
    required int convId,
    required this.peer,
    required this.myId,
    required this.myNickname,
    this.myAvatar = '',
    required Future<SendAck> Function(OutgoingSend) send,
    required Stream<RealtimeEvent> events,
    required Stream<RealtimeState> states,
    RealtimeState initialState = const RealtimeState(
      status: RealtimeStatus.offline,
    ),
    Future<void> Function(int convId)? onRead,
    this.pageSize = 30,
  }) : _convId = convId,
       _send = send,
       _onRead = onRead,
       _connectionState = initialState {
    _eventsSub = events.listen(_onEvent);
    _statesSub = states.listen(_onState);
  }

  final FenglingApi api;
  final int myId;
  final String myNickname;
  final String myAvatar;
  final int pageSize;

  /// 会话对方；首次私聊时由 [PmMessagesPage.other] 回填。
  PmPeer peer;

  final Future<SendAck> Function(OutgoingSend) _send;
  final Future<void> Function(int convId)? _onRead;
  final ChatStore store = ChatStore();

  int _convId;
  late final StreamSubscription<RealtimeEvent> _eventsSub;
  late final StreamSubscription<RealtimeState> _statesSub;
  RealtimeState _connectionState;
  Timer? _readTimer;
  bool _disposed = false;

  bool loading = true;
  String? loadError;
  bool loadingOlder = false;
  String? olderError;
  bool hasMoreBefore = false;
  int unread = 0;

  /// 首次私聊（还没会话）为 0；首次发送回执或首屏响应后变成真实 conv_id。
  int get convId => _convId;

  bool get hasMessages => store.entries.isNotEmpty;

  bool get showOfflineBanner =>
      _connectionState.status == RealtimeStatus.reconnecting ||
      _connectionState.status == RealtimeStatus.connecting;

  String get connectionText =>
      _connectionState.status == RealtimeStatus.connecting
      ? '正在连接实时通道…'
      : '连接已断开，正在重连…';

  Future<void> load() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      final page = await api.pmMessages(
        convId: _convId,
        userId: _convId == 0 ? peer.id : 0,
        limit: pageSize,
      );
      if (_disposed) return;
      if (page.convId > 0) _convId = page.convId;
      final other = page.other;
      if (other != null) peer = other;
      store.merge(page.list.map(_fromServer));
      hasMoreBefore = page.hasMoreBefore;
      unread = page.unread;
      loading = false;
      _notify();
      await _markRead();
    } catch (error) {
      if (_disposed) return;
      loadError = _messageOf(error);
      loading = false;
      _notify();
    }
  }

  /// 上滑到顶补更早一页；已有 WS 消息按 id 去重，不受影响。
  Future<void> loadOlder() async {
    if (loadingOlder || !hasMoreBefore) return;
    final messages = store.messages;
    if (messages.isEmpty) return;
    final oldest = messages.first.id;
    loadingOlder = true;
    olderError = null;
    _notify();
    try {
      final page = await api.pmMessages(
        convId: _convId,
        beforeId: oldest,
        limit: pageSize,
      );
      if (_disposed) return;
      store.merge(page.list.map(_fromServer));
      hasMoreBefore = page.hasMoreBefore && page.list.isNotEmpty;
    } catch (error) {
      if (_disposed) return;
      olderError = _messageOf(error);
    }
    loadingOlder = false;
    _notify();
  }

  Future<void> sendText(String text, {SocialMessage? quote}) async {
    final content = text.trim();
    if (content.isEmpty || (_convId == 0 && peer.id <= 0)) return;
    final pending = store.addPending(
      clientMsgId: newClientMsgId('p'),
      userId: myId,
      nickname: myNickname,
      avatar: myAvatar,
      content: content,
      createdAt: _nowText(),
      quoteId: quote?.id ?? 0,
      quoteNickname: quote?.nickname ?? '',
      quoteContent: quote?.preview ?? '',
    );
    _notify();
    await _deliver(pending);
  }

  Future<void> sendImage(File file, {SocialMessage? quote}) async {
    if (_convId == 0 && peer.id <= 0) return;
    final pending = store.addPending(
      clientMsgId: newClientMsgId('p'),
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
    final maxMb = ServerConfig.imageMaxMb;
    if (file.lengthSync() > maxMb * 1024 * 1024) {
      if (store.markFailed(pending.clientMsgId, '图片不能超过 $maxMb MB')) _notify();
      return;
    }
    await _uploadThenDeliver(pending, file);
  }

  /// 发视频：上传拿地址后走 WS；开关/大小/时长由服务端校验，失败留在气泡上重试。
  Future<void> sendVideo(
    File file, {
    int durationSeconds = 0,
    SocialMessage? quote,
  }) async {
    if (_convId == 0 && peer.id <= 0) return;
    final pending = store.addPending(
      clientMsgId: newClientMsgId('p'),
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

  Future<String?> recall(int id) async {
    try {
      await api.pmRecall(id);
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
          convId: _convId,
          toUser: _convId == 0 ? peer.id : 0,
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
          quoteId: pending.quoteId,
        ),
      );
      if (ack.id <= 0) {
        store.markFailed(pending.clientMsgId, '服务端没有返回消息 id');
      } else {
        // 首次私聊的响应里才有 conv_id；后面翻历史/发送都改用它。
        if (ack.convId > 0) _convId = ack.convId;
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
      // 群撤回带 group_id，私聊带 conv_id；不是当前会话就忽略。
      if (event.convId <= 0 || event.convId != _convId) return;
      if (store.markRecalled(event.messageId)) _notify();
      return;
    }
    if (event is! PmMessageEvent) return;
    if (event.convId <= 0 || event.convId != _convId || event.id <= 0) return;
    // 自己的消息走本地乐观链路；服务端也不会回推给自己。
    if (event.fromUser == myId) return;
    store.merge([_fromEvent(event)]);
    _notify();
    if (!loading) _scheduleRead();
  }

  void _onState(RealtimeState state) {
    _connectionState = state;
    _notify();
  }

  SocialMessage _fromServer(PmMessage message) {
    final mine = message.mine || message.userId == myId;
    return SocialMessage(
      id: message.id,
      groupId: message.convId,
      userId: mine ? myId : (message.userId > 0 ? message.userId : peer.id),
      nickname: mine ? myNickname : peer.displayName,
      avatar: mine ? myAvatar : peer.avatar,
      msgType: message.msgType,
      content: message.content,
      image: message.image,
      imageW: message.imageW,
      imageH: message.imageH,
      video: message.video,
      videoW: message.videoW,
      videoH: message.videoH,
      videoDuration: message.videoDuration,
      at: const [],
      quoteId: 0,
      quoteNickname: '',
      quoteContent: '',
      isRecalled: message.isRecalled,
      createdAt: message.createdAt,
      timeText: '',
    );
  }

  SocialMessage _fromEvent(PmMessageEvent event) => SocialMessage(
    id: event.id,
    groupId: event.convId,
    userId: event.fromUser,
    nickname: event.nickname.isNotEmpty ? event.nickname : peer.displayName,
    avatar: peer.avatar,
    msgType: event.msgType,
    content: event.content,
    image: event.image,
    imageW: event.imageW,
    imageH: event.imageH,
    video: event.video,
    videoW: event.videoW,
    videoH: event.videoH,
    videoDuration: event.videoDuration,
    at: const [],
    quoteId: 0,
    quoteNickname: '',
    quoteContent: '',
    isRecalled: false,
    createdAt: event.createdAt,
    timeText: '',
  );

  void _scheduleRead() {
    _readTimer?.cancel();
    _readTimer = Timer(const Duration(milliseconds: 800), _markRead);
  }

  Future<void> _markRead() async {
    if (_convId <= 0) return;
    try {
      await api.pmRead(convId: _convId, lastId: store.maxId);
      unread = 0;
      if (!_disposed) await _onRead?.call(_convId);
    } catch (_) {
      // 已读失败不打断聊天；下次进会话或列表刷新会再上报。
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
