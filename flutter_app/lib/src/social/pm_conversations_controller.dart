import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../models/pm.dart';
import 'pm_conversations_store.dart';

/// 私聊会话列表状态：首次加载、下拉刷新、翻页、进会话后本地清未读。
///
/// 合并/去重在 [PmConversationStore]（纯逻辑，有单测）；这里只管请求与界面状态。
class PmConversationsController extends ChangeNotifier {
  PmConversationsController(this._api);

  static const pageSize = 30;

  final FenglingApi _api;
  final PmConversationStore store = PmConversationStore();

  bool loading = false;
  String? loadError;
  bool loadingMore = false;
  String? moreError;

  int _page = 0;
  bool _disposed = false;

  List<PmConversation> get items => store.items;

  int get totalUnread => store.totalUnread;

  bool get hasMore => store.hasMore;

  Future<void> refresh() async {
    if (_disposed) return;
    loading = true;
    loadError = null;
    _notify();
    try {
      final page = await _api.pmConversations(page: 1, pageSize: pageSize);
      if (_disposed) return;
      store.replace(
        page.list,
        totalUnread: page.totalUnread,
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
      final page = await _api.pmConversations(
        page: _page + 1,
        pageSize: pageSize,
      );
      if (_disposed) return;
      store.mergePage(
        page.list,
        totalUnread: page.totalUnread,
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

  /// 进会话已读后立刻把这一行的未读与总未读扣掉，不等列表刷新。
  void applyRead(int convId) {
    store.applyRead(convId);
    _notify();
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
