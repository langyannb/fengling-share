import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/comments/comment_format.dart';

void main() {
  test('平均分只保留一位小数，没有评分时返回 null', () {
    expect(formatAvgRating(4.6666), '4.7');
    expect(formatAvgRating(5), '5.0');
    expect(formatAvgRating(0), isNull);
  });

  test('提交按钮文案随编辑态变化', () {
    expect(commentSubmitLabel(editing: false), '发表评论');
    expect(commentSubmitLabel(editing: true), '更新评论');
  });

  test('游客的发表区不可提交，登录且内容非空才可点', () {
    expect(commentCanSubmit(signedIn: false, content: '好看'), isFalse);
    expect(commentCanSubmit(signedIn: true, content: '   '), isFalse);
    expect(commentCanSubmit(signedIn: true, content: '好看'), isTrue);
    expect(
      commentCanSubmit(signedIn: true, content: '好看', submitting: true),
      isFalse,
    );
  });

  test('相对时间：刚刚 / 分钟 / 小时 / 天 / 日期', () {
    final now = DateTime(2026, 12, 8, 12, 0, 0);
    String at(String value) => formatCommentTime(value, now: now);

    expect(at('2026-12-08 11:59:30'), '刚刚');
    expect(at('2026-12-08 12:30:00'), '刚刚', reason: '未来时间不出现负数');
    expect(at('2026-12-08 11:30:00'), '30 分钟前');
    expect(at('2026-12-08 06:00:00'), '6 小时前');
    expect(at('2026-12-06 12:00:00'), '2 天前');
    expect(at('2026-11-20 09:00:00'), '2026-11-20');
    expect(at('不是时间'), '不是时间');
  });
}
