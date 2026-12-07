import 'dart:math' as math;

import '../models/comment.dart';

/// 评论列表的合并逻辑（纯逻辑，有单测）：按 id 去重、保持服务端 id DESC 顺序，
/// 同步总数/平均分/自己的评论；提交后自己那条原地更新或插到最前。
class CommentStore {
  final Map<int, AppComment> _byId = {};
  final List<int> _order = [];

  int total = 0;
  double avgRating = 0;
  bool hasMore = true;
  AppComment? myComment;

  List<AppComment> get items => [for (final id in _order) ?_byId[id]];

  /// 下拉刷新：整表替换，服务端已删掉的评论不留在列表里。
  void replace(
    Iterable<AppComment> page, {
    required int total,
    required double avgRating,
    required int pageSize,
  }) {
    _byId.clear();
    _order.clear();
    hasMore = true;
    mergePage(page, total: total, avgRating: avgRating, pageSize: pageSize);
  }

  /// 追加一页；返回新增条数。整页重复（服务端忽略分页）时停止翻页。
  int mergePage(
    Iterable<AppComment> page, {
    required int total,
    required double avgRating,
    required int pageSize,
  }) {
    final list = page.toList(growable: false);
    this.total = math.max(0, total);
    this.avgRating = avgRating;
    var added = 0;
    for (final item in list) {
      if (item.id <= 0) continue;
      if (!_byId.containsKey(item.id)) {
        _order.add(item.id);
        added++;
      }
      _byId[item.id] = item;
    }
    hasMore =
        list.length >= pageSize && added > 0 && _order.length < this.total;
    return added;
  }

  /// 提交成功后的本地落位：编辑原地替换，新评论插到最前（列表 id DESC）。
  ///
  /// 之后控制器会再刷新一次，用服务端的时间/总数/平均分覆盖这里。
  void upsert(AppComment comment) {
    if (comment.id <= 0) return;
    if (_byId.containsKey(comment.id)) {
      _byId[comment.id] = comment;
    } else {
      _order.insert(0, comment.id);
      _byId[comment.id] = comment;
      total++;
    }
    myComment = comment;
  }

  bool remove(int id) {
    final item = _byId.remove(id);
    if (item == null) return false;
    _order.remove(id);
    total = math.max(0, total - 1);
    if (myComment?.id == id) myComment = null;
    return true;
  }
}
