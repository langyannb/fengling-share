import '../network/json_convert.dart';
import 'app_detail.dart';
import 'app_item.dart';
import 'auth.dart';
import 'banner.dart';
import 'category.dart';
import 'comment.dart';
import 'contributor.dart';
import 'link_target.dart';
import 'lottery.dart';
import 'notification.dart';
import 'pan_link.dart';
import 'pm.dart';
import 'points.dart';
import 'rewards.dart';
import 'social.dart';
import 'user.dart';
import 'version_info.dart';

// 手工映射而不是 json_serializable：后端字段类型不稳定，解析逻辑集中在这里，
// 每个歧义字段都走 JsonConvert。模型只负责结构。

Category parseCategory(Map<String, dynamic> json) => Category(
  id: JsonConvert.intOr(json['id']),
  parentId: JsonConvert.intOr(json['parent_id']),
  name: JsonConvert.asString(json['name']),
  color: JsonConvert.asString(json['color']),
  icon: JsonConvert.asString(json['icon']),
  sortOrder: JsonConvert.intOr(json['sort_order']),
  createdAt: JsonConvert.asString(json['created_at']),
);

AppItem parseAppItem(Map<String, dynamic> json) => AppItem(
  id: JsonConvert.intOr(json['id']),
  categoryId: JsonConvert.asInt(json['category_id']),
  name: JsonConvert.asString(json['name']),
  icon: JsonConvert.asString(json['icon']),
  version: JsonConvert.asString(json['version']),
  description: JsonConvert.asStringOrNull(json['description']),
  screenshots: JsonConvert.asStringList(json['screenshots']),
  contributorQq: JsonConvert.asStringOrNull(json['contributor_qq']),
  packageName: JsonConvert.asString(json['package_name']),
  apkUrl: JsonConvert.asStringOrNull(json['apk_url']),
  downloadCount: JsonConvert.intOr(json['download_count']),
  rating: JsonConvert.asDouble(json['rating']) ?? 0,
  sortOrder: JsonConvert.intOr(json['sort_order']),
  isActive: JsonConvert.intOr(json['is_active']),
  createdAt: JsonConvert.asString(json['created_at']),
  updatedAt: JsonConvert.asString(json['updated_at']),
  packId: JsonConvert.asInt(json['pack_id']),
  isTop: JsonConvert.intOr(json['is_top']),
  isFeatured: JsonConvert.intOr(json['is_featured']),
  releaseDate: JsonConvert.asString(json['release_date']),
  isNew: JsonConvert.intOr(json['is_new']),
  newUntil: JsonConvert.asStringOrNull(json['new_until']),
  categoryName: JsonConvert.asStringOrNull(json['category_name']),
  categoryColor: JsonConvert.asStringOrNull(json['category_color']),
);

Banner parseBanner(Map<String, dynamic> json) => Banner(
  id: JsonConvert.intOr(json['id']),
  image: JsonConvert.asString(json['image']),
  title: JsonConvert.asString(json['title']),
  appId: JsonConvert.asInt(json['app_id']),
  url: JsonConvert.asString(json['url']),
  sortOrder: JsonConvert.intOr(json['sort_order']),
  isActive: JsonConvert.intOr(json['is_active']),
  createdAt: JsonConvert.asString(json['created_at']),
  appName: JsonConvert.asStringOrNull(json['app_name']),
);

PanLink parsePanLink(Map<String, dynamic> json) => PanLink(
  id: JsonConvert.intOr(json['id']),
  panType: JsonConvert.asString(json['pan_type']),
  label: JsonConvert.asString(json['label']),
  url: JsonConvert.asString(json['url']),
  password: JsonConvert.asString(json['password']),
);

/// `id` 在契约里是 [int, string]；password 可能是 ""，也可能是数字。
LinkTarget parseLinkTarget(Map<String, dynamic> json) => LinkTarget(
  url: JsonConvert.asString(json['url']),
  password: JsonConvert.asString(json['password']),
);

