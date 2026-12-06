import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/auth/code_countdown.dart';

void main() {
  test('CountdownState：start 后逐秒递减，到 0 停止', () {
    final state = CountdownState(seconds: 3);
    expect(state.active, isFalse);

    state.start();
    expect(state.remaining, 3);
    expect(state.active, isTrue);

    expect(state.tick(), isTrue);
    expect(state.remaining, 2);
    expect(state.tick(), isTrue);
    expect(state.remaining, 1);
    expect(state.tick(), isTrue);
    expect(state.remaining, 0);
    expect(state.active, isFalse);
    expect(state.tick(), isFalse);
  });

  test('start 可覆盖秒数；重复 start 重置', () {
    final state = CountdownState(seconds: 60);
    state.start(10);
    expect(state.remaining, 10);
    state.tick();
    state.start();
    expect(state.remaining, 60);
  });

  test('VerificationCountdown 每次 tick 通知，到 0 返回 true', () {
    final countdown = VerificationCountdown(seconds: 2);
    var notifications = 0;
    countdown.addListener(() => notifications++);

    countdown.start();
    expect(notifications, 1);

    expect(countdown.tick(), isFalse);
    expect(countdown.state.remaining, 1);
    expect(notifications, 2);

    expect(countdown.tick(), isTrue);
    expect(countdown.state.remaining, 0);
    expect(notifications, 3);

    // 已经到 0 再 tick 不通知，调用方可以安全取消计时器。
    expect(countdown.tick(), isTrue);
    expect(notifications, 3);
  });
}
