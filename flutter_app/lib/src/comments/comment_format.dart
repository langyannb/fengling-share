/// 评论区的纯格式化逻辑（无 Flutter 依赖，便于单测）。
library;

/// 平均分展示：一位小数；没有评分（0）返回 null，页面显示「暂无评分」。
String? formatAvgRating(double value) =>
    value > 0 ? value.toStringAsFixed(1) : null;

/// 评论时间：刚刚 / n 分钟前 / n 小时前 / n 天前 / yyyy-MM-dd。
///
/// 服务端给的是 `YYYY-MM-DD HH:MM:SS`（本地时间），[now] 只给测试注入。
String formatCommentTime(String createdAt, {DateTime? now}) {
  final time = DateTime.tryParse(createdAt.trim());
  if (time == null) return createdAt;
  final current = now ?? DateTime.now();
  final diff = current.difference(time);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

/// 提交按钮文案：已有自己的评论时是编辑（服务端 UPSERT）。
String commentSubmitLabel({required bool editing}) => editing ? '更新评论' : '发表评论';

/// 发表区可用性：游客只能看；内容去空白后非空且不在提交中才可点。
bool commentCanSubmit({
  required bool signedIn,
  required String content,
  bool submitting = false,
}) => signedIn && !submitting && content.trim().isNotEmpty;
