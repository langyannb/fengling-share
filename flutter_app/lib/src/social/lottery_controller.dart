import 'package:flutter/foundation.dart';

import '../api/fengling_api.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../models/lottery.dart';

/// 抽奖状态机。动画由页面驱动：请求成功先进入 [LotteryPhase.spinning]，
/// 页面动画跑完后调用 [reveal]，结果才对外可见（[result] 非空）。
enum LotteryPhase { idle, requesting, spinning, revealed }

/// 抽奖页状态：信息、记录分页、抽奖请求与揭晓闸门。
class LotteryController extends ChangeNotifier {
  LotteryController(this._api);

  static const pageSize = 20;

  final FenglingApi _api;

  LotteryInfo? info;
  bool loading = false;
  String? loadError;

  final List<LotteryRecord> records = [];
  bool recordsLoading = false;
  bool recordsLoadingMore = false;
  String? recordsError;
  int _recordsPage = 0;
  bool recordsHasMore = true;

  bool drawing = false;
  LotteryResult? _pending;
  LotteryResult? result;
  String? notice;

  bool _disposed = false;

  LotteryPhase get phase {
    if (drawing) return LotteryPhase.requesting;
    if (_pending != null) return LotteryPhase.spinning;
    if (result != null) return LotteryPhase.revealed;
    return LotteryPhase.idle;
  }

  /// 剩余次数；-1（不限）展示成 1 位以上的大数没有意义，页面按「不限」处理。
  int get quota => info?.myQuota ?? 0;

  bool get canDraw =>
      phase != LotteryPhase.requesting &&
      phase != LotteryPhase.spinning &&
      blockReason() == null;

  /// 本地预拦：服务端仍会再判一次，这里只让按钮状态和文案即时。
  String? blockReason() {
    final cur = info;
    if (cur == null) return '抽奖信息还没加载好';
    if (cur.enabled != 1) return '抽奖活动已关闭';
    final window = cur.window;
    if (window != null && !window.open) {
      return window.reasonText.isNotEmpty ? window.reasonText : '现在不在抽奖时间内';
    }
    if (window != null && !window.myAllowed) return '现在还抽不了，请稍后再来';
    if (cur.cooldownLeft > 0) return '抽得太快啦，请 ${cur.cooldownLeft} 秒后再试';
    if (cur.dailyLimit > 0 && cur.myTodayLeft <= 0) {
      return '今天的抽奖次数已用完，明天再来';
    }
    if (cur.weekLimit > 0 && cur.myWeekLeft <= 0) {
      return '本周的抽奖次数已用完，下周再来';
    }
    if (cur.myQuota <= 0) return _quotaHint(cur);
    return null;
  }

  String _quotaHint(LotteryInfo cur) {
    if (cur.perUserLimit <= 0) {
      return '当前账号还没有抽奖次数，可以关注群公告获取抽奖机会';
    }
    return '抽奖次数已用完，可以关注群公告获取更多抽奖机会';
  }

  Future<void> load() async {
    if (_disposed) return;
    loading = true;
    loadError = null;
    _notify();
    try {
      info = await _api.lotteryInfo();
    } catch (error) {
      if (_disposed) return;
      loadError = messageOf(error);
    }
    loading = false;
    _notify();
    await loadRecords();
  }

  Future<void> loadRecords({bool refresh = true}) async {
    if (_disposed) return;
    if (refresh) {
      if (recordsLoading) return;
      recordsLoading = true;
      recordsError = null;
    } else {
      if (recordsLoadingMore || !recordsHasMore) return;
      recordsLoadingMore = true;
      recordsError = null;
    }
    _notify();
    try {
      final page = await _api.lotteryRecords(
        page: refresh ? 1 : _recordsPage + 1,
        pageSize: pageSize,
      );
      if (_disposed) return;
      if (refresh) {
        records
          ..clear()
          ..addAll(page.list);
      } else {
        final known = records.map((item) => item.id).toSet();
        records.addAll(page.list.where((item) => !known.contains(item.id)));
      }
      _recordsPage = page.page > 0
          ? page.page
          : (refresh ? 1 : _recordsPage + 1);
      recordsHasMore =
          page.list.length >= page.pageSize && records.length < page.total;
    } catch (error) {
      if (_disposed) return;
      recordsError = messageOf(error);
    }
    recordsLoading = false;
    recordsLoadingMore = false;
    _notify();
  }

  /// 发一次抽奖请求。成功返回 true，结果暂存在 [_pending] 等动画揭晓。
  Future<bool> draw() async {
    if (drawing) return false;
    final reason = blockReason();
    if (reason != null) {
      notice = reason;
      _notify();
      return false;
    }
    drawing = true;
    notice = null;
    result = null;
    _pending = null;
    _notify();
    try {
      _pending = await _api.lotteryDraw();
      drawing = false;
      _notify();
      return true;
    } catch (error) {
      if (_disposed) return false;
      notice = messageOf(error);
      drawing = false;
      _notify();
      return false;
    }
  }

  /// 动画结束：把暂存结果放出来；重复调用不会覆盖已揭晓结果。
  void reveal() {
    if (_pending == null) return;
    result = _pending;
    _pending = null;
    _notify();
  }

  /// 揭晓后刷新次数与记录，保留当前结果卡。
  Future<void> refreshAfterReveal() async {
    try {
      final fresh = await _api.lotteryInfo();
      if (_disposed) return;
      info = fresh;
      _notify();
    } catch (_) {
      // 次数刷新失败不撤掉结果；下次进入页面会重拉。
    }
    await loadRecords();
  }

  void clearResult() {
    result = null;
    notice = null;
    _notify();
  }

  bool get hasMoreRecords => recordsHasMore;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
