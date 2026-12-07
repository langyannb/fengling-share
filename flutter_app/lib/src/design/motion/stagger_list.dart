import 'package:flutter/widgets.dart';

import '../../theme/tokens.dart';

/// 第 [index] 项的入场延迟；超出 [animateCount] 的项不参与动画，返回 zero。
///
/// 长列表只动画首屏可见的那几项，滚动出来的一律直接显示。
Duration staggerDelay(
  int index, {
  int animateCount = 10,
  Duration interval = AppMotion.stagger,
}) {
  if (index < 0 || index >= animateCount) return Duration.zero;
  return interval * index;
}

/// [StaggerList] 一条动画从 0 跑到 1 的总时长。
Duration staggerDuration({
  int animateCount = 10,
  Duration interval = AppMotion.stagger,
  Duration enter = AppMotion.enter,
}) {
  if (animateCount <= 0) return Duration.zero;
  return interval * (animateCount - 1) + enter;
}

/// 列表项按 index 渐进出现（默认间隔 40ms）。
///
/// 一个 controller 驱动全部 Interval，首帧 opacity 就是 0，不会先闪完整内容。
/// 超出 [animateCount] 的项不包动画，避免长列表每项都建 Animation。
class StaggerList extends StatefulWidget {
  const StaggerList({
    super.key,
    required this.children,
    this.animateCount = 10,
    this.offset = 14,
  });

  final List<Widget> children;

  /// 只对前 [animateCount] 项做动画；滚动出来的不再动画。
  final int animateCount;

  /// 入场时向上位移的距离。
  final double offset;

  @override
  State<StaggerList> createState() => _StaggerListState();
}

class _StaggerListState extends State<StaggerList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: staggerDuration(animateCount: widget.animateCount),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (disableAnimationsOf(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widget.children,
      );
    }
    final total = _controller.duration?.inMicroseconds ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (i >= widget.animateCount || total == 0)
            widget.children[i]
          else
            _StaggerItem(
              animation: CurvedAnimation(
                parent: _controller,
                curve: _intervalFor(i, total),
              ),
              offset: widget.offset,
              child: widget.children[i],
            ),
      ],
    );
  }

  Interval _intervalFor(int index, int total) {
    final begin = staggerDelay(index, animateCount: widget.animateCount);
    final end = begin + AppMotion.enter;
    return Interval(
      (begin.inMicroseconds / total).clamp(0.0, 1.0).toDouble(),
      (end.inMicroseconds / total).clamp(0.0, 1.0).toDouble(),
      curve: AppMotion.fade,
    );
  }
}

class _StaggerItem extends StatelessWidget {
  const _StaggerItem({
    required this.animation,
    required this.offset,
    required this.child,
  });

  final Animation<double> animation;
  final double offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0).toDouble();
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, offset * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
