import 'dart:math' as math;

import '../models/notification.dart';

/// 通知列表的合并逻辑（纯逻辑，有单测）：
/// 按 id 去重、保持服务端 id DESC 顺序、汇总未读、删除后同步总数。
///
/// 已读单向后不可逆：服务端没有「标回未读」接口，[markRead] 对已读项不做事。
class NotificationStore {
  final Map<int, AppNotification> _byId = {};
  final List<int> _order = [];

  int total = 0;
  int unread = 0;
  bool hasMore = true;

  List<AppNotification> get items => [for (final id in _order) ?_byId[id]];

  AppNotification? byId(int id) => _byId[id];

  int mergePage(
    Iterable<AppNotification> page, {
    required int total,
    required int unread,
    required int pageSize,
  }) {
    final list = page.toList(growable: false);
    this.total = math.max(0, total);
    this.unread = math.max(0, unread);
    var added = 0;
    for (final item in list) {
      if (item.id <= 0) continue;
      if (!_byId.containsKey(item.id)) {
        _order.add(item.id);
        added++;
      }
      _byId[item.id] = item;
    }
    // 这一页满、有新通知、且还没到服务端总数时继续翻；
    // 服务端忽略分页时整页重复，停在这里。
    hasMore =
        list.length >= pageSize && added > 0 && _order.length < this.total;
    return added;
  }

  /// 下拉刷新：整表替换，服务端已删掉的通知不留在列表里。
  void replace(
    Iterable<AppNotification> page, {
    required int total,
    required int unread,
    required int pageSize,
  }) {
    _byId.clear();
    _order.clear();
    hasMore = true;
    mergePage(page, total: total, unread: unread, pageSize: pageSize);
  }

  /// 单条已读；返回是否真的发生了状态变化。
  bool markRead(int id) {
    final item = _byId[id];
    if (item == null || item.isRead) return false;
    _byId[id] = item.copyWith(isRead: true);
    unread = math.max(0, unread - 1);
    return true;
  }

  /// 全部已读；返回是否有变化。
  bool markAllRead() {
    var changed = false;
    for (final id in _order) {
      final item = _byId[id];
      if (item != null && !item.isRead) {
        _byId[id] = item.copyWith(isRead: true);
        changed = true;
      }
    }
    unread = 0;
    return changed;
  }

  /// 服务端返回的剩余未读数是权威值（可能包含还没翻到的页）。
  void applyServerUnread(int value) => unread = math.max(0, value);

  /// 删除后从列表移除，并同步总数/未读。
  bool remove(int id) {
    final item = _byId.remove(id);
    if (item == null) return false;
    _order.remove(id);
    total = math.max(0, total - 1);
    if (!item.isRead) unread = math.max(0, unread - 1);
    return true;
  }
}