/// `app_detail`：对象里再嵌 pan_links / pack_items / parent_pack。三者缺失或
/// 类型不对一律当空（契约 §3.2 说它们是数组/对象，但线上老数据不保证）。
AppDetail parseAppDetail(Map<String, dynamic> json) {
  final parent = JsonConvert.asMap(json['parent_pack']);
  return AppDetail(
    app: parseAppItem(json),
    panLinks: [
      for (final item in _objectList(json['pan_links'])) parsePanLink(item),
    ],
    packItems: [
      for (final item in _objectList(json['pack_items'])) parsePackItem(item),
    ],
    parentPack: parent == null ? null : parseParentPack(parent),
  );
}

PackItem parsePackItem(Map<String, dynamic> json) => PackItem(
  id: JsonConvert.intOr(json['id']),
  name: JsonConvert.asString(json['name']),
  icon: JsonConvert.asString(json['icon']),
  version: JsonConvert.asString(json['version']),
  downloadCount: JsonConvert.intOr(json['download_count']),
);

ParentPack parseParentPack(Map<String, dynamic> json) => ParentPack(
  id: JsonConvert.intOr(json['id']),
  name: JsonConvert.asString(json['name']),
  icon: JsonConvert.asString(json['icon']),
);

/// `comments.list[]`：rating 未评分时为 null，不能按 0 处理（0 不是合法分）。
AppComment parseAppComment(Map<String, dynamic> json) => AppComment(
  id: JsonConvert.intOr(json['id']),
  userId: JsonConvert.intOr(json['user_id']),
  nickname: JsonConvert.asString(json['nickname']),
  avatar: JsonConvert.asString(json['avatar']),
  rating: JsonConvert.asInt(json['rating']),
  content: JsonConvert.asString(json['content']),
  createdAt: JsonConvert.asString(json['created_at']),
);

/// `comments`：`data = {list, total, avg_rating, my_comment}`。
AppCommentPage parseAppCommentPage(Map<String, dynamic> json) {
  final mine = JsonConvert.asMap(json['my_comment']);
  return AppCommentPage(
    list: [for (final item in _objectList(json['list'])) parseAppComment(item)],
    total: JsonConvert.intOr(json['total']),
    avgRating: JsonConvert.asDouble(json['avg_rating']) ?? 0,
    myComment: mine == null ? null : parseAppComment(mine),
  );
}

List<Map<String, dynamic>> _objectList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      JsonConvert.asMap(item) ?? const <String, dynamic>{},
  ];
}

VersionInfo parseVersionInfo(Map<String, dynamic> json) => VersionInfo(
  version: JsonConvert.asString(json['version']),
  url: JsonConvert.asString(json['url']),
  updateLog: JsonConvert.asString(json['update_log']),
  updateMode: JsonConvert.asString(json['update_mode']),
  forceUpdate: JsonConvert.asInt(json['force_update']),
  sizeMb: JsonConvert.asDouble(json['size_mb']),
  releaseDate: JsonConvert.asStringOrNull(json['release_date']),
  apks: _parseApkArtifacts(json['apks']),
);

/// 缺失返回 null，空数组保留为空列表：两者在选包逻辑里含义不同。
List<ApkArtifact>? _parseApkArtifacts(Object? value) {
  if (value is! List) return null;
  return [
    for (final map
        in value.map(JsonConvert.asMap).whereType<Map<String, dynamic>>())
      ApkArtifact(
        abi: JsonConvert.asString(map['abi']).trim(),
        url: JsonConvert.asString(map['url']).trim(),
        size: JsonConvert.asInt(map['size']),
        sha256: _nullIfEmpty(JsonConvert.asStringOrNull(map['sha256'])),
      ),
  ];
}

String? _nullIfEmpty(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}

User parseUser(Map<String, dynamic> json) => User(
  id: JsonConvert.intOr(json['id']),
  username: JsonConvert.asString(json['username']),
  nickname: JsonConvert.asString(json['nickname']),
  email: JsonConvert.asString(json['email']),
  emailVerified: JsonConvert.intOr(json['email_verified']),
  avatar: JsonConvert.asString(json['avatar']),
  bio: JsonConvert.asString(json['bio']),
  role: _roleOrUser(json['role']),
  isActive: JsonConvert.intOr(json['is_active'], 1),
  createdAt: JsonConvert.asString(json['created_at']),
  tags: JsonConvert.asStringList(json['tags']),
);

String _roleOrUser(Object? value) {
  final role = JsonConvert.asString(value).trim();
  return role.isEmpty ? 'user' : role;
}

