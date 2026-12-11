/// 通知模型（契约 `openapi/components/schemas/social.yaml#Notification`）。
library;

import 'dart:math' as math;

/// `notify_public()` 的一行：系统 / 管理员 / 群聊 / 私聊 / 抽奖。
class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.content,
    required this.type,
    required this.link,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String content;

  /// `system` / `admin` / `social` / `pm` / `lottery`。
  final String type;

  /// 深链：`msg:<gid>:<mid>`、`pm:<conv>:<mid>`、`notice:<gid>`，可能为空串。
  final String link;
  final bool isRead;
  final String createdAt;

  AppNotification copyWith({bool? isRead}) => AppNotification(
    id: id,
    title: title,
    content: content,
    type: type,
    link: link,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );

  /// 抽奖通知里的卡密；抠不到就退回整段正文（宁可多复制，不能复制空）。
  String get lotteryCode => lotteryCodeOf(title: title, content: content);
}

/// 从通知标题/正文里取「卡密: xxx」后面的值。
///
/// 服务端写入格式是 `你的卡密: GY-XXXX-XXXX`；兼容全角冒号与「卡号」。
String lotteryCodeOf({required String title, required String content}) {
  final text = '$content\n$title'.trim();
  final match = RegExp(r'(?:卡密|卡号)\s*[:：]\s*(\S+)').firstMatch(text);
  if (match != null) return match.group(1)!.trim();
  return text.isNotEmpty ? text : '';
}

/// `notifications`：`data = {list, total, unread, unread_by_type, page, page_size}`。
class NotificationPage {
  const NotificationPage({
    required this.list,
    required this.total,
    required this.unread,
    this.unreadByType = const {},
    required this.page,
    required this.pageSize,
  });

  final List<AppNotification> list;
  final int total;
  final int unread;

  /// 未读按类型拆开（`{"pm": 2, "social": 5}`），用来扣掉通知中心不展示的类型。
  final Map<String, int> unreadByType;
  final int page;
  final int pageSize;
}

/// 通知中心不展示的类型：私聊 / 群组消息由系统通知与聊天页承载，
/// 列表只留系统公告、账号审核、抽奖这类需要回看的内容。
const hiddenNotificationTypes = {'pm', 'social'};

bool notificationVisible(AppNotification item) =>
    !hiddenNotificationTypes.contains(item.type);

/// 可见未读数：服务端总数扣掉被过滤类型的未读（结果不为负）。
int visibleNotificationUnread({
  required int unread,
  required Map<String, int> byType,
}) {
  var hidden = 0;
  for (final type in hiddenNotificationTypes) {
    hidden += byType[type] ?? 0;
  }
  return math.max(0, unread - hidden);
}
