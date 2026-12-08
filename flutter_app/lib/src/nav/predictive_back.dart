import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter/widgets.dart';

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

/// 把 Android 13+ 的预测返回手势接到本页所在的路由上：手势进行中让路由的
/// 转场动画跟着手指走，松手时提交 pop 或回弹。
///
/// prism 的页面转场不是 Material 的（没有 `pageTransitionsTheme`，
/// `PredictiveBackPageTransitionsBuilder` 用不上），所以只取它的
/// 「手势 → 路由动画」一段，动画本身仍旧由 prism 的转场画。
///
/// 挂在 PageBody 上：每个路由里一份，只有当前路由那份会应答手势。
class PredictiveBackScope extends StatefulWidget {
  const PredictiveBackScope({super.key, required this.child});

  final Widget child;

  @override
  State<PredictiveBackScope> createState() => _PredictiveBackScopeState();
}

class _PredictiveBackScopeState extends State<PredictiveBackScope>
    with WidgetsBindingObserver {
  /// 本页所在的路由；对话框 / 弹出层不是页面路由，不参与。
  PageRoute<dynamic>? _route;

  /// 这一次手势是不是本页接住的。
  ///
  /// 重复的 start（系统重发、多个观察者）与没有 start 的 update/commit/cancel
  /// 都不理：把已经走到一半的路由动画再写回原位，就是用户看到的
  /// 「先回到最前面，顿一下，再退出去」。
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _route = route is PageRoute ? route : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // 路由的动画 1 是停在原位、0 是已经退出去，系统的 progress 正好相反。
  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final route = _route;
    if (_active && route != null) return true;
    if (!takesPredictiveBack(route, backEvent)) return false;
    _active = true;
    route!.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_active) return;
    _route?.handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (!_active) return;
    _active = false;
    _route?.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_active) return;
    _active = false;
    final route = _route;
    final navigator = route?.navigator;
    if (route == null || navigator == null) return;
    // 先从手指停下的位置 pop，让路由自己的关闭转场接着走。框架的
    // handleCommitBackGesture 还会用自己的曲线 animateBack 一次（最长 800ms、
    // 先快后慢），把路由的弹簧盖掉，看起来就是「顿一下再退」。先 pop 之后路由
    // 不再是栈顶，框架那一支自己跳过，只把手势状态收尾。
    navigator.pop();
    route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
