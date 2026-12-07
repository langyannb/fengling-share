import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/social/chat_store.dart';
import 'package:fengling_share/src/social/chat_timeline.dart';

SocialMessage _message(
  int id, {
  int userId = 2,
  String createdAt = '2026-12-07 10:00:00',
  String content = 'x',
  String msgType = 'text',
}) => SocialMessage(
  id: id,
  groupId: 1,
  userId: userId,
  nickname: 'u$userId',
  avatar: '',
  msgType: msgType,
  content: content,
  image: '',
  imageW: 0,
  imageH: 0,
  video: '',
  videoW: 0,
  videoH: 0,
  videoDuration: 0,
  at: const [],
  quoteId: 0,
  quoteNickname: '',
  quoteContent: '',
  isRecalled: false,
  createdAt: createdAt,
  timeText: '',
);

ChatEntry _entry(
  int id, {
  int userId = 2,
  String createdAt = '2026-12-07 10:00:00',
  String msgType = 'text',
}) => ChatEntry.sent(
  _message(id, userId: userId, createdAt: createdAt, msgType: msgType),
);

SocialGroupMember _member(int id, String nickname, {String username = ''}) =>
    SocialGroupMember(
      id: id,
      username: username.isEmpty ? 'user$id' : username,
      nickname: nickname,
      avatar: '',
      role: 'member',
      globalRole: 'user',
      isAdmin: 0,
      joinedAt: '',
      muted: 0,
      muteLeft: '',
      muteReason: '',
    );

void main() {
  group('日期分隔', () {
    final now = DateTime(2026, 12, 7, 12); // 周一

    test('今天 / 昨天 / 星期几 / 完整日期', () {
      expect(chatDayLabel(DateTime(2026, 12, 7, 1), now: now), '今天');
      expect(chatDayLabel(DateTime(2026, 12, 6, 23), now: now), '昨天');
      expect(chatDayLabel(DateTime(2026, 12, 3), now: now), '星期四');
      expect(chatDayLabel(DateTime(2026, 11, 20), now: now), '2026年11月20日');
      expect(chatDayLabel(DateTime(2025, 12, 7), now: now), '2025年12月7日');
    });

    test('只在跨天（或首条）插分隔', () {
      expect(chatNeedsDayDivider(null, null), isFalse);
      expect(chatNeedsDayDivider(DateTime(2026, 12, 7, 1), null), isTrue);
      expect(
        chatNeedsDayDivider(
          DateTime(2026, 12, 7, 1),
          DateTime(2026, 12, 6, 23, 59),
        ),
        isTrue,
      );
      expect(
        chatNeedsDayDivider(
          DateTime(2026, 12, 7, 1),
          DateTime(2026, 12, 7, 0, 1),
        ),
        isFalse,
      );
    });
  });

  group('未读分界线', () {
    test('插在最后 N 条之前', () {
      final entries = [for (var id = 1; id <= 5; id++) _entry(id)];
      expect(unreadDividerIndex(entries, 2, myId: 99), 3);
    });

    test('未读比已加载还多时放到最上面', () {
      final entries = [for (var id = 1; id <= 3; id++) _entry(id)];
      expect(unreadDividerIndex(entries, 30, myId: 99), 0);
    });

    test('自己的消息不算未读，分界线往前让过', () {
      final entries = [_entry(1), _entry(2, userId: 99), _entry(3)];
      expect(unreadDividerIndex(entries, 2, myId: 99), 0);
    });

    test('全是自己 / 系统消息时不插', () {
      final entries = [
        _entry(1, userId: 99),
        _entry(2, userId: 99),
        _entry(3, msgType: 'system'),
      ];
      expect(unreadDividerIndex(entries, 2, myId: 99), isNull);
    });

    test('没有未读不插', () {
      expect(unreadDividerIndex([_entry(1)], 0, myId: 99), isNull);
      expect(unreadDividerIndex(const [], 3, myId: 99), isNull);
    });
  });

  test('引用定位：找得到给下标，找不到给 null', () {
    final entries = [_entry(10), _entry(11), _entry(12)];
    expect(quoteJumpIndex(entries, 11), 1);
    expect(quoteJumpIndex(entries, 999), isNull);
    expect(quoteJumpIndex(entries, 0), isNull);
  });

  test('回到底部的新消息计数：只算基线之后、别人发的', () {
    final messages = [
      _message(1, userId: 2),
      _message(2, userId: 99),
      _message(3, userId: 2),
      _message(4, userId: 2),
    ];
    expect(countNewMessages(messages, 1, myId: 99), 2);
    expect(countNewMessages(messages, 4, myId: 99), 0);
    expect(countNewMessages(messages, 0, myId: 99), 3);
  });

  group('@ 片段', () {
    test('识别输入框末尾的查询词', () {
      expect(mentionQueryOf('@'), (start: 0, query: ''));
      expect(mentionQueryOf('你好 @a'), (start: 3, query: 'a'));
      expect(mentionQueryOf('你好 @'), (start: 3, query: ''));
      expect(mentionQueryOf('你好 @a '), isNull);
      expect(mentionQueryOf('a@b'), isNull);
      expect(mentionQueryOf('没有艾特'), isNull);
    });

    test('选中后替换成 @昵称 并留一个空格', () {
      final result = insertMention('你好 @a', 3, '阿蓝');
      expect(result.text, '你好 @阿蓝 ');
      expect(result.cursor, result.text.length);
    });

    test('候选按昵称 / 用户名过滤并排除自己', () {
      final members = [
        _member(1, '阿蓝', username: 'alan'),
        _member(2, '蓝莓'),
        _member(3, 'Bob', username: 'bobby'),
      ];
      expect(
        filterMentionCandidates(members, '蓝', excludeId: 3).map((m) => m.id),
        [1, 2],
      );
      expect(
        filterMentionCandidates(members, 'BOB', excludeId: 0).map((m) => m.id),
        [3],
      );
      expect(
        filterMentionCandidates(members, '', excludeId: 1).map((m) => m.id),
        [2, 3],
      );
    });
  });
}
