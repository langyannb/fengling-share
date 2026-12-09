import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/widgets.dart';

import '../design/tokens.dart';
import 'app_page_route.dart';
import 'page_motion.dart';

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

/// 普通 prism 页面只有从左边沿起手的预览是对的。
///
/// 它们只认「向阅读端退出去」一个方向；[AppPageRoute] 自己会认方向，
/// 不经过这里。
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

  /// 这一次手势是不是 [AppPageRoute]（认方向的那类）。
  AppPageRoute<dynamic>? _appRoute;

  /// 这一次手势要不要让页面跟手指走。
  ///
  /// [AppPageRoute] 左右沿都跟；普通 prism 页面只有左边沿跟手，右沿会把
  /// 页面停在原位、松手按普通返回退出（它的转场只会往右退，反着跟更糟）。
  bool _tracksFinger = true;

  /// 取消手势的回弹。框架自带的 `handleCancelBackGesture` 是
  /// `controller.forward()`：匀速走完、末帧急停，和普通返回的弹簧不是一种
  /// 手感。这里用 prism 拖拽返回同一根释放弹簧自己走，走完再把状态还给框架。
  late final AnimationController _release;

  /// 回弹被新手势打断时，上一次的收尾必须作废；否则会在新手势中途
  /// `didStopUserGesture`。
  int _releaseEpoch = 0;

  @override
  void initState() {
    super.initState();
    _release = AnimationController(vsync: this, duration: AppMotion.release)
      ..addListener(_followRelease);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _route = route is PageRoute ? route : null;
  }

  void _followRelease() {
    final route = _route;
    if (route == null) return;
    _value = _release.value.clamp(0.0, 1.0);
    route.handleUpdateBackGestureProgress(progress: _value);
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
    final AppPageRoute<dynamic>? app = route is AppPageRoute ? route : null;
    if (app != null && app.level == PageMotionLevel.off) return false;
    if (app == null && !predictiveBackEdgeSupported(backEvent)) return false;
    _active = true;
    _appRoute = app;
    _tracksFinger = app != null || backEvent.progress < 1;
    _value = _tracksFinger ? (1 - backEvent.progress).clamp(0.0, 1.0) : 1.0;
    app?.beginGesture(backEvent.swipeEdge);
    route!.handleStartBackGesture(progress: _value);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_active || !_tracksFinger) return;
    _value = (1 - backEvent.progress).clamp(0.0, 1.0);
    _route?.handleUpdateBackGestureProgress(progress: _value);
  }

  @override
  void handleCancelBackGesture() {
    if (!_active) return;
    _active = false;
    final route = _route;
    if (route == null) return;
    // 手势期间页面已经不是栈顶（别处导航走了）：只收尾，不再回弹。
    if (!route.isCurrent) {
      _finishGesture();
      route.handleCancelBackGesture();
      return;
    }
    final from = _value.clamp(0.0, 1.0);
    if (from >= 1 || disableAnimationsOf(context)) {
      route.handleUpdateBackGestureProgress(progress: 1);
      route.handleCancelBackGesture();
      _finishGesture();
      return;
    }
    final epoch = ++_releaseEpoch;
    _release.value = from;
    _release
        .animateWith(SpringSimulation(AppMotion.releaseSpring, from, 1, 0))
        .whenCompleteOrCancel(() {
          // 新手势已经接管：让它继续，别在这里提前结束 user gesture。
          if (!mounted || epoch != _releaseEpoch) return;
          route.handleUpdateBackGestureProgress(progress: 1);
          route.handleCancelBackGesture();
          _finishGesture();
        });
  }

  @override
  void handleCommitBackGesture() {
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

  void _finishGesture() {
    _appRoute?.endGesture();
    _appRoute = null;
  }

  @override
  void dispose() {
    _releaseEpoch++;
    _finishGesture();
    _release
      ..removeListener(_followRelease)
      ..dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
