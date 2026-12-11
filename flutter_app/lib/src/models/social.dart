/// 群组 / 群消息模型（`openapi/components/schemas/social.yaml`）。
///
/// 服务端字段类型不稳定（id 可能是字符串、布尔是 0/1），解析全部走 `parsers.dart`。
library;

/// 群列表里的最后一条未撤回消息（`SocialLastMessage`）。
class SocialLastMessage {
  const SocialLastMessage({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.content,
    required this.image,
    required this.msgType,
    required this.video,
    required this.createdAt,
  });

  final int id;
  final int userId;
  final String nickname;
  final String content;
  final String image;
  final String msgType;
  final String video;
  final String createdAt;

  /// 列表里的一行摘要：图片/视频/文字各一句，系统消息原样。
  String get summary {
    if (content.trim().isNotEmpty) return content;
    if (image.isNotEmpty) return '[图片]';
    if (video.isNotEmpty) return '[视频]';
    return '';
  }
}

/// `social_group_public()`（用于 social_groups / social_group）。
class SocialGroup {
  const SocialGroup({
    required this.id,
    required this.name,
    required this.icon,
    required this.description,
    required this.notice,
    required this.memberCount,
    required this.isMember,
    required this.messageCount,
    required this.sortOrder,
    required this.allMuted,
    required this.muted,
    required this.unread,
    required this.firstUnreadId,
    required this.lastMessage,
    required this.lastTime,
    required this.atMe,
    required this.atAll,
  });

  final int id;
  final String name;
  final String icon;
  final String description;
  final String notice;
  final int memberCount;
  final int isMember;
  final int messageCount;
  final int sortOrder;
  final int allMuted;
  final int muted;
  final int unread;
  final int firstUnreadId;
  final SocialLastMessage? lastMessage;
  final String lastTime;
  final int atMe;
  final int atAll;

  bool get joined => isMember == 1;

  /// 只有成员才能发言；全体禁言时管理员仍可发（客户端不知道角色，由服务端拦）。
  bool get canSpeak => joined && allMuted == 0;
}

/// `social_msg_public()`。
class SocialMessage {
  const SocialMessage({
    required this.id,
    required this.groupId,
    required this.userId,
    required this.nickname,
    required this.avatar,
    required this.msgType,
    required this.content,
    required this.image,
    required this.imageW,
    required this.imageH,
    required this.video,
    required this.videoW,
    required this.videoH,
    required this.videoDuration,
    required this.at,
    required this.quoteId,
    required this.quoteNickname,
    required this.quoteContent,
    required this.isRecalled,
    required this.createdAt,
    required this.timeText,
  });

  final int id;
  final int groupId;
  final int userId;
  final String nickname;
  final String avatar;
  final String msgType;
  final String content;
  final String image;
  final int imageW;
  final int imageH;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final List<int> at;
  final int quoteId;
  final String quoteNickname;
  final String quoteContent;
  final bool isRecalled;
  final String createdAt;

  /// 服务端给的 HH:MM；实时帧没有这个字段，从 createdAt 兜底。
  final String timeText;

  bool get isSystem => msgType == 'system';
  bool get isVideo => msgType == 'video';
  bool get hasImage => image.isNotEmpty;

  /// 是否 @ 了我（0 表示所有人）。
  bool atMe(int myId) => at.contains(0) || (myId > 0 && at.contains(myId));

  String get displayTime => timeText.isNotEmpty
      ? timeText
      : (createdAt.length >= 16 ? createdAt.substring(11, 16) : '');

  /// 单行预览（列表摘要 / 引用块）：文字优先，其次图片、视频。
  String get preview => content.trim().isNotEmpty
      ? content
      : hasImage
      ? '[图片]'
      : isVideo
      ? '[视频]'
      : '';

  /// 实时撤回只改撤回位；列表（ChatStore.entries）据此把这条从列表里滤掉。
  SocialMessage copyWith({bool? isRecalled}) => SocialMessage(
        id: id,
        groupId: groupId,
        userId: userId,
        nickname: nickname,
        avatar: avatar,
        msgType: msgType,
        content: content,
        image: image,
        imageW: imageW,
        imageH: imageH,
        video: video,
        videoW: videoW,
        videoH: videoH,
        videoDuration: videoDuration,
        at: at,
        quoteId: quoteId,
        quoteNickname: quoteNickname,
        quoteContent: quoteContent,
        isRecalled: isRecalled ?? this.isRecalled,
        createdAt: createdAt,
        timeText: timeText,
      );
}

