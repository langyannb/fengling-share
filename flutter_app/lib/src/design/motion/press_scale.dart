import 'dart:async';

import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/gestures.dart' show kLongPressTimeout, kTouchSlop;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// 按压回弹：按下缩到 [pressedScale]，长按再缩到 [longPressScale]，
/// 松手用 [AppMotion.pressSpring] 弹回 1。
///
/// 只改 transform，不触发布局。命中用 [HitTestBehavior.opaque]：玻璃路径的
/// 卡片表面是 shader 画的，本身不在命中里，deferToChild 会把卡片的空白边
/// 变成点不到的洞。
///
/// 缩的是**卡片的表面**，不是内容：卡片里放 [PressInvariant] 的地方会反向
/// 缩放抵消外层，所以按下时图标和文字原地不动（以前整块一起缩到底，图标跟着
/// 往卡片中心滑 4dp、还被 0.97 重采样糊一层）。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.98,
    this.longPressScale = 0.97,
    this.enableLongPress = true,
    this.onPressDown,
    this.longPressHaptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final double longPressScale;

  /// 长按 500ms 再缩一档；聊天气泡不要触发 tap 的场合保持 true 即可。
  final bool enableLongPress;

  /// 按下瞬间（不是松手）的回调，返回键在这里给 selectionClick。
  final VoidCallback? onPressDown;

  /// 长按的 mediumImpact。已经有自己的触觉（如 prism 长按菜单）时关掉。
  final bool longPressHaptic;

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

  Timer? _longTimer;
  Offset? _downAt;
  bool _moved = false;

  /// 长按结束后，这一次 pointer 的 tap 要吞掉；下一次按下再复位。
  bool _swallowTap = false;

  @override
  void dispose() {
    _longTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _springTo(double target, {double velocity = 0}) {
    debugPrint('PS spring state=${identityHashCode(this)} c=${_controller.value} -> $target');
    if (disableAnimationsOf(context)) {
      _controller.value = target;
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        AppMotion.pressSpring,
        _controller.value,
        target,
        velocity,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint('PS after frame state=${identityHashCode(this)} c=${_controller.value}');
    });
  }

  void _down(PointerDownEvent event) {
    _swallowTap = false;
    _downAt = event.position;
    _moved = false;
    widget.onPressDown?.call();
    _springTo(widget.pressedScale);
    _longTimer?.cancel();
    if (widget.enableLongPress) {
      _longTimer = Timer(kLongPressTimeout, _longPress);
    }
  }

  void _move(PointerMoveEvent event) {
    final start = _downAt;
    if (start == null || _moved) return;
    if ((event.position - start).distance > kTouchSlop) {
      _moved = true;
      _longTimer?.cancel();
    }
  }

  void _longPress() {
    if (!mounted || _moved) return;
    _swallowTap = true;
    if (widget.longPressHaptic) {
      HapticFeedback.mediumImpact();
    }
    _springTo(widget.longPressScale);
  }

  void _up() {
    _longTimer?.cancel();
    _longTimer = null;
    _downAt = null;
    _springTo(1, velocity: _controller.velocity);
  }

  void _handleTap() {
    if (_swallowTap) {
      _swallowTap = false;
      return;
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('PS build state=${identityHashCode(this)} c=${_controller.value}');
    final pressed = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: _controller.value,
          child: _PressFactor(value: _controller.value, child: child!),
        ),
        child: widget.child,
      ),
    );
    final onTap = widget.onTap;
    if (onTap == null) return pressed;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      child: pressed,
    );
  }
}

/// 外层当前的按压比例（1 = 没按）。
class _PressFactor extends InheritedWidget {
  const _PressFactor({required this.value, required super.child});

  final double value;

  @override
  bool updateShouldNotify(_PressFactor oldWidget) => value != oldWidget.value;
}

/// 内容反向缩放：卡片的面可以缩，图标与文字必须原地不动。
///
/// 放在卡片表面的 child 里面（`AppCard` 已经这么包），和 [PressScale] 共用
/// 同一个中心 → 两次变换正好抵消，内容像素级稳定，也不会被重采样。
class PressInvariant extends StatelessWidget {
  const PressInvariant({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final value = context
        .dependOnInheritedWidgetOfExactType<_PressFactor>()
        ?.value;
    // 结构必须恒定：以前未按下时直接返回 child、按下时包一层 Transform，
    // 按下那一刻整棵子树重建 —— 输入框丢焦点、tap 被取消（「点两次才响应」）。
    return Transform.scale(
      scale: value == null || value == 1 ? 1 : 1 / value,
      child: child,
    );
  }
}
