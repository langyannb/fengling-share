import 'dart:math' as math;

import '../models/social.dart';

/// 乐观发送的状态：pending（气泡已出现、等回执）→ sent（换成真实消息）
/// 或 failed（标红，可在气泡上点重试 → pending）。
enum SendStatus { pending, sent, failed }

/// 还没被服务端确认的消息。图片先在本地气泡里展示，上传完再发。
class PendingMessage {
  const PendingMessage({
    required this.clientMsgId,
    required this.seq,
    required this.userId,
    required this.nickname,
    this.avatar = '',
    this.content = '',
    this.localImagePath = '',
    this.image = '',
    this.imageW = 0,
    this.imageH = 0,
    this.localVideoPath = '',
    this.video = '',
    this.videoW = 0,
    this.videoH = 0,
    this.videoDuration = 0,
    this.videoSize = 0,
    this.createdAt = '',
    this.at = const [],
    this.quoteId = 0,
    this.quoteNickname = '',
    this.quoteContent = '',
    this.status = SendStatus.pending,
    this.error = '',
  });

  final String clientMsgId;

  /// 发出顺序；服务端消息按 id 排，pending 统一排最后，避免列表乱跳。
  final int seq;
  final int userId;
  final String nickname;
  final String avatar;
  final String content;
  final String localImagePath;
  final String image;
  final int imageW;
  final int imageH;
  final String localVideoPath;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final int videoSize;
  final String createdAt;

  /// 待发送的 @ 用户 id（0 表示所有人）；回复引用与本地气泡渲染同源。
  final List<int> at;
  final int quoteId;
  final String quoteNickname;
  final String quoteContent;
  final SendStatus status;
  final String error;

  bool get isImage => localImagePath.isNotEmpty || image.isNotEmpty;

  bool get isVideo => localVideoPath.isNotEmpty || video.isNotEmpty;

  PendingMessage copyWith({
    String? image,
    int? imageW,
    int? imageH,
    String? video,
    int? videoW,
    int? videoH,
    int? videoDuration,
    int? videoSize,
    SendStatus? status,
    String? error,
  }) => PendingMessage(
    clientMsgId: clientMsgId,
    seq: seq,
    userId: userId,
    nickname: nickname,
    avatar: avatar,
    content: content,
    localImagePath: localImagePath,
    image: image ?? this.image,
    imageW: imageW ?? this.imageW,
    imageH: imageH ?? this.imageH,
    localVideoPath: localVideoPath,
    video: video ?? this.video,
    videoW: videoW ?? this.videoW,
    videoH: videoH ?? this.videoH,
    videoDuration: videoDuration ?? this.videoDuration,
    videoSize: videoSize ?? this.videoSize,
    createdAt: createdAt,
    at: at,
    quoteId: quoteId,
    quoteNickname: quoteNickname,
    quoteContent: quoteContent,
    status: status ?? this.status,
    error: error ?? this.error,
  );
}

/// 列表里的一行：要么是服务端消息，要么是待确认的本地消息。
class ChatEntry {
  const ChatEntry._(this.message, this.pending);

  const ChatEntry.sent(SocialMessage message) : this._(message, null);

  const ChatEntry.pending(PendingMessage pending) : this._(null, pending);

  final SocialMessage? message;
  final PendingMessage? pending;

  bool get isPending => pending != null;

  /// 服务端 id；pending 为 0。
  int get id => message?.id ?? 0;

  String get clientMsgId => pending?.clientMsgId ?? '';

  SendStatus get status => pending?.status ?? SendStatus.sent;
}

/// 消息合并：按 id 去重 + 升序，pending 永远在末尾（按 seq）。
///
/// WS 推送、HTTP 补拉、分页加载都可能重叠或乱序，所有入口都走这里。
class ChatStore {
  final Map<int, SocialMessage> _sent = {};
  final List<PendingMessage> _pending = [];
  int _seq = 0;

  List<ChatEntry> get entries {
    final sent = _sent.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    final pending = [..._pending]..sort((a, b) => a.seq.compareTo(b.seq));
    return [
      for (final message in sent) ChatEntry.sent(message),
      for (final message in pending) ChatEntry.pending(message),
    ];
  }

  List<SocialMessage> get messages => _sent.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  int get maxId => _sent.isEmpty ? 0 : _sent.keys.reduce(math.max);

  int get pendingCount => _pending.length;

  bool containsId(int id) => _sent.containsKey(id);

  /// 合并一页/一条服务端消息，返回新增条数。同 id 覆盖（撤回后的空内容要生效）。
  int merge(Iterable<SocialMessage> incoming) {
    var added = 0;
    for (final message in incoming) {
      if (message.id <= 0) continue;
      if (!_sent.containsKey(message.id)) added++;
      _sent[message.id] = message;
    }
    return added;
  }

