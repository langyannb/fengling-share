import 'dart:async';

/// 轮询直到条件成立（测试里避免和具体实现时序耦合）。
Future<void> waitUntil(
  FutureOr<bool> Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
  Duration interval = const Duration(milliseconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    if (await predicate()) return;
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('waitUntil 超时', timeout);
    }
    await Future<void>.delayed(interval);
  }
}
