import 'dart:math' as math;

import '../models/pm.dart';

/// 私聊会话列表的合并逻辑（纯逻辑，有单测）：
/// 按 conv_id 去重、保持服务端返回顺序、汇总总未读、判断还有没有下一页。
///
/// 分页结果里重复出现的会话（服务端忽略 page 参数时整页重复）不会重复入列，
/// [mergePage] 返回新增条数，调用方据此停止翻页。
class PmConversationStore {
  final Map<int, PmConversation> _byId = {};
  final List<int> _order = [];

  int totalUnread = 0;
  bool hasMore = true;

  List<PmConversation> get items => [
    for (final convId in _order)
      if (_byId[convId] case final conv?) conv,
  ];

  int mergePage(
    Iterable<PmConversation> page, {
    required int totalUnread,
    required int pageSize,
  }) {
    final list = page.toList(growable: false);
    this.totalUnread = math.max(0, totalUnread);
    var added = 0;
    for (final conv in list) {
      if (conv.convId <= 0) continue;
      if (!_byId.containsKey(conv.convId)) {
        _order.add(conv.convId);
        added++;
      }
      _byId[conv.convId] = conv;
    }
    // 这一页满且带来了新会话才继续翻；整页重复（服务端不分页）时停止。
    hasMore = list.length >= pageSize && added > 0;
    return added;
  }

  /// 下拉刷新：整表替换，服务端已删掉的会话不留在列表里。
  void replace(
    Iterable<PmConversation> page, {
    required int totalUnread,
    required int pageSize,
  }) {
    _byId.clear();
    _order.clear();
    hasMore = true;
    mergePage(page, totalUnread: totalUnread, pageSize: pageSize);
  }

  /// 进会话时服务端已读；本地先把行和总未读一起清零，不等下一次刷新。
  void applyRead(int convId) {
    final conv = _byId[convId];
    if (conv == null || conv.unread <= 0) return;
    _byId[convId] = conv.copyWith(unread: 0, firstUnreadId: 0);
    totalUnread = math.max(0, totalUnread - conv.unread);
  }
}