Contributor parseContributor(Map<String, dynamic> json) => Contributor(
  id: JsonConvert.intOr(json['id']),
  avatar: JsonConvert.asString(json['avatar']),
  name: JsonConvert.asString(json['name']),
  bio: JsonConvert.asString(json['bio']),
  appNames: JsonConvert.asStringList(json['app_names']),
);

/// login / register：`data = {token, user}`。
AuthResult parseAuthResult(Map<String, dynamic> json) => AuthResult(
  token: JsonConvert.asString(json['token']),
  user: parseUser(JsonConvert.asMap(json['user']) ?? const {}),
);

/// `captcha`：image 可以是 data URI 或裸 base64。
Captcha parseCaptcha(Map<String, dynamic> json) => Captcha(
  token: JsonConvert.asString(json['token']),
  image: JsonConvert.asString(json['image']),
);

/// `email_verify`：`data = {user}`。
User parseWrappedUser(Map<String, dynamic> json) =>
    parseUser(JsonConvert.asMap(json['user']) ?? const {});

NoticeConfig parseNoticeConfig(Map<String, dynamic> json) => NoticeConfig(
  content: JsonConvert.asString(json['content']),
  mode: JsonConvert.asString(json['mode'], 'daily'),
  enabled: JsonConvert.intOr(json['enabled']),
);

AboutConfig parseAboutConfig(Map<String, dynamic> json) => AboutConfig(
  qqGroup: JsonConvert.asString(json['qq_group']),
  qqKey: JsonConvert.asString(json['qq_key']),
  qqUrl: JsonConvert.asString(json['qq_url']),
  qqChannel: JsonConvert.asString(json['qq_channel']),
  website: JsonConvert.asString(json['website']),
  github: JsonConvert.asString(json['github']),
  feedback: JsonConvert.asString(json['feedback']),
  donate: JsonConvert.asString(json['donate']),
  bannerText: JsonConvert.asString(json['banner_text']),
  bannerSub: JsonConvert.asString(json['banner_sub']),
);

SocialLastMessage parseSocialLastMessage(Map<String, dynamic> json) =>
    SocialLastMessage(
      id: JsonConvert.intOr(json['id']),
      userId: JsonConvert.intOr(json['user_id']),
      nickname: JsonConvert.asString(json['nickname']),
      content: JsonConvert.asString(json['content']),
      image: JsonConvert.asString(json['image']),
      msgType: JsonConvert.asString(json['msg_type']),
      video: JsonConvert.asString(json['video']),
      createdAt: JsonConvert.asString(json['created_at']),
    );

SocialGroup parseSocialGroup(Map<String, dynamic> json) {
  final last = JsonConvert.asMap(json['last_message']);
  return SocialGroup(
    id: JsonConvert.intOr(json['id']),
    name: JsonConvert.asString(json['name']),
    icon: JsonConvert.asString(json['icon']),
    description: JsonConvert.asString(json['description']),
    notice: JsonConvert.asString(json['notice']),
    memberCount: JsonConvert.intOr(json['member_count']),
    isMember: JsonConvert.intOr(json['is_member']),
    messageCount: JsonConvert.intOr(json['message_count']),
    sortOrder: JsonConvert.intOr(json['sort_order']),
    allMuted: JsonConvert.intOr(json['all_muted']),
    muted: JsonConvert.intOr(json['muted']),
    unread: JsonConvert.intOr(json['unread']),
    firstUnreadId: JsonConvert.intOr(json['first_unread_id']),
    lastMessage: last == null ? null : parseSocialLastMessage(last),
    lastTime: JsonConvert.asString(json['last_time']),
    atMe: JsonConvert.intOr(json['at_me']),
    atAll: JsonConvert.intOr(json['at_all']),
  );
}

