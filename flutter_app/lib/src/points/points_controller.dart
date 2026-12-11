import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../models/points.dart';

/// 积分中心状态：概览、签到与明细分页。
class PointsController extends ChangeNotifier {
  PointsController(this._api);

  static const pageSize = 20;

  final FenglingApi _api;

  PointsSummary? summary;
  bool loading = false;
  String? loadError;

  final List<PointsLog> logs = [];
  bool logsLoading = false;
  bool logsLoadingMore = false;
  String? logsError;
  int _page = 0;
  bool hasMoreLogs = true;

  bool checking = false;
  int? lastEarned;
  Timer? _earnedTimer;
  bool _disposed = false;

  Future<void> load() async {
    if (_disposed || loading) return;
    loading = true;
    loadError = null;
    _notify();
    try {
      summary = await _api.pointsSummary();
    } catch (error) {
      if (_disposed) return;
      loadError = messageOf(error);
    }
    loading = false;
    _notify();
    if (summary != null) await loadLogs(refresh: true);
  }

  /// 签到成功返回 null；失败返回给用户看的文案。
  ///
  /// 重复签到（code=1）也走这里：前端先按 [PointsSummary.checked] 拦住，
  /// 服务端仍判重时刷新一次概览，按钮随即变成「已签到」。
  Future<String?> checkin() async {
    if (_disposed || checking) return null;
    if (summary?.checked == true) return '今天已经签到过了';
    checking = true;
    _notify();
    try {
      final result = await _api.pointsCheckin();
      if (_disposed) return null;
      final before = summary;
      summary = PointsSummary(
        balance: result.balance,
        todayPoints: (before?.todayPoints ?? 0) + result.earned,
        checked: true,
        streak: result.streak,
        rules: before?.rules ?? const [],
      );
      lastEarned = result.earned;
      _earnedTimer?.cancel();
      _earnedTimer = Timer(const Duration(seconds: 2), () {
        if (_disposed) return;
        lastEarned = null;
        _notify();
      });
      await loadLogs(refresh: true);
      return null;
    } catch (error) {
      final message = messageOf(error);
      if (message.contains('签到')) {
        try {
          summary = await _api.pointsSummary();
        } catch (_) {
          // 概览刷新失败不覆盖签到错误，页面仍提示服务端原文。
        }
      }
      return message;
    } finally {
      checking = false;
      _notify();
    }
  }

  Future<void> loadLogs({bool refresh = true}) async {
    if (_disposed) return;
    if (refresh) {
      if (logsLoading) return;
      logsLoading = true;
      logsError = null;
    } else {
      if (logsLoadingMore || !hasMoreLogs) return;
      logsLoadingMore = true;
      logsError = null;
    }
    _notify();
    try {
      final page = await _api.pointsLogs(
        page: refresh ? 1 : _page + 1,
        pageSize: pageSize,
      );
      if (_disposed) return;
      if (refresh) logs.clear();
      logs.addAll(page.list);
      _page = page.page > 0
          ? page.page
          : (refresh ? 1 : _page + 1);
      hasMoreLogs =
          page.hasMore ??
          (page.list.length >= page.pageSize &&
              (page.total <= 0 || logs.length < page.total));
    } catch (error) {
      if (_disposed) return;
      logsError = messageOf(error);
    }
    if (refresh) {
      logsLoading = false;
    } else {
      logsLoadingMore = false;
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _earnedTimer?.cancel();
    super.dispose();
  }
}
