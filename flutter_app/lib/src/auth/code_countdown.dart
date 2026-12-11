import 'package:flutter/foundation.dart';

/// 验证码倒计时状态（纯逻辑，页面负责每秒 tick 一次）。
class CountdownState {
  CountdownState({int seconds = 60}) : _seconds = seconds;

  final int _seconds;
  int _remaining = 0;

  int get remaining => _remaining;

  bool get active => _remaining > 0;

  /// 从 [seconds] 重新开始（默认构造时的 60 秒）。
  void start([int? seconds]) => _remaining = seconds ?? _seconds;

  /// 减 1 秒；返回 true 表示这一秒状态有变化。
  bool tick() {
    if (_remaining <= 0) return false;
    _remaining--;
    return true;
  }
}

/// 页面用的倒计时：状态变化通知 UI，计时器由 [start] 建、[stop] 取消。
class VerificationCountdown extends ChangeNotifier {
  VerificationCountdown({int seconds = 60})
      : state = CountdownState(seconds: seconds);

  final CountdownState state;

  void start([int? seconds]) {
    state.start(seconds);
    notifyListeners();
  }

  /// 页面定时器每 tick 调用；到 0 时返回 true 让调用方取消计时器。
  bool tick() {
    if (!state.tick()) return true;
    notifyListeners();
    return !state.active;
  }
}