SocialMessage parseSocialMessage(Map<String, dynamic> json) => SocialMessage(
  id: JsonConvert.intOr(json['id']),
  groupId: JsonConvert.intOr(json['group_id']),
  userId: JsonConvert.intOr(json['user_id']),
  nickname: JsonConvert.asString(json['nickname']),
  avatar: JsonConvert.asString(json['avatar']),
  msgType: JsonConvert.asString(json['msg_type']),
  content: JsonConvert.asString(json['content']),
  image: JsonConvert.asString(json['image']),
  imageW: JsonConvert.intOr(json['image_w']),
  imageH: JsonConvert.intOr(json['image_h']),
  video: JsonConvert.asString(json['video']),
  videoW: JsonConvert.intOr(json['video_w']),
  videoH: JsonConvert.intOr(json['video_h']),
  videoDuration: JsonConvert.intOr(json['video_duration']),
  at: [
    if (json['at'] is List)
      for (final item in json['at'] as List) JsonConvert.intOr(item),
  ],
  quoteId: JsonConvert.intOr(json['quote_id']),
  quoteNickname: JsonConvert.asString(json['quote_nickname']),
  quoteContent: JsonConvert.asString(json['quote_content']),
  isRecalled: JsonConvert.intOr(json['is_recalled']) == 1,
  createdAt: JsonConvert.asString(json['created_at']),
  timeText: JsonConvert.asString(json['time_text']),
);

/// `social_messages`：`data = {list, has_more, has_more_before, unread,
/// first_unread_id, my_id}`。
SocialMessagesPage parseSocialMessagesPage(Map<String, dynamic> json) =>
    SocialMessagesPage(
      list: [
        for (final item in _objectList(json['list'])) parseSocialMessage(item),
      ],
      hasMore: JsonConvert.asBool(json['has_more']),
      hasMoreBefore: JsonConvert.asBool(json['has_more_before']),
      unread: JsonConvert.intOr(json['unread']),
      firstUnreadId: JsonConvert.intOr(json['first_unread_id']),
      myId: JsonConvert.intOr(json['my_id']),
    );

SentMessage parseSentMessage(Map<String, dynamic> json) => SentMessage(
  id: JsonConvert.intOr(json['id']),
  createdAt: JsonConvert.asString(json['created_at']),
  atAll: JsonConvert.intOr(json['at_all']),
  quoteId: JsonConvert.intOr(json['quote_id']),
);

UploadedImage parseUploadedImage(Map<String, dynamic> json) => UploadedImage(
  url: JsonConvert.asString(json['url']),
  width: JsonConvert.intOr(json['width']),
  height: JsonConvert.intOr(json['height']),
);

SocialGroupMember parseSocialGroupMember(Map<String, dynamic> json) =>
    SocialGroupMember(
      id: JsonConvert.intOr(json['id']),
      username: JsonConvert.asString(json['username']),
      nickname: JsonConvert.asString(json['nickname']),
      avatar: JsonConvert.asString(json['avatar']),
      role: JsonConvert.asString(json['role'], 'member'),
      globalRole: JsonConvert.asString(json['global_role'], 'user'),
      isAdmin: JsonConvert.intOr(json['is_admin']),
      joinedAt: JsonConvert.asString(json['joined_at']),
      muted: JsonConvert.intOr(json['muted']),
      muteLeft: JsonConvert.asString(json['mute_left']),
      muteReason: JsonConvert.asString(json['mute_reason']),
    );

/// `social_group_members`：`data = {list, page, page_size, total, is_member,
/// member_count}`。
SocialGroupMembersPage parseSocialGroupMembersPage(Map<String, dynamic> json) =>
    SocialGroupMembersPage(
      list: [
        for (final item in _objectList(json['list']))
          parseSocialGroupMember(item),
      ],
      page: JsonConvert.intOr(json['page'], 1),
      pageSize: JsonConvert.intOr(json['page_size'], 30),
      total: JsonConvert.intOr(json['total']),
      isMember: JsonConvert.intOr(json['is_member']),
      memberCount: JsonConvert.intOr(json['member_count']),
    );

GroupImage parseGroupImage(Map<String, dynamic> json) => GroupImage(
  id: JsonConvert.intOr(json['id']),
  userId: JsonConvert.intOr(json['user_id']),
  nickname: JsonConvert.asString(json['nickname']),
  username: JsonConvert.asString(json['username']),
  avatar: JsonConvert.asString(json['avatar']),
  image: JsonConvert.asString(json['image']),
  imageW: JsonConvert.intOr(json['image_w']),
  imageH: JsonConvert.intOr(json['image_h']),
  createdAt: JsonConvert.asString(json['created_at']),
);

