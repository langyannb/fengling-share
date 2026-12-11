import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/notification.dart';
import 'package:fengling_share/src/social/notification_store.dart';
import 'package:fengling_share/src/social/social_providers.dart'
    show combinedUnread;

AppNotification _n(int id, {bool isRead = false, String type = 'system'}) =>
    AppNotification(
      id: id,
      title: '标题$id',
      content: '正文$id',
      type: type,
      link: '',
      isRead: isRead,
      createdAt: '2026-12-06 10:00:00',
    );

void main() {
  test('分页合并且按 id 去重，保持服务端顺序，满页有新项才继续翻', () {
    final store = NotificationStore();
    final first = store.mergePage(
      [_n(5), _n(4), _n(3)],
      total: 5,
      unread: 2,
      pageSize: 3,
    );
    expect(first, 3);
    expect(store.items.map((item) => item.id), [5, 4, 3]);
    expect(store.hasMore, isTrue);

    final second = store.mergePage(
      [_n(3), _n(2), _n(1)],
      total: 5,
      unread: 2,
      pageSize: 3,
    );
    expect(second, 2, reason: '3 已存在，只新增 2、1');
    expect(store.items.map((item) => item.id), [5, 4, 3, 2, 1]);
    expect(store.hasMore, isFalse, reason: '列表已到 total');
  });

  test('服务端忽略分页时整页重复，翻页停止', () {
    final store = NotificationStore();
    store.mergePage([_n(2), _n(1)], total: 2, unread: 0, pageSize: 2);
    final added = store.mergePage(
      [_n(2), _n(1)],
      total: 2,
      unread: 0,
      pageSize: 2,
    );
    expect(added, 0);
    expect(store.hasMore, isFalse);
    expect(store.items, hasLength(2));
  });

  test('下拉刷新整表替换，服务端删掉的通知不残留', () {
    final store = NotificationStore();
    store.mergePage([_n(3), _n(2), _n(1)], total: 9, unread: 3, pageSize: 3);
    store.replace([_n(2, isRead: true)], total: 1, unread: 0, pageSize: 20);
    expect(store.items.map((item) => item.id), [2]);
    expect(store.unread, 0);
  });

  test('已读单向：重复标已读不重复扣未读，也不能回到未读', () {
    final store = NotificationStore();
    store.mergePage([_n(2), _n(1)], total: 2, unread: 2, pageSize: 20);

    expect(store.markRead(2), isTrue);
    expect(store.byId(2)!.isRead, isTrue);
    expect(store.unread, 1);

    expect(store.markRead(2), isFalse, reason: '已读不可逆');
    expect(store.unread, 1);

    expect(store.markAllRead(), isTrue);
    expect(store.items.every((item) => item.isRead), isTrue);
    expect(store.unread, 0);
    expect(store.markAllRead(), isFalse);
  });

  test('服务端剩余未读覆盖本地值，删除未读会一起扣减', () {
    final store = NotificationStore();
    store.mergePage([_n(2), _n(1)], total: 2, unread: 2, pageSize: 20);

    store.applyServerUnread(7);
    expect(store.unread, 7);

    expect(store.remove(2), isTrue);
    expect(store.items.map((item) => item.id), [1]);
    expect(store.unread, 6);
    expect(store.total, 1);

    expect(store.remove(1), isTrue);
    expect(store.unread, 5, reason: '已读项删除不再扣未读');
    expect(store.remove(99), isFalse);
  });

  test('底部导航未读 = 私聊 + 通知，负数夹到 0', () {
    expect(combinedUnread(3, 4), 7);
    expect(combinedUnread(0, 9), 9);
    expect(combinedUnread(-2, 4), 4);
    expect(combinedUnread(3, -1), 3);
    expect(combinedUnread(-1, -1), 0);
  });

  test('抽奖通知卡密提取：卡密/卡号、全角冒号，兜底整段正文', () {
    expect(
      lotteryCodeOf(title: '恭喜抽中 天卡', content: '你的卡密: GY-1234-ABCD\n(长按可复制)'),
      'GY-1234-ABCD',
    );
    expect(lotteryCodeOf(title: '恭喜', content: '卡号：AB-999'), 'AB-999');
    expect(lotteryCodeOf(title: '', content: '这是一条普通通知'), '这是一条普通通知');
  });

  test('通知中心过滤私聊/群组，未读扣掉被过滤的类型', () {
    final items = [
      _n(1, type: 'pm'),
      _n(2, type: 'social'),
      _n(3, type: 'admin'),
      _n(4, type: 'lottery'),
    ];
    expect(items.where(notificationVisible).map((item) => item.id), [3, 4]);
    expect(
      visibleNotificationUnread(
        unread: 9,
        byType: {'pm': 3, 'social': 2, 'admin': 4},
      ),
      4,
      reason: '9 - 3 - 2',
    );
    expect(
      visibleNotificationUnread(unread: 2, byType: {'pm': 5}),
      0,
      reason: '扣成负数要夹到 0',
    );
  });
}
