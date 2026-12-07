import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/social/group_list_rules.dart';

void main() {
  group('会话时间列', () {
    final now = DateTime(2026, 12, 7, 12);

    test('今天只显示时分', () {
      expect(formatSessionTime('2026-12-07 08:05:00', now: now), '08:05');
    });

    test('昨天单独写「昨天」', () {
      expect(formatSessionTime('2026-12-06 23:59:00', now: now), '昨天');
    });

    test('今年更早显示月日，跨年带年份', () {
      expect(formatSessionTime('2026-11-20 10:00:00', now: now), '11月20日');
      expect(formatSessionTime('2025-11-20 10:00:00', now: now), '2025/11/20');
    });

    test('空串 / 不完整时间原样返回', () {
      expect(formatSessionTime(''), '');
      expect(formatSessionTime('2026-12-07'), '2026-12-07');
    });
  });

  group('无图群头像', () {
    test('同一个群名颜色稳定，不同群名不同色', () {
      final a = groupAvatarColor('风铃分享', Brightness.light);
      final b = groupAvatarColor('风铃分享', Brightness.light);
      final c = groupAvatarColor('Fury', Brightness.light);
      expect(a, b);
      expect(a, isNot(c));
    });

    test('浅色 / 深色主题取不同的亮度', () {
      expect(
        groupAvatarColor('Fury', Brightness.light),
        isNot(groupAvatarColor('Fury', Brightness.dark)),
      );
      expect(
        groupAvatarTextColor('Fury', Brightness.light),
        isNot(groupAvatarTextColor('Fury', Brightness.dark)),
      );
    });

    test('首字：第一个完整字符，空名给「群」', () {
      expect(groupInitial('风铃'), '风');
      expect(groupInitial('  '), '群');
      expect(groupInitial('😀群'), '😀');
    });
  });
}