  /// 实时撤回：只把已存在的一条标成撤回；未知 id 返回 false，不崩。
  bool markRecalled(int id) {
    final message = _sent[id];
    if (message == null) return false;
    _sent[id] = message.copyWith(isRecalled: true);
    return true;
  }

  PendingMessage addPending({
    required String clientMsgId,
    required int userId,
    required String nickname,
    String avatar = '',
    String content = '',
    String localImagePath = '',
    String image = '',
    int imageW = 0,
    int imageH = 0,
    String localVideoPath = '',
    String video = '',
    int videoW = 0,
    int videoH = 0,
    int videoDuration = 0,
    int videoSize = 0,
    String createdAt = '',
    List<int> at = const [],
    int quoteId = 0,
    String quoteNickname = '',
    String quoteContent = '',
  }) {
    _seq++;
    final pending = PendingMessage(
      clientMsgId: clientMsgId,
      seq: _seq,
      userId: userId,
      nickname: nickname,
      avatar: avatar,
      content: content,
      localImagePath: localImagePath,
      image: image,
      imageW: imageW,
      imageH: imageH,
      localVideoPath: localVideoPath,
      video: video,
      videoW: videoW,
      videoH: videoH,
      videoDuration: videoDuration,
      videoSize: videoSize,
      createdAt: createdAt,
      at: at,
      quoteId: quoteId,
      quoteNickname: quoteNickname,
      quoteContent: quoteContent,
    );
    _pending.add(pending);
    return pending;
  }

  /// 上传完成：把地址与尺寸写回本地气泡（仍然 pending，等发送回执）。
  bool updatePending(PendingMessage next) {
    final index =
        _pending.indexWhere((item) => item.clientMsgId == next.clientMsgId);
    if (index < 0) return false;
    _pending[index] = next;
    return true;
  }

  PendingMessage? pendingOf(String clientMsgId) {
    for (final item in _pending) {
      if (item.clientMsgId == clientMsgId) return item;
    }
    return null;
  }

  bool markFailed(String clientMsgId, String error) {
    final index =
        _pending.indexWhere((item) => item.clientMsgId == clientMsgId);
    if (index < 0) return false;
    _pending[index] = _pending[index].copyWith(
      status: SendStatus.failed,
      error: error,
    );
    return true;
  }

  bool markPending(String clientMsgId) {
    final index =
        _pending.indexWhere((item) => item.clientMsgId == clientMsgId);
    if (index < 0) return false;
    _pending[index] = _pending[index].copyWith(
      status: SendStatus.pending,
      error: '',
    );
    return true;
  }

  /// 回执到了：pending 换成同 id 的服务端消息。
  bool markSent(
    String clientMsgId, {
    required int id,
    String createdAt = '',
  }) {
    final index =
        _pending.indexWhere((item) => item.clientMsgId == clientMsgId);
    if (index < 0) return false;
    final pending = _pending.removeAt(index);
    if (id > 0) {
      _sent[id] = SocialMessage(
        id: id,
        groupId: 0,
        userId: pending.userId,
        nickname: pending.nickname,
        avatar: pending.avatar,
        msgType: pending.isVideo ? 'video' : '',
        content: pending.content,
        image: pending.image,
        imageW: pending.imageW,
        imageH: pending.imageH,
        video: pending.video,
        videoW: pending.videoW,
        videoH: pending.videoH,
        videoDuration: pending.videoDuration,
        at: pending.at,
        quoteId: pending.quoteId,
        quoteNickname: pending.quoteNickname,
        quoteContent: pending.quoteContent,
        isRecalled: false,
        createdAt:
            createdAt.isNotEmpty ? createdAt : pending.createdAt,
        timeText: '',
      );
    }
    return true;
  }

  /// 撤回后不删行：把内容清空、标记 is_recalled，列表不跳动。
  bool recall(int id) {
    final message = _sent[id];
    if (message == null) return false;
    _sent[id] = SocialMessage(
      id: message.id,
      groupId: message.groupId,
      userId: message.userId,
      nickname: message.nickname,
      avatar: message.avatar,
      msgType: message.msgType,
      content: '',
      image: '',
      imageW: 0,
      imageH: 0,
      video: '',
      videoW: 0,
      videoH: 0,
      videoDuration: 0,
      at: const [],
      quoteId: message.quoteId,
      quoteNickname: '',
      quoteContent: '',
      isRecalled: true,
      createdAt: message.createdAt,
      timeText: message.timeText,
    );
    return true;
  }
}

/// `client_msg_id`：≤64 字符，时间 + 随机后缀，重试时保持不变。
/// 前缀区分群聊（g）/ 私聊（p），服务端只要求唯一。
String newClientMsgId([String prefix = 'g']) {
  final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final salt = math.Random().nextInt(1 << 30).toRadixString(36);
  return '$prefix-$stamp-$salt';
}
