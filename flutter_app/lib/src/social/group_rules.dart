import '../models/social.dart';

/// 群成员/管理相关的纯规则。页面只负责画，判断与文案都放这里，便于单测。

/// 群角色显示名。
String memberRoleLabel(String role) => switch (role) {
  'owner' => '群主',
  'admin' => '管理员',
  _ => '成员',
};

/// 能否对 [target] 操作（禁言/踢出）。
///
/// 只有全站管理员可以；不能操作自己，也不能操作另一个全站管理员
/// （服务端 `admin_user_mute` 会拒绝「不能禁言管理员」）。
bool canModerateMember({
  required bool isSiteAdmin,
  required SocialGroupMember target,
  required int myId,
}) => isSiteAdmin && target.id != myId && !target.isSiteAdmin;

/// 禁言状态文案；未禁言返回 null。
String? muteStatusText(SocialGroupMember member) {
  if (!member.mutedNow) return null;
  final left = member.muteLeft.trim();
  return left.isEmpty ? '禁言中' : '禁言中 · $left';
}

/// 公告展示文案：空白统一成「暂无公告」。
String noticeText(String notice) {
  final text = notice.trim();
  return text.isEmpty ? '暂无公告' : text;
}

/// 公告卡收起时大约三行；超过就要给「展开全文」。
const int noticePreviewLimit = 80;

bool isLongNotice(String notice) =>
    notice.trim().runes.length > noticePreviewLimit;

/// 只有全站管理员能改公告（服务端 `social_group_notice_set` 走 `require_admin()`）。
bool canEditNotice({required bool isSiteAdmin}) => isSiteAdmin;

/// 群资料页可见的操作项，顺序即页面顺序；[join] 渲染成底部按钮，其余是行。
enum GroupAction { mute, pin, search, album, allMute, leave, join }

List<GroupAction> groupActionsFor({
  required bool joined,
  required bool isSiteAdmin,
}) => [
  if (joined) GroupAction.mute,
  if (joined) GroupAction.pin,
  GroupAction.search,
  GroupAction.album,
  if (joined && isSiteAdmin) GroupAction.allMute,
  if (joined) GroupAction.leave else GroupAction.join,
];

/// 成员分组：群主 → 管理员 → 成员，空组不出现，组内保持服务端顺序。
class MemberSection {
  const MemberSection({
    required this.role,
    required this.label,
    required this.members,
  });

  final String role;
  final String label;
  final List<SocialGroupMember> members;
}

List<MemberSection> groupMemberSections(List<SocialGroupMember> members) {
  String roleOf(SocialGroupMember member) => switch (member.role) {
    'owner' => 'owner',
    'admin' => 'admin',
    _ => 'member',
  };

  return [
    for (final role in const ['owner', 'admin', 'member'])
      if (members.any((member) => roleOf(member) == role))
        MemberSection(
          role: role,
          label: memberRoleLabel(role),
          members: [
            for (final member in members)
              if (roleOf(member) == role) member,
          ],
        ),
  ];
}

/// 聊天记录搜索：按消息正文匹配，忽略大小写，最新的在前。
///
/// 服务端没有消息搜索接口，这里只搜客户端已加载的消息。
List<SocialMessage> searchGroupMessages(
  List<SocialMessage> messages,
  String query,
) {
  final keyword = query.trim().toLowerCase();
  if (keyword.isEmpty) return const [];
  return [
    for (final message in messages.reversed)
      if (!message.isRecalled && message.content.toLowerCase().contains(keyword))
        message,
  ];
}

/// 视频大小校验；超过上限返回人话，否则 null。
String? videoSizeError({required int maxMb, required int bytes}) {
  if (maxMb <= 0) return '视频大小上限未配置';
  final maxBytes = maxMb * 1024 * 1024;
  if (bytes <= maxBytes) return null;
  final actual = (bytes / (1024 * 1024)).toStringAsFixed(1);
  return '视频不能超过 $maxMb MB（当前 $actual MB）';
}

/// 视频时长上限（秒）：服务端 60 分钟。
const int maxVideoDurationSeconds = 60 * 60;

/// 视频时长校验；0 表示读不出时长，交给服务端兜底。
String? videoDurationError(int seconds) {
  if (seconds <= 0 || seconds <= maxVideoDurationSeconds) return null;
  final minutes = (seconds / 60).round();
  return '视频不能超过 60 分钟（当前约 $minutes 分钟）';
}

/// 群相册空态文案。
String albumEmptyLabel() => '还没有图片';
String albumEmptyDescription() => '群里发过的图片会出现在这里，下拉可以刷新。';

/// 禁言时长选项（分钟，0 = 永久）。
const List<(int, String)> muteDurationOptions = [
  (10, '禁言 10 分钟'),
  (60, '禁言 1 小时'),
  (0, '永久禁言'),
];
