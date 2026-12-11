import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/pm.dart';
import 'package:fengling_share/src/social/pm_conversations_store.dart';

PmConversation _conv(int convId, {int unread = 0, String time = ''}) =>
    PmConversation(
      convId: convId,
      peer: PmPeer(id: convId, nickname: '用户$convId'),
      unread: unread,
      lastTime: time,
    );

void main() {
  test('分页合并：按 conv_id 去重，保持服务端顺序，返回新增条数', () {
    final store = PmConversationStore();
    final first = store.mergePage(
      [_conv(42, unread: 2), _conv(43, unread: 3)],
      totalUnread: 5,
      pageSize: 30,
    );
    expect(first, 2);
    expect(store.items.map((c) => c.convId), [42, 43]);
    expect(store.totalUnread, 5);
    expect(store.hasMore, isFalse, reason: '不足一页');

    final second = store.mergePage(
      [_conv(43, unread: 3), _conv(44)],
      totalUnread: 5,
      pageSize: 2,
    );
    expect(second, 1, reason: '43 已存在，只新增 44');
    expect(store.items.map((c) => c.convId), [42, 43, 44]);
    expect(store.hasMore, isTrue, reason: '满页且带新会话，可能还有下一页');
  });

  test('服务端忽略 page 参数时整页重复，翻页必须停止', () {
    final store = PmConversationStore();
    store.mergePage([_conv(1), _conv(2)], totalUnread: 0, pageSize: 2);
    expect(store.hasMore, isTrue);

    final added = store.mergePage(
      [_conv(1), _conv(2)],
      totalUnread: 0,
      pageSize: 2,
    );
    expect(added, 0);
    expect(store.hasMore, isFalse);
    expect(store.items, hasLength(2));
  });

  test('下拉刷新整表替换：服务端删掉的会话不残留', () {
    final store = PmConversationStore();
    store.mergePage(
      [_conv(1), _conv(2), _conv(3)],
      totalUnread: 6,
      pageSize: 2,
    );
    store.replace([_conv(2, unread: 1)], totalUnread: 1, pageSize: 30);
    expect(store.items.map((c) => c.convId), [2]);
    expect(store.totalUnread, 1);
  });

  test('进会话已读：该行未读清零，总未读扣减且不会为负', () {
    final store = PmConversationStore();
    store.mergePage(
      [_conv(42, unread: 2), _conv(43, unread: 3)],
      totalUnread: 5,
      pageSize: 30,
    );

    store.applyRead(42);
    expect(store.items.first.unread, 0);
    expect(store.totalUnread, 3);

    store.applyRead(42);
    expect(store.totalUnread, 3, reason: '重复已读不重复扣');

    store.applyRead(43);
    expect(store.totalUnread, 0);
  });

  test('未知 conv_id 不崩、不改变总未读', () {
    final store = PmConversationStore();
    store.mergePage([_conv(42, unread: 2)], totalUnread: 2, pageSize: 30);

    store.applyRead(999);
    expect(store.totalUnread, 2);
    expect(store.items.single.unread, 2);
  });

  test('空会话列表：无崩溃，hasMore=false', () {
    final store = PmConversationStore();
    store.mergePage(const [], totalUnread: 0, pageSize: 30);
    expect(store.items, isEmpty);
    expect(store.hasMore, isFalse);
    expect(store.totalUnread, 0);
  });
}
