import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../pages/detail_page.dart';
import '../theme/tokens.dart';

/// 进详情页的 shared-axis 转场：新页面不做横向滑动，容器只做
/// scale + fade + 圆角收拢，配合 [AppHero] 的图标直线落位。
///
/// 继承 prism 的 [prism.CardPageRoute]，保留它的路由作用域（玻璃/表面层级）、
/// 键盘 inset 保持、边缘拖拽返回与预测返回；只替换「页面怎么进来」这一段。
class DetailPageRoute<T> extends prism.CardPageRoute<T> {
  DetailPageRoute({required super.builder});

  /// 容器落位时长；返回比进来略快，退场不拖住原页面。
  static const Duration openDuration = Duration(milliseconds: 340);
  static const Duration closeDuration = Duration(milliseconds: 280);

  /// 起手缩放：只放大 6%，像卡片长成整页，而不是整页从远处飞进来。
  static const double startScale = 0.94;

  @override
  Duration get transitionDuration => openDuration;

  @override
  Duration get reverseTransitionDuration => closeDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final Widget transition;
    if (isDragBackActive) {
      // 拖拽返回要跟手：回到 prism 的横向跟随，松手后照旧回弹。
      transition = prism.dragBackSlide(context, animation, child);
    } else if (disableAnimationsOf(context)) {
      transition = child;
    } else {
      transition = _ContainerTransform(
        animation: animation,
        radius: prism.displayRadiusOf(context),
        child: child,
      );
    }
    return dragBackDetector(transition);
  }
}

/// 容器变换：整页原地放大 + 淡入 + 圆角从 28 收到 0。
///
/// 只动 opacity/transform/clip，不改布局；`animation` 反向时严格倒放。
class _ContainerTransform extends StatelessWidget {
  const _ContainerTransform({
    required this.animation,
    required this.radius,
    required this.child,
  });

  final Animation<double> animation;
  final BorderRadius radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        final t = AppMotion.fade.transform(value);
        if (t >= 1) return child!;
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: startScaleFor(t),
            alignment: Alignment.center,
            child: ClipRRect(
              borderRadius: BorderRadius.lerp(
                BorderRadius.circular(28),
                radius,
                t,
              )!,
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }

  static double startScaleFor(double t) =>
      DetailPageRoute.startScale + (1 - DetailPageRoute.startScale) * t;
}

/// 打开软件详情：所有入口都走这里，保证转场一致。
Future<T?> openAppDetail<T>(
  BuildContext context, {
  required int appId,
  String? heroScope,
}) => Navigator.of(context).push<T>(
  DetailPageRoute<T>(
    builder: (_) => AppDetailPage(appId: appId, heroScope: heroScope),
  ),
);
