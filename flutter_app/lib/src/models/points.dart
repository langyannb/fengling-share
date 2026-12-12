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

/// 积分商品：`points_pack` 充值包 / `exchange_quota` 兑换抽奖次数。
class PointsProduct {
  const PointsProduct({
    required this.id,
    required this.name,
    required this.kind,
    required this.points,
    required this.quota,
    required this.priceCents,
    required this.price,
    required this.description,
  });

  final int id;
  final String name;
  final String kind;
  final int points;
  final int quota;
  final int priceCents;
  final String price;
  final String description;

  bool get isExchange => kind == 'exchange_quota';
  bool get isPack => kind == 'points_pack';

  String get priceLabel {
    if (priceCents > 0) return '¥${(priceCents / 100).toStringAsFixed(2)}';
    return price.trim();
  }
}

/// 支付表单参数；`method` 固定 POST，`params` 是服务端已签名字段。
class PayOrder {
  const PayOrder({
    required this.orderNo,
    required this.money,
    required this.points,
    required this.mode,
    required this.qr,
    required this.payUrl,
    required this.method,
    required this.params,
    this.expiresInSeconds = 300,
  });

  final String orderNo;
  final double money;
  final int points;

  /// `api` = 内置二维码支付；`submit` = 表单跳浏览器回退。
  final String mode;

  /// 支付宝返回的二维码图片地址（mode=api）。
  final String qr;
  final String payUrl;
  final String method;
  final Map<String, String> params;

  /// 二维码倒计时；服务端没给就按 5 分钟。
  final int expiresInSeconds;

  String get moneyLabel => '¥${money.toStringAsFixed(2)}';
}

/// 订单记录。
class PointsOrder {
  const PointsOrder({
    required this.orderNo,
    required this.status,
    required this.money,
    required this.points,
    required this.createdAt,
  });

  final String orderNo;
  final String status;
  final double money;
  final int points;
  final String createdAt;

  String get statusLabel => switch (status) {
    'paid' => '已支付',
    'pending' => '待支付',
    'closed' || 'cancelled' => '已关闭',
    'failed' => '失败',
    _ => status.isEmpty ? '未知' : status,
  };
}

/// 订单分页。
class PointsOrderPage {
  const PointsOrderPage({
    required this.list,
    required this.total,
    required this.page,
    required this.pageSize,
    this.hasMore,
  });

  final List<PointsOrder> list;
  final int total;
  final int page;
  final int pageSize;
  final bool? hasMore;
}
