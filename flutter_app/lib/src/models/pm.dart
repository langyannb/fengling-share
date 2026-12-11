/// 私聊模型（契约 `openapi/paths/profile-pm.yaml`：pm_conversations /
/// pm_messages / pm_send / pm_read / pm_recall）。
///
/// 字段与旧 Kotlin `PmPeer`/`PmMessage`/`PmConversation` 对齐；消息本身不带
/// 昵称/头像，渲染时从会话对方 [PmPeer] 补。
library;

/// 私聊里的对方（`pm_conversations.list[].user` / `pm_messages.other`）。
class PmPeer {
  const PmPeer({
    required this.id,
    this.username = '',
    this.nickname = '',
    this.avatar = '',
    this.tags = const [],
  });

  final int id;
  final String username;
  final String nickname;
  final String avatar;
  final List<String> tags;

  String get displayName => nickname.trim().isNotEmpty
      ? nickname
      : (username.trim().isNotEmpty ? username : '用户$id');

  String get initial {
    final name = displayName.trim();
    return name.isEmpty ? '铃' : name.substring(0, 1);
  }
}

/// `pm_messages` 里的消息（`mine` 是服务端算好的「是不是我发的」）。
class PmMessage {
  const PmMessage({
    required this.id,
    required this.convId,
    required this.userId,
    required this.toUser,
    this.content = '',
    this.image = '',
    this.imageW = 0,
    this.imageH = 0,
    this.video = '',
    this.videoW = 0,
    this.videoH = 0,
    this.videoDuration = 0,
    this.msgType = '',
    this.isRecalled = false,
    this.mine = false,
    this.createdAt = '',
  });

  final int id;
  final int convId;
  final int userId;
  final int toUser;
  final String content;
  final String image;
  final int imageW;
  final int imageH;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final String msgType;
  final bool isRecalled;
  final bool mine;
  final String createdAt;

  bool get hasImage => image.isNotEmpty;

  /// 老服务端图片消息的 msg_type 也是空串，视频靠 video 字段兜底。
  bool get isVideo =>
      msgType == 'video' || (msgType.isEmpty && video.isNotEmpty);

  /// 会话列表摘要；与群列表 `SocialLastMessage.summary` 同一套文案。
  String get summary {
    if (isRecalled) return '已撤回';
    if (content.trim().isNotEmpty) return content;
    if (hasImage) return '[图片]';
    if (isVideo) return '[视频]';
    return '';
  }
}

/// `pm_conversations` 的一行。
class PmConversation {
  const PmConversation({
    required this.convId,
    required this.peer,
    this.last,
    this.lastTime = '',
    this.unread = 0,
    this.firstUnreadId = 0,
  });

  final int convId;
  final PmPeer peer;
  final PmMessage? last;
  final String lastTime;
  final int unread;
  final int firstUnreadId;

  PmConversation copyWith({int? unread, int? firstUnreadId}) => PmConversation(
    convId: convId,
    peer: peer,
    last: last,
    lastTime: lastTime,
    unread: unread ?? this.unread,
    firstUnreadId: firstUnreadId ?? this.firstUnreadId,
  );
}

/// `pm_conversations`：`data = {list, total_unread}`。
class PmConversationPage {
  const PmConversationPage({required this.list, required this.totalUnread});

  final List<PmConversation> list;
  final int totalUnread;
}

/// `pm_messages`：`data = {conv_id, other, list, has_more_before, unread,
/// first_unread_id, my_id}`；首次私聊（传 user_id）时 conv_id 才从 0 变成真实值。
class PmMessagesPage {
  const PmMessagesPage({
    required this.convId,
    required this.other,
    required this.list,
    required this.hasMoreBefore,
    required this.unread,
    required this.firstUnreadId,
    required this.myId,
  });

  final int convId;
  final PmPeer? other;
  final List<PmMessage> list;
  final bool hasMoreBefore;
  final int unread;
  final int firstUnreadId;
  final int myId;
}