/// `social_group_images`：`data = {list, page, page_size, total, has_more}`。
GroupImagesPage parseGroupImagesPage(Map<String, dynamic> json) =>
    GroupImagesPage(
      list: [
        for (final item in _objectList(json['list'])) parseGroupImage(item),
      ],
      page: JsonConvert.intOr(json['page'], 1),
      pageSize: JsonConvert.intOr(json['page_size'], 30),
      total: JsonConvert.intOr(json['total']),
      hasMore: JsonConvert.asBool(json['has_more']),
    );

/// `pm_conversations.list[].user` / `pm_messages.other`。
PmPeer parsePmPeer(Map<String, dynamic> json) => PmPeer(
  id: JsonConvert.intOr(json['id']),
  username: JsonConvert.asString(json['username']),
  nickname: JsonConvert.asString(json['nickname']),
  avatar: JsonConvert.asString(json['avatar']),
  tags: JsonConvert.asStringList(json['tags']),
);

PmMessage parsePmMessage(Map<String, dynamic> json) => PmMessage(
  id: JsonConvert.intOr(json['id']),
  convId: JsonConvert.intOr(json['conv_id']),
  userId: JsonConvert.intOr(json['user_id']),
  toUser: JsonConvert.intOr(json['to_user']),
  content: JsonConvert.asString(json['content']),
  image: JsonConvert.asString(json['image']),
  imageW: JsonConvert.intOr(json['image_w']),
  imageH: JsonConvert.intOr(json['image_h']),
  video: JsonConvert.asString(json['video']),
  videoW: JsonConvert.intOr(json['video_w']),
  videoH: JsonConvert.intOr(json['video_h']),
  videoDuration: JsonConvert.intOr(json['video_duration']),
  msgType: JsonConvert.asString(json['msg_type']),
  isRecalled: JsonConvert.asBool(json['is_recalled']),
  mine: JsonConvert.asBool(json['mine']),
  createdAt: JsonConvert.asString(json['created_at']),
);

PmConversation parsePmConversation(Map<String, dynamic> json) {
  final user = JsonConvert.asMap(json['user']);
  final last = JsonConvert.asMap(json['last']);
  return PmConversation(
    convId: JsonConvert.intOr(json['conv_id']),
    peer: user == null ? const PmPeer(id: 0) : parsePmPeer(user),
    last: last == null ? null : parsePmMessage(last),
    lastTime: JsonConvert.asString(json['last_time']),
    unread: JsonConvert.intOr(json['unread']),
    firstUnreadId: JsonConvert.intOr(json['first_unread_id']),
  );
}

/// `pm_conversations`：`data = {list, total_unread}`。
PmConversationPage parsePmConversationPage(Map<String, dynamic> json) =>
    PmConversationPage(
      list: [
        for (final item in _objectList(json['list'])) parsePmConversation(item),
      ],
      totalUnread: JsonConvert.intOr(json['total_unread']),
    );

/// `pm_messages`：`data = {conv_id, other, list, has_more_before, unread,
/// first_unread_id, my_id}`。
PmMessagesPage parsePmMessagesPage(Map<String, dynamic> json) {
  final other = JsonConvert.asMap(json['other']);
  return PmMessagesPage(
    convId: JsonConvert.intOr(json['conv_id']),
    other: other == null ? null : parsePmPeer(other),
    list: [for (final item in _objectList(json['list'])) parsePmMessage(item)],
    hasMoreBefore: JsonConvert.asBool(json['has_more_before']),
    unread: JsonConvert.intOr(json['unread']),
    firstUnreadId: JsonConvert.intOr(json['first_unread_id']),
    myId: JsonConvert.intOr(json['my_id']),
  );
}

VideoConfig parseVideoConfig(Map<String, dynamic> json) => VideoConfig(
  enabled: JsonConvert.intOr(json['enabled']),
  maxMb: JsonConvert.intOr(json['max_mb']),
);

UploadedVideo parseUploadedVideo(Map<String, dynamic> json) => UploadedVideo(
  url: JsonConvert.asString(json['url']),
  size: JsonConvert.intOr(json['size']),
  width: JsonConvert.intOr(json['width']),
  height: JsonConvert.intOr(json['height']),
  duration: JsonConvert.intOr(json['duration']),
  cleaned: JsonConvert.intOr(json['cleaned']),
);

