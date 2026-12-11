import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/realtime/reconnect_policy.dart';

void main() {
  test('退避序列 1s→2s→4s→8s→16s→30s 并封顶 30s', () {
    final policy = ReconnectPolicy(jitterWindow: Duration.zero);
    final sequence = [for (var i = 0; i < 7; i++) policy.next().inMilliseconds];
    expect(sequence, [1000, 2000, 4000, 8000, 16000, 30000, 30000]);
    expect(policy.attempt, 6);
  });

  test('连接成功后 reset 回到 1s', () {
    final policy = ReconnectPolicy(jitterWindow: Duration.zero);
    policy.next();
    policy.next();
    expect(policy.attempt, 2);
    policy.reset();
    expect(policy.attempt, 0);
    expect(policy.next(), const Duration(seconds: 1));
  });

  test('抖动落在 0-500ms 内，不改变上限', () {
    final policy = ReconnectPolicy(random: Random(1));
    for (var i = 0; i < 20; i++) {
      final wait = policy.next();
      final exponent = min(i, 5);
      final base = min(30000, 1000 << exponent);
      expect(wait.inMilliseconds, greaterThanOrEqualTo(base));
      expect(wait.inMilliseconds, lessThanOrEqualTo(base + 500));
    }
  });
}
