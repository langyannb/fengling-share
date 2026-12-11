import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../models/notification.dart';
import 'notification_store.dart';

/// 通知中心状态：首次加载、下拉刷新、翻页、已读、删除。
///
/// 合并/去重/未读扣减在 [NotificationStore]（纯逻辑，有单测）。
class NotificationsController extends ChangeNotifier {
  NotificationsController(this._api);

  static const pageSize = 20;

  final FenglingApi _api;
  final NotificationStore store = NotificationStore();

  bool loading = false;
  String? loadError;
  bool loadingMore = false;
  String? moreError;

  int _page = 0;
  bool _disposed = false;

  /// 服务端未读里被通知中心过滤掉的那部分（`pm` + `social`），标已读时要扣回来。
  int _hiddenUnread = 0;

  List<AppNotification> get items => store.items;

  int get unread => store.unread;

  bool get hasMore => store.hasMore;

  Future<void> refresh() async {
    if (_disposed) return;
    loading = true;
    loadError = null;
    _notify();
    try {
      final page = await _api.notifications(page: 1, pageSize: pageSize);
      if (_disposed) return;
      _hiddenUnread = page.unread - visibleNotificationUnread(
        unread: page.unread,
        byType: page.unreadByType,
      );
      store.replace(
        page.list,
        total: page.total,
        unread: visibleNotificationUnread(
          unread: page.unread,
          byType: page.unreadByType,
        ),
        pageSize: pageSize,
      );
      _page = 1;
    } catch (error) {
      if (_disposed) return;
      loadError = messageOf(error);
    }
    loading = false;
    _notify();
  }

  Future<void> loadMore() async {
    if (_disposed || loading || loadingMore || !store.hasMore) return;
    loadingMore = true;
    moreError = null;
    _notify();
    try {
      final page = await _api.notifications(
        page: _page + 1,
        pageSize: pageSize,
      );
      if (_disposed) return;
      _hiddenUnread = page.unread - visibleNotificationUnread(
        unread: page.unread,
        byType: page.unreadByType,
      );
      store.mergePage(
        page.list,
        total: page.total,
        unread: visibleNotificationUnread(
          unread: page.unread,
          byType: page.unreadByType,
        ),
        pageSize: pageSize,
      );
      _page++;
    } catch (error) {
      if (_disposed) return;
      moreError = messageOf(error);
    }
    loadingMore = false;
    _notify();
  }

  /// 点开一条时标记已读；失败不打断阅读，返回 false。
  Future<bool> markRead(int id) async {
    final item = store.byId(id);
    if (item != null && item.isRead) return true;
    try {
      final remaining = await _api.notificationRead(id: id);
      store.markRead(id);
      store.applyServerUnread(remaining - _hiddenUnread);
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 「全部已读」；失败返回 false，由页面提示。
  Future<bool> markAllRead() async {
    try {
      final remaining = await _api.notificationRead(all: true);
      store.markAllRead();
      store.applyServerUnread(remaining - _hiddenUnread);
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 左滑删除；服务端成功后才从列表移除。
  Future<bool> delete(int id) async {
    try {
      await _api.notificationDelete(id);
      if (_disposed) return false;
      store.remove(id);
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
