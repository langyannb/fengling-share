/// 抽奖模型（契约 `openapi/components/schemas/lottery.yaml`）。
library;

/// `lottery_info` 的开放时段状态。
class LotteryWindowState {
  const LotteryWindowState({
    required this.open,
    required this.reason,
    required this.reasonText,
    required this.text,
    required this.myAllowed,
  });

  final bool open;
  final String reason;
  final String reasonText;
  final String text;
  final bool myAllowed;
}

/// 客户端抽奖页全量数据；只保留页面要用的字段。
class LotteryInfo {
  const LotteryInfo({
    required this.enabled,
    required this.title,
    required this.content,
    required this.perUserLimit,
    required this.myQuota,
    required this.myDrawn,
    required this.dailyLimit,
    required this.myTodayLeft,
    required this.weekLimit,
    required this.myWeekLeft,
    required this.cooldownSeconds,
    required this.cooldownLeft,
    required this.successText,
    required this.emptyText,
    this.showStock = 1,
    required this.prizes,
    required this.window,
  });

  final int enabled;
  final String title;
  final String content;

  /// 每人总次数；0 表示不能抽（不是不限）。
  final int perUserLimit;
  final int myQuota;
  final int myDrawn;
  final int dailyLimit;
  final int myTodayLeft;
  final int weekLimit;
  final int myWeekLeft;
  final int cooldownSeconds;
  final int cooldownLeft;
  final String successText;
  final String emptyText;

  /// 0 = 奖项列表不显示库存/剩余份数（后台仍显示）。
  final int showStock;
  final List<LotteryPrize> prizes;
  final LotteryWindowState? window;
}

/// `LotteryPrizePublic`：只含上架且还有库存的奖项。
class LotteryPrize {
  const LotteryPrize({
    required this.id,
    required this.name,
    required this.cardType,
    required this.left,
    required this.weight,
  });

  final int id;
  final String name;
  final String cardType;
  final int left;
  final int weight;
}

/// `lottery_draw` 的成功结果。
class LotteryResult {
  const LotteryResult({
    required this.drawId,
    required this.prizeId,
    required this.prizeName,
    required this.cardType,
    required this.code,
    required this.left,
    required this.myTodayLeft,
    required this.myWeekLeft,
    required this.cooldownLeft,
  });

  final int drawId;
  final int prizeId;
  final String prizeName;
  final String cardType;
  final String code;
  final int left;
  final int myTodayLeft;
  final int myWeekLeft;
  final int cooldownLeft;

  bool get hasCode => code.trim().isNotEmpty;
}

/// `lottery_records` 的一行。
///
/// 契约没有返回卡密使用状态；服务端以后补 `status`（used/unused）时页面才显示。
class LotteryRecord {
  const LotteryRecord({
    required this.id,
    required this.prizeId,
    required this.prizeName,
    required this.cardType,
    required this.code,
    required this.createdAt,
    required this.status,
  });

  final int id;
  final int prizeId;
  final String prizeName;
  final String cardType;
  final String code;
  final String createdAt;
  final String status;

  String get statusLabel => switch (status) {
    'used' => '已使用',
    'unused' => '未使用',
    _ => '',
  };
}

/// `lottery_records`：`data = {list, total, page, page_size}`。
class LotteryRecordPage {
  const LotteryRecordPage({
    required this.list,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<LotteryRecord> list;
  final int total;
  final int page;
  final int pageSize;
}
