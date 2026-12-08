import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// 按压回弹：按下缩到 0.97，松手用 dropletSpring 弹回 1。
///
/// 只改 transform，不触发布局。命中用 [HitTestBehavior.opaque]：玻璃路径的
/// 卡片表面是 shader 画的，本身不在命中里，deferToChild 会把卡片的空白边
/// 变成点不到的洞。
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
      behavior: HitTestBehavior.opaque,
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: pressed,
    );
  }
}