// ---------------- 通知 / 抽奖（M3d-2） ----------------

AppNotification parseNotification(Map<String, dynamic> json) => AppNotification(
  id: JsonConvert.intOr(json['id']),
  title: JsonConvert.asString(json['title']),
  content: JsonConvert.asString(json['content']),
  type: JsonConvert.asString(json['type']),
  link: JsonConvert.asString(json['link']),
  isRead: JsonConvert.asBool(json['is_read']),
  createdAt: JsonConvert.asString(json['created_at']),
);

NotificationPage parseNotificationPage(Map<String, dynamic> json) =>
    NotificationPage(
      list: [
        for (final item in _objectList(json['list'])) parseNotification(item),
      ],
      total: JsonConvert.intOr(json['total']),
      unread: JsonConvert.intOr(json['unread']),
      unreadByType: _intMap(json['unread_by_type']),
      page: JsonConvert.intOr(json['page'], 1),
      pageSize: JsonConvert.intOr(json['page_size'], 20),
    );

/// `{"pm": 2, "social": 5}`；不是对象就当空（旧服务端没有这个字段）。
Map<String, int> _intMap(Object? value) {
  final map = JsonConvert.asMap(value);
  if (map == null) return const {};
  return {
    for (final entry in map.entries) entry.key: JsonConvert.intOr(entry.value),
  };
}

LotteryWindowState? parseLotteryWindow(Object? value) {
  final json = JsonConvert.asMap(value);
  if (json == null) return null;
  return LotteryWindowState(
    open: JsonConvert.asBool(json['open']),
    reason: JsonConvert.asString(json['reason']),
    reasonText: JsonConvert.asString(json['reason_text']),
    text: JsonConvert.asString(json['text']),
    myAllowed: JsonConvert.asBool(json['my_allowed']),
  );
}

LotteryPrize parseLotteryPrize(Map<String, dynamic> json) => LotteryPrize(
  id: JsonConvert.intOr(json['id']),
  name: JsonConvert.asString(json['name']),
  cardType: JsonConvert.asString(json['card_type']),
  left: JsonConvert.intOr(json['left']),
  weight: JsonConvert.intOr(json['weight']),
);

LotteryInfo parseLotteryInfo(Map<String, dynamic> json) => LotteryInfo(
  enabled: JsonConvert.intOr(json['enabled']),
  title: JsonConvert.asString(json['title']),
  content: JsonConvert.asString(json['content']),
  perUserLimit: JsonConvert.intOr(json['per_user_limit']),
  myQuota: JsonConvert.intOr(json['my_quota']),
  myDrawn: JsonConvert.intOr(json['my_drawn']),
  dailyLimit: JsonConvert.intOr(json['daily_limit']),
  myTodayLeft: JsonConvert.intOr(json['my_today_left']),
  weekLimit: JsonConvert.intOr(json['week_limit']),
  myWeekLeft: JsonConvert.intOr(json['my_week_left']),
  cooldownSeconds: JsonConvert.intOr(json['cooldown_seconds']),
  cooldownLeft: JsonConvert.intOr(json['cooldown_left']),
  successText: JsonConvert.asString(json['success_text']),
  emptyText: JsonConvert.asString(json['empty_text']),
  showStock: JsonConvert.intOr(json['show_stock'], 1),
  prizes: [
    for (final item in _objectList(json['prizes'])) parseLotteryPrize(item),
  ],
  window: parseLotteryWindow(json['window']),
);

LotteryResult parseLotteryResult(Map<String, dynamic> json) => LotteryResult(
  drawId: JsonConvert.intOr(json['draw_id']),
  prizeId: JsonConvert.intOr(json['prize_id']),
  prizeName: JsonConvert.asString(json['prize_name']),
  cardType: JsonConvert.asString(json['card_type']),
  code: JsonConvert.asString(json['code']),
  left: JsonConvert.intOr(json['left']),
  myTodayLeft: JsonConvert.intOr(json['my_today_left']),
  myWeekLeft: JsonConvert.intOr(json['my_week_left']),
  cooldownLeft: JsonConvert.intOr(json['cooldown_left']),
);

