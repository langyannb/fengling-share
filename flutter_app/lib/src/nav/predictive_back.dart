import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/widgets.dart';

import '../design/tokens.dart';

/// 这个页面该不该接住一次预测返回：只有栈顶、能 pop、且不是按钮触发的
/// 返回才有手势可以跟。
///
/// [PredictiveBackRoute.popGestureEnabled] 已经排除了首路由（根页面）和
/// `PopScope(canPop: false)` 的页面，所以它们不会进预测预览。
bool takesPredictiveBack(
  PredictiveBackRoute? route,
  PredictiveBackEvent event,
) =>
    route != null &&
    !event.isButtonEvent &&
    route.isCurrent &&
    route.popGestureEnabled;

/// 只有从左边沿起手的预览是对的。
///
/// prism 的页面转场只认「向阅读端退出去」一个方向（`(1 - 动画值) * 宽度`）。
/// 从右边沿往左划时手指向左、页面却向右，预览比没有还糟，所以先让它退回
/// 普通返回；等导航层有了认方向的转场再放开（见 docs/anim-system.md）。
bool predictiveBackEdgeSupported(PredictiveBackEvent event) =>
    event.swipeEdge == SwipeEdge.left;

/// 把 Android 13+ 的预测返回手势接到本页所在的路由上：手势进行中让路由的
/// 转场动画跟着手指走，松手时提交 pop 或回弹。
///
/// prism 的页面转场不是 Material 的（没有 `pageTransitionsTheme`，
/// `PredictiveBackPageTransitionsBuilder` 用不上），所以这里只做
/// 「手势 → 路由动画」这一段的映射，动画本身仍由 prism 的转场画。
///
/// 挂在 PageBody 上：每个路由里一份，只有当前路由那份会应答手势。
class PredictiveBackScope extends StatefulWidget {
  const PredictiveBackScope({super.key, required this.child});

  final Widget child;

  @override
  State<PredictiveBackScope> createState() => _PredictiveBackScopeState();
}

class _PredictiveBackScopeState extends State<PredictiveBackScope>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// 本页所在的路由；对话框 / 弹出层不是页面路由，不参与。
  PageRoute<dynamic>? _route;

  /// 这一次手势是不是本页接住的。
  ///
  /// 重复的 start（系统重发、多个观察者）与没有 start 的 update/commit/cancel
  /// 都不理：把已经走到一半的路由动画再写回原位，就是用户看到的
  /// 「先回到最前面，顿一下，再退出去」。
  bool _active = false;

  /// 路由动画值：1 停在原位、0 已经退出去；系统的 progress 正好相反。
  double _value = 1;

  /// 这一次手势要不要让页面跟手指走。
  ///
  /// 从右边沿起手时不跟：prism 的转场只会往右退，跟手就是手指向左、页面
  /// 向右。这里仍然接住手势（否则 commit 会和回弹抢同一个动画），只是把
  /// 页面停在原位，松手再按普通返回退出。
  bool _tracksFinger = true;

  /// 取消手势的回弹。框架自带的 `handleCancelBackGesture` 是
  /// `controller.forward()`：匀速走完、末帧急停，和普通返回的弹簧不是一种
  /// 手感。这里用 prism 拖拽返回同一根释放弹簧自己走，走完再把状态还给框架。
  late final AnimationController _release = AnimationController(
    vsync: this,
    duration: AppMotion.release,
  )..addListener(_followRelease);

  /// 回弹被新手势打断时，上一次的收尾必须作废；否则会在新手势中途
  /// `didStopUserGesture`。
  int _releaseEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _route = route is PageRoute ? route : null;
  }

  @override
  void dispose() {
    _releaseEpoch++;
    _release
      ..removeListener(_followRelease)
      ..dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _followRelease() {
    final route = _route;
    if (route == null) return;
    _value = _release.value.clamp(0.0, 1.0);
    route.handleUpdateBackGestureProgress(progress: 1 - _value);
  }

  void _stopRelease() {
    _releaseEpoch++;
    if (_release.isAnimating) {
      _release.stop();
    }
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final route = _route;
    // 同一手势重复 start 保持进度；上一次没收尾的 active 不能带到新页面
    // （否则它的 commit 会把新页面 pop 掉）。
    if (_active && route != null && route.isCurrent) return true;
    _active = false;
    // 本页仍是栈顶时的任何新返回（含按钮返回）都接管当前动画：继续让回弹
    // 写同一个 controller，会和接下来的 pop/预览抢。
    if (route != null && route.isCurrent) _stopRelease();
    if (!takesPredictiveBack(route, backEvent)) return false;
    _active = true;
    debugPrint(
      'PB start edge=${backEvent.swipeEdge} progress=${backEvent.progress} route=${route.hashCode}',
    );
    _tracksFinger =
        predictiveBackEdgeSupported(backEvent) && backEvent.progress < 1;
    _value = _tracksFinger ? (1 - backEvent.progress).clamp(0.0, 1.0) : 1.0;
    route!.handleStartBackGesture(progress: _value);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_active || !_tracksFinger) return;
    debugPrint(
      'PB update progress=${backEvent.progress} value=${(1 - backEvent.progress).clamp(0.0, 1.0)}',
    );
    _value = (1 - backEvent.progress).clamp(0.0, 1.0);
    _route?.handleUpdateBackGestureProgress(progress: _value);
  }

  @override
  void handleCancelBackGesture() {
    debugPrint('PB cancel active=$_active value=$_value');
    if (!_active) return;
    _active = false;
    final route = _route;
    if (route == null) return;
    // 手势期间页面已经不是栈顶（别处导航走了）：只收尾，不再回弹。
    if (!route.isCurrent) {
      route.handleCancelBackGesture();
      return;
    }
    final from = _value.clamp(0.0, 1.0);
    if (from >= 1 || disableAnimationsOf(context)) {
      route.handleUpdateBackGestureProgress(progress: 0);
      route.handleCancelBackGesture();
      return;
    }
    final epoch = ++_releaseEpoch;
    _release.value = from;
    _release
        .animateWith(SpringSimulation(AppMotion.releaseSpring, from, 1, 0))
        .whenCompleteOrCancel(() {
          debugPrint(
            'PB release done epoch=$epoch current=$_releaseEpoch value=$_release.value',
          );
          // 新手势已经接管：让它继续，别在这里提前结束 user gesture。
          if (!mounted || epoch != _releaseEpoch) return;
          route.handleUpdateBackGestureProgress(progress: 0);
          route.handleCancelBackGesture();
        });
  }

  @override
  void handleCommitBackGesture() {
    debugPrint(
      'PB commit active=$_active value=$_value route=${_route?.hashCode}',
    );
    if (!_active) return;
    _active = false;
    final route = _route;
    final navigator = route?.navigator;
    if (route == null || navigator == null) return;
    // 先从手指停下的位置 pop，让路由自己的弹簧接着走。框架的 commit 之后
    // 还会在 controller 上再 animateBack 一次（匀速），把弹簧盖掉，
    // 看起来就是「顿一下再退」。
    navigator.pop();
    route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
