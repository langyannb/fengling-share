import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../config/server_config.dart';
import '../models/comment.dart';
import '../network/api_exception.dart';
import 'comment_store.dart';

/// 列表加载失败时给用户看的话：接口没上线/没部署时后端会回「未知操作: comments」，
/// 这种技术文案不该出现在错误卡里；除断网外一律归为「功能暂不可用」。
String commentsLoadErrorText(Object error) {
  if (error is ApiException && error.kind == ApiErrorKind.transport) {
    return '网络连不上，评论暂时加载不出来。';
  }
  return '评论功能暂不可用，请稍后再试。';
}

/// 详情页评论区状态：公开分页列表 + 评分摘要 + 自己的评论（编辑态）+ 发表/删除。
///
/// 游客可读（`comments` 公开）；写操作在 [signedIn] 为 false 时直接返回提示，
/// 不发请求，避免无 token 打 401。
class CommentsController extends ChangeNotifier {
  CommentsController(
    this._api, {
    required this.appId,
    required bool signedIn,
    required int myId,
    required String myNickname,
    required String myAvatar,
  }) : _signedIn = signedIn,
       _myId = myId,
       _myNickname = myNickname,
       _myAvatar = myAvatar;

  static const pageSize = 20;

  final FenglingApi _api;
  final int appId;
  final CommentStore store = CommentStore();

  bool loading = false;
  String? loadError;
  bool loadingMore = false;
  String? moreError;
  bool submitting = false;
  bool deleting = false;

  bool _signedIn;
  int _myId;
  String _myNickname;
  String _myAvatar;
  int _page = 0;
  bool _disposed = false;

  /// 审核模式下给页面看的提示，取一次就清。
  String? notice;

  List<AppComment> get items => store.items;

  int get total => store.total;

  double get avgRating => store.avgRating;

  AppComment? get myComment => store.myComment;

  bool get hasMore => store.hasMore;

  bool get signedIn => _signedIn;

  int get myId => _myId;

  /// 登录/退出/换账号后重算登录态；只有真正变化才重新拉一次（`my_comment`）。
  void applySession({
    required bool signedIn,
    required int myId,
    required String myNickname,
    required String myAvatar,
  }) {
    final changed = signedIn != _signedIn || myId != _myId;
    _signedIn = signedIn;
    _myId = myId;
    _myNickname = myNickname;
    _myAvatar = myAvatar;
    if (changed) unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_disposed) return;
    loading = true;
    loadError = null;
    _notify();
    try {
      final page = await _api.comments(appId: appId, page: 1, pageSize: pageSize);
      if (_disposed) return;
      store.replace(
        page.list,
        total: page.total,
        avgRating: page.avgRating,
        pageSize: pageSize,
      );
      store.myComment = page.myComment;
      _page = 1;
    } catch (error) {
      if (_disposed) return;
      loadError = commentsLoadErrorText(error);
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
      final page = await _api.comments(
        appId: appId,
        page: _page + 1,
        pageSize: pageSize,
      );
      if (_disposed) return;
      store.myComment = page.myComment ?? store.myComment;
      store.mergePage(
        page.list,
        total: page.total,
        avgRating: page.avgRating,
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

  /// 发表或更新（服务端 UPSERT）；返回给用户的错误文案，成功为 null。
  Future<String?> submit({required String content, int? rating}) async {
    if (!_signedIn) return '登录后才能发表评论';
    final text = content.trim();
    if (text.isEmpty) return '先写点内容再发表';
    final maxLength = ServerConfig.commentMaxLength;
    if (text.length > maxLength) return '评论内容不能超过 $maxLength 字';
    if (submitting) return null;

    submitting = true;
    _notify();
    try {
      final id = await _api.commentAdd(
        appId: appId,
        content: text,
        rating: rating,
      );
      if (ServerConfig.config.features.commentsNeedReview) {
        // 审核模式：服务端不会立刻把它放进公开列表，先不本地插入。
        notice = '评论已提交，审核后显示';
      } else {
        // 先本地落位（游客刷新失败也能看到自己刚发的），再用服务端数据校正。
        store.upsert(
          AppComment(
            id: id,
            userId: _myId,
            nickname: _myNickname,
            avatar: _myAvatar,
            rating: rating,
            content: text,
            createdAt: DateTime.now().toIso8601String(),
          ),
        );
        _notify();
        await refresh();
      }
      return null;
    } catch (error) {
      return messageOf(error);
    } finally {
      submitting = false;
      _notify();
    }
  }

  /// 删除自己的评论（管理员也可删，服务端判权限）；返回错误文案，成功为 null。
  Future<String?> delete(int id) async {
    if (!_signedIn) return '登录后才能删除评论';
    if (deleting) return null;
    deleting = true;
    _notify();
    try {
      await _api.commentDelete(id);
      store.remove(id);
      _notify();
      await refresh();
      return null;
    } catch (error) {
      return messageOf(error);
    } finally {
      deleting = false;
      _notify();
    }
  }

  String? takeNotice() {
    final value = notice;
    notice = null;
    return value;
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