LotteryRecord parseLotteryRecord(Map<String, dynamic> json) => LotteryRecord(
  id: JsonConvert.intOr(json['id']),
  prizeId: JsonConvert.intOr(json['prize_id']),
  prizeName: JsonConvert.asString(json['prize_name']),
  cardType: JsonConvert.asString(json['card_type']),
  code: JsonConvert.asString(json['code']),
  createdAt: JsonConvert.asString(json['created_at']),
  // 契约暂未返回；有就显示「已使用 / 未使用」。
  status: JsonConvert.asString(json['status']),
);

LotteryRecordPage parseLotteryRecordPage(Map<String, dynamic> json) =>
    LotteryRecordPage(
      list: [
        for (final item in _objectList(json['list'])) parseLotteryRecord(item),
      ],
      total: JsonConvert.intOr(json['total']),
      page: JsonConvert.intOr(json['page'], 1),
      pageSize: JsonConvert.intOr(json['page_size'], 20),
    );

PointsSummary parsePointsSummary(Map<String, dynamic> json) => PointsSummary(
  balance: JsonConvert.intOr(json['balance']),
  todayPoints: JsonConvert.intOr(json['today_points']),
  checked: JsonConvert.asBool(json['checked']),
  streak: JsonConvert.intOr(json['streak']),
  rules: _pointRules(json['rules']),
);

PointsCheckin parsePointsCheckin(Map<String, dynamic> json) => PointsCheckin(
  earned: JsonConvert.intOr(json['earned']),
  balance: JsonConvert.intOr(json['balance']),
  streak: JsonConvert.intOr(json['streak']),
);

PointsLog parsePointsLog(Map<String, dynamic> json) => PointsLog(
  type: JsonConvert.asString(json['type']),
  amount: JsonConvert.intOr(json['amount']),
  balanceAfter: JsonConvert.intOr(
    json['balance_after'] ?? json['balanceAfter'],
  ),
  note: JsonConvert.asString(json['note']),
  createdAt: JsonConvert.asString(json['created_at'] ?? json['createdAt']),
);

PointsLogPage parsePointsLogPage(Map<String, dynamic> json) {
  final raw = json['list'] ?? json['items'] ?? json['logs'];
  final hasMoreRaw = json['has_more'] ?? json['hasMore'];
  return PointsLogPage(
    list: [for (final item in _objectList(raw)) parsePointsLog(item)],
    total: JsonConvert.intOr(json['total']),
    page: JsonConvert.intOr(json['page'] ?? json['current_page'], 1),
    pageSize: JsonConvert.intOr(json['page_size'] ?? json['pageSize'], 20),
    hasMore: hasMoreRaw == null ? null : JsonConvert.asBool(hasMoreRaw),
  );
}

List<String> _pointRules(Object? value) {
  final out = <String>[];
  void add(Object? item) {
    if (item is String) {
      final text = item.trim();
      if (text.isNotEmpty) out.add(text);
      return;
    }
    final map = JsonConvert.asMap(item);
    if (map == null) return;
    final text = JsonConvert.asString(
      map['text'] ?? map['label'] ?? map['title'] ?? map['name'],
    ).trim();
    if (text.isNotEmpty) out.add(text);
  }

  if (value is List) {
    for (final item in value) {
      add(item);
    }
  } else if (value != null) {
    final map = JsonConvert.asMap(value);
    if (map != null && map.values.every((item) => item is String)) {
      for (final entry in map.entries) {
        final text = JsonConvert.asString(entry.value).trim();
        if (text.isNotEmpty) out.add('${entry.key}：$text');
      }
    } else {
      add(value);
    }
  }
  return out;
}

PointsProduct parsePointsProduct(Map<String, dynamic> json) => PointsProduct(
  id: JsonConvert.intOr(json['id']),
  name: JsonConvert.asString(json['name']),
  kind: JsonConvert.asString(json['kind']),
  points: JsonConvert.intOr(json['points']),
  quota: JsonConvert.intOr(json['quota']),
  priceCents: JsonConvert.intOr(json['price_cents']),
  price: JsonConvert.asString(json['price']),
  description: JsonConvert.asString(json['description']),
);

List<PointsProduct> parsePointsProducts(Map<String, dynamic> json) => [
  for (final item in _objectList(json['items'] ?? json['list']))
    parsePointsProduct(item),
];

