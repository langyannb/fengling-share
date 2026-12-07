import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// 按压回弹：按下缩到 0.97，松手用 dropletSpring 弹回 1。
///
/// 只改 transform，不触发布局；[onTap] 为空时只做视觉，点击交给里面已有的
/// 按钮（如 prism.Card）。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.release,
    value: 1,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (disableAnimationsOf(context)) return;
    _controller.animateTo(
      widget.pressedScale,
      duration: AppMotion.press,
      curve: AppMotion.fade,
    );
  }

  void _up() {
    if (disableAnimationsOf(context)) return;
    _controller.animateTo(
      1,
      duration: AppMotion.release,
      curve: AppMotion.settle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pressed = Listener(
      onPointerDown: _down,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) =>
            Transform.scale(scale: _controller.value, child: child),
        child: widget.child,
      ),
    );
    final onTap = widget.onTap;
    if (onTap == null) return pressed;
    return GestureDetector(onTap: onTap, child: pressed);
  }
}
