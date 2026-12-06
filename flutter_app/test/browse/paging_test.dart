import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/browse/paging.dart';

void main() {
  test('客户端分页：逐页追加后顺序一致、不重复、不遗漏', () {
    final all = List<int>.generate(53, (i) => i);
    var shown = 0;
    final merged = <int>[];
    while (shown < all.length) {
      final next = nextRevealCount(all.length, shown, pageSize: 20);
      merged.addAll(all.sublist(shown, next));
      shown = next;
    }
    expect(merged, all);
    expect(merged.toSet(), hasLength(all.length));
    expect(shown, all.length);
  });

  test('nextRevealCount：最后一页夹到总数，重复调用不再增长', () {
    expect(nextRevealCount(53, 0), 20);
    expect(nextRevealCount(53, 40), 53);
    expect(nextRevealCount(53, 53), 53);
    expect(nextRevealCount(0, 0), 0);
    // pageSize<=0 时直接全部展示，避免除零/死循环。
    expect(nextRevealCount(5, 0, pageSize: 0), 5);
  });

  test('revealedPage：shown 越界时夹到长度，负数当 0', () {
    final all = [1, 2, 3];
    expect(revealedPage(all, 2), [1, 2]);
    expect(revealedPage(all, 99), all);
    expect(revealedPage(all, -5), isEmpty);
  });
}
