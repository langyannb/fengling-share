import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/social/chat_bubble.dart';
import 'package:fengling_share/src/social/chat_store.dart';

SocialMessage _message({
  int quoteId = 0,
  String quoteNickname = '',
  String quoteContent = '',
}) => SocialMessage(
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
  at: const [],
  quoteId: quoteId,
  quoteNickname: quoteNickname,
  quoteContent: quoteContent,
  isRecalled: false,
  createdAt: '2026-12-07 01:59:00',
  timeText: '01:59',
);

ChatEntry _sent({int quoteId = 0}) => ChatEntry.sent(
  _message(
    quoteId: quoteId,
    quoteNickname: quoteId > 0 ? '阿蓝' : '',
    quoteContent: quoteId > 0 ? '原来的消息' : '',
  ),
);

Widget _wrap(Widget child) => MediaQuery(
  // 有真实宽度，气泡的 maxWidth 才不是 0，点击才能命中引用块。
  data: const MediaQueryData(size: Size(400, 800)),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

Widget _row({
  required bool showTime,
  String? dayLabel,
  bool showUnreadDivider = false,
  bool hasQuote = false,
}) => _wrap(
  ChatMessageRow(
    entry: _sent(quoteId: hasQuote ? 7 : 0),
    myId: 1,
    showTime: showTime,
    dayLabel: dayLabel,
    showUnreadDivider: showUnreadDivider,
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

  testWidgets('日期分隔与未读分界线各自只出现在指定行', (tester) async {
    await tester.pumpWidget(_row(showTime: true, dayLabel: '今天'));
    expect(find.text('今天'), findsOneWidget);

    await tester.pumpWidget(_row(showTime: true, showUnreadDivider: true));
    expect(find.text('以下是新消息'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
  });

  testWidgets('引用块显示被引用人与内容，点击回调带原消息 id', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      _wrap(
        ChatMessageRow(
          entry: _sent(quoteId: 7),
          myId: 1,
          showTime: true,
          onRetry: () {},
          onRecall: () {},
          onImage: (_) {},
          onVideo: (_) {},
          onQuoteTap: (id) => tapped = id,
        ),
      ),
    );
    expect(find.text('阿蓝'), findsOneWidget);
    expect(find.text('原来的消息'), findsOneWidget);
    await tester.tap(find.text('阿蓝'));
    expect(tapped, 7);
  });

  testWidgets('向右拖动过阈值触发引用，没过阈值不动，行都留在列表里', (tester) async {
    var replies = 0;
    await tester.pumpWidget(
      _wrap(
        ChatMessageRow(
          entry: _sent(),
          myId: 1,
          showTime: true,
          onRetry: () {},
          onRecall: () {},
          onImage: (_) {},
          onVideo: (_) {},
          onReply: () => replies++,
        ),
      ),
    );

    // 从气泡上拖：行本身撑满高度，中心点可能落在空白处命中不到。
    // 800 宽的行，阈值 22% = 176；拖 40 不够。
    await tester.drag(find.text('hi'), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(replies, 0);

    await tester.drag(find.text('hi'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(replies, 1);
    // confirmDismiss 返回 false：消息不会被移走。
    expect(find.byType(ChatMessageRow), findsOneWidget);
  });
}
