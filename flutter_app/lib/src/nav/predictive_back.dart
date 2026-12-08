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
  PredictiveBackRoute? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _route = route is PredictiveBackRoute ? route : null;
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
    if (!takesPredictiveBack(route, backEvent)) return false;
    route!.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    _route?.handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);
  }

  @override
  void handleCancelBackGesture() => _route?.handleCancelBackGesture();

  @override
  void handleCommitBackGesture() => _route?.handleCommitBackGesture();

  @override
  Widget build(BuildContext context) => widget.child;
}
