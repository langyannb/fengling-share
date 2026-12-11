import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/social/chat_store.dart';

SocialMessage message(
  int id, {
  String content = '内容',
  int userId = 7,
  bool recalled = false,
  List<int> at = const [],
}) => SocialMessage(
  id: id,
  groupId: 1,
  userId: userId,
  nickname: '用户$userId',
  avatar: '',
  msgType: '',
  content: recalled ? '' : content,
  image: '',
  imageW: 0,
  imageH: 0,
  video: '',
  videoW: 0,
  videoH: 0,
  videoDuration: 0,
  at: at,
  quoteId: 0,
  quoteNickname: '',
  quoteContent: '',
  isRecalled: recalled,
  createdAt: '2026-01-01 10:00:00',
  timeText: '10:00',
);

void main() {
  group('ChatStore 合并', () {
    test('按 id 去重并升序，同 id 以最新数据覆盖', () {
      final store = ChatStore();
      store.merge([message(3), message(1), message(2)]);
      expect(store.entries.map((e) => e.id), [1, 2, 3]);

      final added = store.merge([
        message(2, content: '改过'),
        message(4),
      ]);
      expect(added, 1);
      expect(store.entries.map((e) => e.id), [1, 2, 3, 4]);
      expect(store.messages[1].content, '改过');
    });

    test('重复合并整页不会增加条目', () {
      final store = ChatStore();
      final page = [message(5), message(6), message(7)];
      store.merge(page);
      store.merge(page);
      expect(store.entries, hasLength(3));
    });

    test('实时撤回只标记已有消息，未知 id 不崩也不新增', () {
      final store = ChatStore();
      store.merge([message(5, content: '要被撤回'), message(6)]);
      expect(store.markRecalled(5), isTrue);
      final recalled = store.messages.first;
      expect(recalled.id, 5);
      expect(recalled.isRecalled, isTrue);
      expect(recalled.content, '要被撤回');
      // 撤回的消息从列表消失，但仍留在 messages 里（已读游标不倒退）。
      expect(store.entries, hasLength(1));
      expect(store.maxId, 6);

      expect(store.markRecalled(999), isFalse);
      expect(store.entries, hasLength(1));
    });

    test('分页加载更早与 WS 新消息互不覆盖', () {
      final store = ChatStore();
      store.merge([message(8), message(9)]);
      // 更早的一页
      store.merge([message(5), message(6)]);
      // 同时来一条更新的 WS
      store.merge([message(10)]);
      expect(store.entries.map((e) => e.id), [5, 6, 8, 9, 10]);
      expect(store.maxId, 10);
    });
  });

  group('乐观发送状态机', () {
    test('pending → sent：回执 id 替换本地气泡并复位排序', () {
      final store = ChatStore();
      store.merge([message(1)]);
      final pending = store.addPending(
        clientMsgId: 'c1',
        userId: 7,
        nickname: '我',
        content: '你好',
      );
      expect(store.entries.last.isPending, isTrue);
      expect(store.entries.last.status, SendStatus.pending);

      store.markSent('c1', id: 2, createdAt: '2026-01-01 10:01:00');
      expect(store.entries.map((e) => e.id), [1, 2]);
      expect(store.entries.last.status, SendStatus.sent);
      expect(store.pendingCount, 0);
      expect(store.pendingOf(pending.clientMsgId), isNull);
    });

    test('pending → failed → pending → sent（重试同一 client id）', () {
      final store = ChatStore();
      store.addPending(
        clientMsgId: 'c1',
        userId: 7,
        nickname: '我',
        content: '重试',
      );
      expect(store.markFailed('c1', '未连接'), isTrue);
      expect(store.pendingOf('c1')!.status, SendStatus.failed);
      expect(store.pendingOf('c1')!.error, '未连接');

      expect(store.markPending('c1'), isTrue);
      expect(store.pendingOf('c1')!.status, SendStatus.pending);

      store.markSent('c1', id: 3);
      expect(store.messages.single.id, 3);
    });

    test('pending 在服务端消息之后，但按发出顺序排列', () {
      final store = ChatStore();
      store.merge([message(1)]);
      store.addPending(clientMsgId: 'a', userId: 7, nickname: '我', content: 'A');
      store.addPending(clientMsgId: 'b', userId: 7, nickname: '我', content: 'B');
      expect(store.entries.map((e) => e.pending?.content ?? '${e.id}'),
          ['1', 'A', 'B']);
    });

    test('markSent 对不存在的 client id 返回 false', () {
      final store = ChatStore();
      expect(store.markSent('missing', id: 9), isFalse);
      expect(store.markFailed('missing', 'x'), isFalse);
    });
  });

  group('撤回与工具', () {
    test('撤回后从列表移除，不留占位气泡，但保留 maxId', () {
      final store = ChatStore();
      store.merge([message(1, content: '原文'), message(2)]);
      expect(store.recall(1), isTrue);
      expect(store.entries.map((e) => e.id), [2]);
      expect(store.messages.first.isRecalled, isTrue);
      expect(store.maxId, 2);
    });

    test('client_msg_id 非空且不超过 64 字符', () {
      final ids = {for (var i = 0; i < 50; i++) newClientMsgId()};
      expect(ids, hasLength(50));
      expect(ids.every((id) => id.isNotEmpty && id.length <= 64), isTrue);
    });

    test('@ 我的判断：0 表示所有人', () {
      expect(message(1, at: const [7]).atMe(7), isTrue);
      expect(message(1, at: const [0]).atMe(7), isTrue);
      expect(message(1, at: const [8]).atMe(7), isFalse);
      expect(message(1, at: const []).atMe(7), isFalse);
    });
  });
}
