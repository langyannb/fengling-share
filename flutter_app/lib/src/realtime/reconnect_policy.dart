import 'dart:math';

/// 重连退避：1s → 2s → 4s → 8s → 16s → 30s，带 0-500ms 抖动。
///
/// 与旧 Kotlin 版 `MessageService` 的序列一致（`BASE_BACKOFF_MS shl exp` + 0-500ms）。
class ReconnectPolicy {
  ReconnectPolicy({
    this.base = const Duration(seconds: 1),
    this.max = const Duration(seconds: 30),
    this.jitterWindow = const Duration(milliseconds: 500),
    Random? random,
  }) : _random = random ?? Random();

  final Duration base;
  final Duration max;
  final Duration jitterWindow;
  final Random _random;

  int _attempt = 0;

  /// 已经连续失败的次数（连上后 [reset]）。
  int get attempt => _attempt;

  Duration next() {
    _attempt = min(_attempt + 1, 6);
    final exp = _attempt - 1;
    final delayMs = min(max.inMilliseconds, base.inMilliseconds << exp);
    final jitter = jitterWindow.inMilliseconds <= 0
        ? 0
        : _random.nextInt(jitterWindow.inMilliseconds + 1);
    return Duration(milliseconds: delayMs + jitter);
  }

  void reset() => _attempt = 0;
}
