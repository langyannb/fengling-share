import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/social/chat_bubble.dart';
import 'package:fengling_share/src/social/chat_store.dart';

ChatEntry _sent() => ChatEntry.sent(
  const SocialMessage(
    id: 1,
    groupId: 1,
    userId: 9,
    nickname: 'tester',
    avatar: '',
    msgType: 'text',
    content: 'hi',
    image: '',
    imageW: 0,
    imageH: 0,
    video: '',
    videoW: 0,
    videoH: 0,
    videoDuration: 0,
    at: [],
    quoteId: 0,
    quoteNickname: '',
    quoteContent: '',
    isRecalled: false,
    createdAt: '2026-12-07 01:59:00',
    timeText: '01:59',
  ),
);

Widget _wrap(Widget child) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

Widget _row({required bool showTime}) => _wrap(
  ChatMessageRow(
    entry: _sent(),
    myId: 1,
    showTime: showTime,
    onRetry: () {},
    onRecall: () {},
    onImage: (_) {},
    onVideo: (_) {},
  ),
);

void main() {
  testWidgets('组首显示一次时间，组内气泡下不再重复', (tester) async {
    await tester.pumpWidget(_row(showTime: true));
    expect(find.text('01:59'), findsOneWidget);

    await tester.pumpWidget(_row(showTime: false));
    expect(find.text('01:59'), findsNothing);
  });
}
