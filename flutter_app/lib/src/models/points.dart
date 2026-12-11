/// 积分中心模型（API `/api/points`）。
library;

/// 当前积分概览。
class PointsSummary {
  const PointsSummary({
    required this.balance,
    required this.todayPoints,
    required this.checked,
    required this.streak,
    this.rules = const [],
  });

  final int balance;
  final int todayPoints;
  final bool checked;
  final int streak;

  /// 服务端下发的规则文案；结构不稳定，解析时兼容字符串/对象。
  final List<String> rules;

  PointsSummary copyWith({
    int? balance,
    int? todayPoints,
    bool? checked,
    int? streak,
  }) => PointsSummary(
    balance: balance ?? this.balance,
    todayPoints: todayPoints ?? this.todayPoints,
    checked: checked ?? this.checked,
    streak: streak ?? this.streak,
    rules: rules,
  );
}

/// 签到结果。
class PointsCheckin {
  const PointsCheckin({
    required this.earned,
    required this.balance,
    required this.streak,
  });

  final int earned;
  final int balance;
  final int streak;
}

/// 一条积分明细。
class PointsLog {
  const PointsLog({
    required this.type,
    required this.amount,
    required this.balanceAfter,
    required this.note,
    required this.createdAt,
  });

  final String type;
  final int amount;
  final int balanceAfter;
  final String note;
  final String createdAt;

  String get title {
    if (note.trim().isNotEmpty) return note.trim();
    return switch (type.trim()) {
      'checkin' => '每日签到',
      'lottery' => '抽奖',
      'comment' => '评论奖励',
      'admin' => '管理员调整',
      _ => '积分变动',
    };
  }
}

/// 积分明细分页。
class PointsLogPage {
  const PointsLogPage({
    required this.list,
    required this.total,
    required this.page,
    required this.pageSize,
    this.hasMore,
  });

  final List<PointsLog> list;
  final int total;
  final int page;
  final int pageSize;

  /// 服务端给了 `has_more` 就用它；没给由控制器按条数判断。
  final bool? hasMore;
}
