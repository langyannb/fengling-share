import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 公告展示频率。服务端只发 `every` / `daily` / `once`，其它值按每天一次。
enum NoticeMode { every, daily, once }

NoticeMode noticeModeOf(String raw) => switch (raw.trim().toLowerCase()) {
  'every' => NoticeMode.every,
  'once' => NoticeMode.once,
  _ => NoticeMode.daily,
};

class StartupNotice {
  const StartupNotice({required this.content, required this.mode});

  /// 已去掉 HTML 的纯文本，正文里的换行原样保留。
  final String content;
  final NoticeMode mode;
}

/// `once` 记内容的 sha256：后台换了公告文字，同一次安装仍能再提示一次。
const noticeOnceKey = 'notice_once_signature';

/// `daily` 记展示当天的日期，换一天才再弹。
const noticeDailyKey = 'notice_daily_date';

/// 服务端公告可能是 HTML（`notice_get` 按富文本存），只取纯文本，保留段落换行。
String plainNoticeText(String raw) {
  var text = raw
      .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</\s*(p|div|li|h[1-6]|tr)\s*>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<\s*li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]*>'), ' ');
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  text = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.trim();
}

/// 频率判断；返回 true 时顺手记下已读，避免同一次启动重复弹。
Future<bool> takeNoticeSlot(
  StartupNotice notice,
  SharedPreferences prefs,
) async {
  switch (notice.mode) {
    case NoticeMode.every:
      return true;
    case NoticeMode.daily:
      final today = _dateKey(DateTime.now());
      if (prefs.getString(noticeDailyKey) == today) return false;
      await prefs.setString(noticeDailyKey, today);
      return true;
    case NoticeMode.once:
      final signature = sha256.convert(utf8.encode(notice.content)).toString();
      if (prefs.getString(noticeOnceKey) == signature) return false;
      await prefs.setString(noticeOnceKey, signature);
      return true;
  }
}

String _dateKey(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}
