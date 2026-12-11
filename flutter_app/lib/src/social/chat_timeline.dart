/// 群聊 / 私聊时间轴上的纯规则：日期分隔、未读分界线、引用跳转、@ 片段。
///
/// 全部是纯函数（不碰 Widget / 网络），页面与单测共用同一套判断。
library;

import '../models/social.dart';
import 'chat_store.dart';

/// 消息发生时间；`created_at` 是不带时区的 `yyyy-MM-dd HH:mm:ss`。
DateTime? chatEntryTime(ChatEntry entry) {
  final raw = entry.message?.createdAt ?? entry.pending?.createdAt ?? '';
  return DateTime.tryParse(raw.replaceFirst(' ', 'T'));
}

/// 与更早一条相隔 5 分钟以上才另起一个时间标签。
bool chatNeedsTime(ChatEntry entry, ChatEntry? previous) {
  if (previous == null) return true;
  final current = chatEntryTime(entry);
  final before = chatEntryTime(previous);
  if (current == null || before == null) return current != before;
  return current.difference(before).inMinutes >= 5;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 日期分隔文案，参照 Telegram：今天 / 昨天 / 星期X / yyyy年M月d日。
String chatDayLabel(DateTime day, {DateTime? now}) {
  final current = now ?? DateTime.now();
  if (_sameDay(day, current)) return '今天';
  if (_sameDay(day, current.subtract(const Duration(days: 1)))) return '昨天';
  // 一周内（含明天时区误差）用星期几，更早用完整日期。
  final diff = DateTime(
    current.year,
    current.month,
    current.day,
  ).difference(DateTime(day.year, day.month, day.day)).inDays;
  if (diff > 1 && diff < 7) {
    const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    return weekdays[day.weekday - 1];
  }
  return '${day.year}年${day.month}月${day.day}日';
}

/// 跨天才插日期分隔；首条消息上方也插一条（由页面决定是否隐藏）。
bool chatNeedsDayDivider(DateTime? current, DateTime? previous) {
  if (current == null) return false;
  if (previous == null) return true;
  return !_sameDay(current, previous);
}

/// 「以下是新消息」插在第几条之前（entries 按时间升序）；null = 不插。
///
/// 用进群前的未读数推算，不依赖服务端游标字段：从最新往回数 `baseline` 条
/// 别人发的消息（自己的和 system 不计未读），分界线落在最早那条前面；
/// 已加载的都不够数时放到最上面。
int? unreadDividerIndex(
  List<ChatEntry> entries,
  int baselineUnread, {
  required int myId,
}) {
  if (baselineUnread <= 0 || entries.isEmpty) return null;
  var counted = 0;
  for (var index = entries.length - 1; index >= 0; index--) {
    final message = entries[index].message;
    if (message == null || message.userId == myId || message.isSystem) {
      continue;
    }
    counted++;
    if (counted == baselineUnread) return index;
  }
  return counted > 0 ? 0 : null;
}

/// 被引用消息在 entries 里的下标（升序）；不在当前已加载范围内返回 null。
int? quoteJumpIndex(List<ChatEntry> entries, int quoteId) {
  if (quoteId <= 0) return null;
  for (var index = 0; index < entries.length; index++) {
    if (entries[index].id == quoteId) return index;
  }
  return null;
}

/// 不在底部时到达的新消息数（「N 条新消息」按钮上的计数）：只算别人的新消息。
int countNewMessages(
  List<SocialMessage> messages,
  int afterId, {
  required int myId,
}) => messages
    .where((message) => message.id > afterId && message.userId != myId)
    .length;

/// 输入框末尾正在输入的 @ 片段：`@` 的下标与已输入的查询词；null = 没在选人。
({int start, String query})? mentionQueryOf(String text) {
  final match = RegExp(r'(^|\s)@([^\s@]*)$').firstMatch(text);
  if (match == null) return null;
  return (start: match.start + match.group(1)!.length, query: match.group(2)!);
}

/// 选中成员：把 `@查询词` 换成 `@昵称 `，返回新文本与光标位置。
({String text, int cursor}) insertMention(
  String text,
  int start,
  String nickname,
) {
  final head = start <= text.length ? text.substring(0, start) : text;
  final next = '$head@$nickname ';
  return (text: next, cursor: next.length);
}

/// @ 候选成员：按昵称 / 用户名过滤，跳过自己。
List<SocialGroupMember> filterMentionCandidates(
  List<SocialGroupMember> members,
  String query, {
  int excludeId = 0,
}) {
  final keyword = query.trim().toLowerCase();
  return [
    for (final member in members)
      if (member.id != excludeId &&
          (keyword.isEmpty ||
              member.displayName.toLowerCase().contains(keyword) ||
              member.username.toLowerCase().contains(keyword)))
        member,
  ];
}
