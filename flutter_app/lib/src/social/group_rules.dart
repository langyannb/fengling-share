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

/// 超过这个长度在聊天页只显示摘要，点开看全文。
const int noticePreviewLimit = 120;

bool isLongNotice(String notice) =>
    notice.trim().runes.length > noticePreviewLimit;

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
