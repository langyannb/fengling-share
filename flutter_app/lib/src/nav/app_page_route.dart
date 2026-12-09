import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/tokens.dart';
import 'page_motion.dart';

/// 页面转场：在 prism `CardPageRoute` 的路由作用域、键盘 inset、玻璃层级
/// 之上，只换「页面怎么进来」。
///
/// - `horizontal`：整页横向滑入/退出（右进右出）。
/// - `container`：原地放大 + 淡入 + 圆角收拢（详情）。
/// - `rise`：自下而上 + 压暗（聊天/任务页）。
/// - `fade`：淡入 + 微缩放（工具页）。
///
/// 所有时长/弹簧/起手参数来自 [PageMotionSpec]；`off` 时直接瞬时。
class AppPageRoute<T> extends prism.CardPageRoute<T> {
  AppPageRoute({
    required this.kind,
    required this.level,
    required super.builder,
    super.settings,
  }) : assert(kind != PageMotionKind.popup, 'popup 不是页面路由');

  final PageMotionKind kind;
  final PageMotionLevel level;

  PageMotionSpec get spec => PageMotionSpec.of(kind, level);

  /// 给下面那层 prism 路由看的「被盖住多少」。
  ///
  /// prism 的上一页用 `secondary + coveringOverdrag` 算自己的位置；把这个
  /// notifier 覆盖掉，就能让 prism 的上一页也镜像/停在原位，而不必改它。
  final _underParallax = ValueNotifier<double>(0);

  bool _disposed = false;

  @override
  ValueListenable<double> get dragBackOverdrag => _underParallax;

  @override
  SpringDescription get openSpring => spec.spring;

  @override
  SpringDescription get closeSpring => spec.spring;

  @override
  Duration get transitionDuration => spec.open;

  @override
  Duration get reverseTransitionDuration => spec.close;

  @override
  void install() {
    super.install();
    animation?.addListener(_syncParallax);
    _syncParallax();
  }

  @override
  void dispose() {
    _disposed = true;
    animation?.removeListener(_syncParallax);
    _underParallax.dispose();
    super.dispose();
  }

  @override
  TickerFuture didPush() {
    final future = super.didPush();
    if (spec.instant) controller?.value = 1;
    return future;
  }

  @override
  bool didPop(T? result) {
    final popped = super.didPop(result);
    if (popped && spec.instant) controller?.value = 0;
    return popped;
  }

  void _syncParallax() {
    if (_disposed) return;
    final value = (animation?.value ?? 1).clamp(0.0, 1.0);
    // 横向：上一页用 prism 自己的 0.3 屏错开；容器/自下而上/淡入让上一页停住。
    _underParallax.value = kind == PageMotionKind.horizontal ? 0 : -value;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (spec.instant) return child;
    final page = switch (kind) {
      PageMotionKind.horizontal => _HorizontalTransition(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        child: child,
      ),
      PageMotionKind.container => _ContainerTransition(
        animation: animation,
        startScale: spec.startScale,
        child: child,
      ),
      PageMotionKind.rise => _RiseTransition(
        animation: animation,
        fraction: spec.riseFraction,
        child: child,
      ),
      PageMotionKind.fade => _FadeTransition(
        animation: animation,
        startScale: spec.startScale,
        child: child,
      ),
      PageMotionKind.popup => child,
    };
    return dragBackDetector(_EnterPolish(animation: animation, child: page));
  }
}

/// 页面进入时内容从模糊到清晰：blur 12 → 0、opacity 0 → 1、scale 0.98 → 1。
/// 只在 push（animation 正向）做一次，返回不做。
class _EnterPolish extends StatelessWidget {
  const _EnterPolish({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        if (disableAnimationsOf(context) ||
            animation.status != AnimationStatus.forward) {
          return child!;
        }
        final value = animation.value.clamp(0.0, 1.0);
        if (value >= 1) return child!;
        final t = AppMotion.fade.transform(value);
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: 0.98 + 0.02 * t,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 12 * (1 - t),
                sigmaY: 12 * (1 - t),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// 打开一个走新转场的页面。档位在 push 这一刻从 [PageMotionScope] 解析，
/// 覆盖、减少动效都在这里生效。
Future<T?> appPush<T>(
  BuildContext context,
  Widget page, {
  required PageMotionKind kind,
}) {
  assert(kind != PageMotionKind.popup, 'popup 不是页面路由');
  final level = PageMotionScope.of(context)
      .resolve(kind, reduceMotion: disableAnimationsOf(context));
  return Navigator.of(context)
      .push<T>(AppPageRoute<T>(kind: kind, level: level, builder: (_) => page));
}

/// 横向层级：整页平移，上一页反向 0.3 屏错开。
///
/// 一页进来和退出去的公式写在同一个 transform 里：
/// `dx = 方向 * ((1 - 本页动画) - 0.3 * 下一层动画) * 宽度`。
/// 这样推入和返回沿用同一个公式，不需要另写分支。
class _HorizontalTransition extends StatelessWidget {
  const _HorizontalTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final radius = prism.displayRadiusOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        final under = secondaryAnimation.value.clamp(0.0, 1.0);
        final dx = ((1 - value) - 0.3 * under) * width;
        if (dx.abs() < 0.01) return child!;
        return Transform.translate(
          offset: Offset(dx, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 16,
                  offset: Offset(-2, 0),
                ),
              ],
            ),
            child: ClipRRect(borderRadius: radius, child: child),
          ),
        );
      },
    );
  }
}

/// 容器变换：整页原地放大 + 淡入 + 圆角从 28 收到屏幕圆角。
class _ContainerTransition extends StatelessWidget {
  const _ContainerTransition({
    required this.animation,
    required this.startScale,
    required this.child,
  });

  final Animation<double> animation;
  final double startScale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = prism.displayRadiusOf(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        final t = AppMotion.fade.transform(value);
        if (t >= 1) return child!;
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: startScale + (1 - startScale) * t,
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
    );
  }
}

/// 自下而上：页面从底部升起并淡入，下面压暗 15%；上一页不动。
class _RiseTransition extends StatelessWidget {
  const _RiseTransition({
    required this.animation,
    required this.fraction,
    required this.child,
  });

  final Animation<double> animation;
  final double fraction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final value = animation.value.clamp(0.0, 1.0);
            if (value >= 1) return child!;
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.15 * (1 - value))),
                Transform.translate(
                  offset: Offset(0, (1 - value) * fraction * height),
                  child: Opacity(opacity: value, child: child),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// 淡入 + 微缩放：最短的一档，适合进来就干活的工具页。
class _FadeTransition extends StatelessWidget {
  const _FadeTransition({
    required this.animation,
    required this.startScale,
    required this.child,
  });

  final Animation<double> animation;
  final double startScale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        if (value >= 1) return child!;
        return Opacity(
          opacity: value,
          child: Transform.scale(
            scale: startScale + (1 - startScale) * value,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }
}
