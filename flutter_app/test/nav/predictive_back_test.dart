import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/widgets.dart' show PredictiveBackRoute;
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/nav/predictive_back.dart';

class _FakeRoute implements PredictiveBackRoute {
  const _FakeRoute({this.top = true, this.canPop = true});

  final bool top;
  final bool canPop;

  @override
  bool get isCurrent => top;

  @override
  bool get popGestureEnabled => canPop;

  @override
  void handleStartBackGesture({double progress = 0.0}) {}

  @override
  void handleUpdateBackGestureProgress({required double progress}) {}

  @override
  void handleCancelBackGesture() {}

  @override
  void handleCommitBackGesture() {}
}

/// 手指还在划：有触点、进度在中间，才是能预览的手势。
PredictiveBackEvent _drag({double progress = 0.3}) =>
    PredictiveBackEvent.fromMap({
      'progress': progress,
      'swipeEdge': SwipeEdge.left.index,
      'touchOffset': [10, 300],
    });

/// 系统返回键 / 无障碍返回：没有触点。
PredictiveBackEvent get _button => PredictiveBackEvent.fromMap({
  'progress': 0.0,
  'swipeEdge': SwipeEdge.left.index,
});

void main() {
  test('栈顶、能 pop 的手势交给页面预览', () {
    expect(takesPredictiveBack(_FakeRoute(), _drag()), isTrue);
  });

  test('不在栈顶的页面不应答（它只是还活在栈里）', () {
    expect(takesPredictiveBack(_FakeRoute(top: false), _drag()), isFalse);
  });

  test('PopScope 拦住的页面没有预览', () {
    expect(takesPredictiveBack(_FakeRoute(canPop: false), _drag()), isFalse);
  });

  test('按钮返回不走预览，直接交给系统', () {
    expect(takesPredictiveBack(_FakeRoute(), _button), isFalse);
  });

  test('没有路由（对话框之类）时不应答', () {
    expect(takesPredictiveBack(null, _drag()), isFalse);
  });
}
