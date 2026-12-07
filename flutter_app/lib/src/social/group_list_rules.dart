/// 群列表行的纯规则：会话时间文案、无图群头像的稳定配色。
library;

import 'package:flutter/widgets.dart';

/// 首字：取群名第一个字符；空名给「群」。
String groupInitial(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '群';
  // runes 取整字，避免把 emoji / 组合字符劈成半个。
  return String.fromCharCode(trimmed.runes.first);
}

/// 群名的稳定散列色相：同一个群名在任何一帧、任何一次进入都是同一个颜色。
int groupAvatarHue(String name) {
  var hash = 0x811c9dc5;
  for (final code in name.trim().runes) {
    hash = ((hash ^ code) * 0x01000193) & 0x7fffffff;
  }
  return hash % 360;
}

/// 无头像时的底色（浅色主题偏亮、深色主题偏暗）。
Color groupAvatarColor(String name, Brightness brightness) {
  return HSLColor.fromAHSL(
    1,
    groupAvatarHue(name).toDouble(),
    0.42,
    brightness == Brightness.dark ? 0.28 : 0.86,
  ).toColor();
}

/// 首字颜色：同色相的深/浅一端，保证在底色上可读。
Color groupAvatarTextColor(String name, Brightness brightness) {
  return HSLColor.fromAHSL(
    1,
    groupAvatarHue(name).toDouble(),
    0.55,
    brightness == Brightness.dark ? 0.88 : 0.30,
  ).toColor();
}

/// 群列表右侧时间（参照微信 / Telegram）：今天 HH:MM，昨天「昨天」，更早日期。
String formatSessionTime(String raw, {DateTime? now}) {
  if (raw.length < 16) return raw;
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  if (parsed == null) return raw.substring(11, 16);
  final current = now ?? DateTime.now();
  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  if (sameDay(parsed, current)) return raw.substring(11, 16);
  if (sameDay(parsed, current.subtract(const Duration(days: 1)))) return '昨天';
  if (parsed.year == current.year) return '${parsed.month}月${parsed.day}日';
  return '${parsed.year}/${parsed.month}/${parsed.day}';
}
