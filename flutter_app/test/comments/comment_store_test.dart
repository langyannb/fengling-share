import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/comments/comment_store.dart';
import 'package:fengling_share/src/models/comment.dart';

AppComment _c(int id, {int? rating = 5, String content = ''}) => AppComment(
  id: id,
  userId: id + 100,
  nickname: '用户$id',
  avatar: '',
  rating: rating,
  content: content.isEmpty ? '评论$id' : content,
  createdAt: '2026-12-08 10:00:00',
);

void main() {
  test('分页合并且按 id 去重，保持服务端 id DESC 顺序', () {
    final store = CommentStore();
    store.replace(
      [_c(5), _c(4), _c(3)],
      total: 5,
      avgRating: 4.5,
      pageSize: 3,
    );
    expect(store.items.map((c) => c.id), [5, 4, 3]);
    expect(store.total, 5);
    expect(store.avgRating, 4.5);
    expect(store.hasMore, isTrue);

    final added = store.mergePage(
      [_c(3), _c(2)],
      total: 5,
      avgRating: 4.4,
      pageSize: 3,
    );
    expect(added, 1, reason: '3 已存在，只新增 2');
    expect(store.items.map((c) => c.id), [5, 4, 3, 2]);
    expect(store.hasMore, isFalse, reason: '这一页不满，停止翻页');
  });

  test('服务端忽略分页时整页重复，停止翻页', () {
    final store = CommentStore();
    store.replace([_c(2), _c(1)], total: 2, avgRating: 4, pageSize: 2);
    final added = store.mergePage(
      [_c(2), _c(1)],
      total: 2,
      avgRating: 4,
      pageSize: 2,
    );
    expect(added, 0);
    expect(store.hasMore, isFalse);
    expect(store.items, hasLength(2));
  });

  test('提交后：新评论插到最前，编辑原地替换', () {
    final store = CommentStore();
    store.replace([_c(9), _c(8)], total: 2, avgRating: 5, pageSize: 20);

    store.upsert(_c(10, content: '刚发的'));
    expect(store.items.map((c) => c.id), [10, 9, 8]);
    expect(store.items.first.content, '刚发的');
    expect(store.total, 3);
    expect(store.myComment?.id, 10);

    store.upsert(_c(9, rating: 1, content: '改过的'));
    expect(store.items.map((c) => c.id), [10, 9, 8], reason: '编辑不改位置');
    expect(store.items[1].content, '改过的');
    expect(store.items[1].rating, 1);
    expect(store.total, 3);
  });

  test('删除后总数与自己的评论同步', () {
    final store = CommentStore();
    store.replace([_c(2), _c(1)], total: 2, avgRating: 4, pageSize: 20);
    store.myComment = _c(1);
    expect(store.remove(1), isTrue);
    expect(store.items.map((c) => c.id), [2]);
    expect(store.total, 1);
    expect(store.myComment, isNull);
    expect(store.remove(99), isFalse);
  });
}