/// `social_messages` 的一页。
class SocialMessagesPage {
  const SocialMessagesPage({
    required this.list,
    required this.hasMore,
    required this.hasMoreBefore,
    required this.unread,
    required this.firstUnreadId,
    required this.myId,
  });

  final List<SocialMessage> list;
  final bool hasMore;
  final bool hasMoreBefore;
  final int unread;
  final int firstUnreadId;
  final int myId;
}

/// `social_send` 成功后的回执。
class SentMessage {
  const SentMessage({
    required this.id,
    required this.createdAt,
    required this.atAll,
    required this.quoteId,
  });

  final int id;
  final String createdAt;
  final int atAll;
  final int quoteId;
}

/// `social_image_upload` 成功后的地址与**压缩前原图**尺寸。
class UploadedImage {
  const UploadedImage({
    required this.url,
    required this.width,
    required this.height,
  });

  final String url;
  final int width;
  final int height;
}

/// 群列表时间列：今天只显示 HH:MM，其余显示 MM-DD；空串原样返回。
String formatGroupTime(String raw, {DateTime? now}) {
  if (raw.length < 16) return raw;
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  if (parsed == null) return raw.substring(11, 16);
  final current = now ?? DateTime.now();
  if (parsed.year == current.year &&
      parsed.month == current.month &&
      parsed.day == current.day) {
    return raw.substring(11, 16);
  }
  return raw.substring(5, 10);
}

/// `social_group_members` 列表项：user_brief + 群角色 + 禁言状态。
///
/// `role` 是**群角色**（owner/admin/member），全站角色在 [globalRole]。
class SocialGroupMember {
  const SocialGroupMember({
    required this.id,
    required this.username,
    required this.nickname,
    required this.avatar,
    required this.role,
    required this.globalRole,
    required this.isAdmin,
    required this.joinedAt,
    required this.muted,
    required this.muteLeft,
    required this.muteReason,
  });

  final int id;
  final String username;
  final String nickname;
  final String avatar;
  final String role;
  final String globalRole;
  final int isAdmin;
  final String joinedAt;
  final int muted;
  final String muteLeft;
  final String muteReason;

  String get displayName => nickname.trim().isNotEmpty ? nickname : username;

  bool get isOwner => role == 'owner';
  bool get isGroupAdmin => role == 'owner' || role == 'admin';
  bool get isSiteAdmin => isAdmin == 1 || globalRole == 'admin';
  bool get mutedNow => muted == 1;
}

/// `social_group_members` 的一页。
class SocialGroupMembersPage {
  const SocialGroupMembersPage({
    required this.list,
    required this.page,
    required this.pageSize,
    required this.total,
    required this.isMember,
    required this.memberCount,
  });

  final List<SocialGroupMember> list;
  final int page;
  final int pageSize;
  final int total;
  final int isMember;
  final int memberCount;

  bool get hasMore => page * pageSize < total;
}

/// `GroupImage`：群相册的一项（未撤回且有图的群消息）。
class GroupImage {
  const GroupImage({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.username,
    required this.avatar,
    required this.image,
    required this.imageW,
    required this.imageH,
    required this.createdAt,
  });

  final int id;
  final int userId;
  final String nickname;
  final String username;
  final String avatar;
  final String image;
  final int imageW;
  final int imageH;
  final String createdAt;
}

/// `social_group_images` 的一页。
class GroupImagesPage {
  const GroupImagesPage({
    required this.list,
    required this.page,
    required this.pageSize,
    required this.total,
    required this.hasMore,
  });

  final List<GroupImage> list;
  final int page;
  final int pageSize;
  final int total;
  final bool hasMore;
}

/// `video_config`：客户端视频开关与大小上限。
class VideoConfig {
  const VideoConfig({required this.enabled, required this.maxMb});

  final int enabled;
  final int maxMb;

  bool get isEnabled => enabled == 1;
}

/// `social_video_upload` 成功后的地址与元数据。
class UploadedVideo {
  const UploadedVideo({
    required this.url,
    required this.size,
    required this.width,
    required this.height,
    required this.duration,
    required this.cleaned,
  });

  final String url;
  final int size;
  final int width;
  final int height;
  final int duration;
  final int cleaned;
}