PayOrder parsePayOrder(Map<String, dynamic> json) => PayOrder(
  orderNo: JsonConvert.asString(json['order_no']),
  money: JsonConvert.asDouble(json['money']) ?? 0,
  points: JsonConvert.intOr(json['points']),
  mode: JsonConvert.asString(json['mode']),
  qr: JsonConvert.asString(json['qr']),
  payUrl: JsonConvert.asString(json['pay_url']),
  method: JsonConvert.asString(json['method'], 'POST'),
  params: _stringMap(json['params']),
  expiresInSeconds: JsonConvert.intOr(
    json['expires_in'] ?? json['expire_seconds'] ?? json['expires_in_seconds'],
    300,
  ),
);

PointsOrder parsePointsOrder(Map<String, dynamic> json) => PointsOrder(
  orderNo: JsonConvert.asString(json['order_no']),
  status: JsonConvert.asString(json['status']),
  money: JsonConvert.asDouble(json['money']) ?? 0,
  points: JsonConvert.intOr(json['points']),
  createdAt: JsonConvert.asString(json['created_at']),
);

PointsOrderPage parsePointsOrderPage(Map<String, dynamic> json) {
  final hasMoreRaw = json['has_more'] ?? json['hasMore'];
  return PointsOrderPage(
    list: [
      for (final item in _objectList(json['items'] ?? json['list']))
        parsePointsOrder(item),
    ],
    total: JsonConvert.intOr(json['total']),
    page: JsonConvert.intOr(json['page'] ?? json['current_page'], 1),
    pageSize: JsonConvert.intOr(json['page_size'] ?? json['pageSize'], 20),
    hasMore: hasMoreRaw == null ? null : JsonConvert.asBool(hasMoreRaw),
  );
}

Map<String, String> _stringMap(Object? value) {
  final map = JsonConvert.asMap(value);
  if (map == null) return const {};
  return {
    for (final entry in map.entries)
      entry.key: JsonConvert.asString(entry.value),
  };
}

InviteInfo parseInviteInfo(Map<String, dynamic> json) => InviteInfo(
  inviteCode: JsonConvert.asString(json['invite_code']),
  invitedCount: JsonConvert.intOr(json['invited_count']),
  totalPoints: JsonConvert.intOr(json['total_points']),
  recent: [
    for (final item in _objectList(json['recent']))
      InviteRecord(
        username: JsonConvert.asString(item['username']),
        nickname: JsonConvert.asString(item['nickname']),
        points: JsonConvert.intOr(item['points']),
        createdAt: JsonConvert.asString(item['created_at']),
      ),
  ],
);

InviteBindResult parseInviteBindResult(Map<String, dynamic> json) =>
    InviteBindResult(
      inviterPoints: JsonConvert.intOr(json['inviter_points']),
      inviteePoints: JsonConvert.intOr(json['invitee_points']),
      inviterBalance: JsonConvert.intOr(json['inviter_balance']),
      inviteeBalance: JsonConvert.intOr(json['invitee_balance']),
    );

TaskItem parseTaskItem(Map<String, dynamic> json) => TaskItem(
  key: JsonConvert.asString(json['key']),
  name: JsonConvert.asString(json['name']),
  description: JsonConvert.asString(json['description']),
  points: JsonConvert.intOr(json['points']),
  dailyLimit: JsonConvert.intOr(json['daily_limit']),
  conditionType: JsonConvert.asString(json['condition_type']),
  conditionValue: JsonConvert.intOr(json['condition_value']),
  completed: JsonConvert.asBool(json['completed']),
  claimed: JsonConvert.asBool(json['claimed']),
  claimable: JsonConvert.asBool(json['claimable']),
);

TasksData parseTasksData(Map<String, dynamic> json) => TasksData(
  items: [for (final item in _objectList(json['items'])) parseTaskItem(item)],
  balance: JsonConvert.intOr(json['balance']),
);

TaskClaimResult parseTaskClaimResult(Map<String, dynamic> json) =>
    TaskClaimResult(
      key: JsonConvert.asString(json['key']),
      earned: JsonConvert.intOr(json['earned']),
      balance: JsonConvert.intOr(json['balance']),
    );
