/// 邀请 / 任务（API `/api/invite`、`/api/tasks`）。
library;

class InviteRecord {
  const InviteRecord({
    required this.username,
    required this.nickname,
    required this.points,
    required this.createdAt,
  });

  final String username;
  final String nickname;
  final int points;
  final String createdAt;
}

class InviteInfo {
  const InviteInfo({
    required this.inviteCode,
    required this.invitedCount,
    required this.totalPoints,
    required this.recent,
  });

  final String inviteCode;
  final int invitedCount;
  final int totalPoints;
  final List<InviteRecord> recent;
}

class InviteBindResult {
  const InviteBindResult({
    required this.inviterPoints,
    required this.inviteePoints,
    required this.inviterBalance,
    required this.inviteeBalance,
  });

  final int inviterPoints;
  final int inviteePoints;
  final int inviterBalance;
  final int inviteeBalance;
}

class TaskItem {
  const TaskItem({
    required this.key,
    required this.name,
    required this.description,
    required this.points,
    required this.dailyLimit,
    required this.conditionType,
    required this.conditionValue,
    required this.completed,
    required this.claimed,
    required this.claimable,
  });

  final String key;
  final String name;
  final String description;
  final int points;
  final int dailyLimit;
  final String conditionType;
  final int conditionValue;
  final bool completed;
  final bool claimed;
  final bool claimable;

  String get progressText => switch (conditionType) {
    'checkin' => '今日完成签到',
    'invite' => '邀请 ${conditionValue < 1 ? 1 : conditionValue} 位好友',
    'comment' => '发表 ${conditionValue < 1 ? 1 : conditionValue} 条评论',
    'manual' => '按活动说明完成',
    _ => '完成指定条件',
  };
}

class TasksData {
  const TasksData({required this.items, required this.balance});

  final List<TaskItem> items;
  final int balance;
}

class TaskClaimResult {
  const TaskClaimResult({
    required this.key,
    required this.earned,
    required this.balance,
  });

  final String key;
  final int earned;
  final int balance;
}
