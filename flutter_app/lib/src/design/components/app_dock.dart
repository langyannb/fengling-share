// 源自 FlClash (GPL-3.0) 的底栏实现：plugins/prism_ui/lib/navigation_dock.dart
// （我们锁定的 prism_ui ace24ee 与 FlClash 0.9.5 的 cae9a43 共用一个实现，
// `git diff` 在该文件上为空）。几何、弹簧、玻璃调用、按住拖拽换格、抬起时的
// 透镜内容重绘都照抄，只把目的地从 prism 的 Glyph 换成项目自己的图标 widget。
//
// 与上游的差异（都对应写在注释里）：图标 widget、未读角标、shader 不可用时
// 给三档做的静态降级分级、拖到两端时不做整条栏的拉伸（上游靠拉伸兜住出界，
// 这里直接夹在首末格）、标准档的边缘高光收窄。
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/hct/hct.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/theme_state.dart';
import '../../theme/tokens.dart';
import 'unread_badge.dart';

/// 底部导航的目的地：图标可以自带未读角标，标签一行。
class AppDockDestination {
  const AppDockDestination({
    required this.icon,
    required this.label,
    this.badge = 0,
  });

  final Widget icon;
  final String label;
  final int badge;
}

// ---- 以下常量与几何全部照抄 navigation_dock.dart ----------------------------

const double _barHeight = 62;
const double _barPadding = 4;
const double _edgeMargin = 21;
const double _shadowRoom = 8;
const double _maxItemExtent = 86;
const double _minCell = 54;
const double _titleRoom = 12;
const double _crowdedOverlap = 8.25;
const double _minFourLens = 94;
const double _fullWidthCount = 5;
const double _widestPhone = 440;
const double _labelGap = 1;
const double _labelInset = 2;
const double _contentLift = 1;
const double _lensGrowth = 8;
const double _lensMagnify = 0.16;
const double _liftSnap = 0.975;
const double _liftRelease = 0.04;

/// FlClash 的镜头旅行弹簧：400ms、bounce 0.15。
final SpringDescription _travelSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 400),
  bounce: 0.15,
);

/// 按下抬升成玻璃镜头：上游 _liftSpring，250ms、bounce 0。
final SpringDescription _liftSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 250),
);

/// 拖拽时镜头跟手的弹簧，上游 _followSpring：紧跟手指、到点不甩。
final SpringDescription _followSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 1024,
  ratio: 0.9,
);

/// 松手甩动时按 100ms 的位移外推落点（上游 _flingProjection）。
const Duration _flingProjection = Duration(milliseconds: 100);

const double _iconSize = 24;

/// 实物里底栏标签的字高约 10.7dp，prism 用 10。
const double _labelSize = 10.5;

const ({double rest, double reach, double most, double loose, double slack})
_fourSpread = (rest: 40 / 3, reach: 40, most: 22, loose: 28, slack: 82);

/// 悬浮底栏：62dp 胶囊、左右 21dp、镜头跨格滑动（400ms / bounce 0.15），
/// 按住左右拖拽时镜头跟手、松手吸附到最近的格。
///
/// 布局有两档（[DockMode]）：悬浮是上面这套；固定档通栏贴底、栏身盖住底部安全区，
/// 顶上一条分隔。镜头、弹簧、玻璃参数两档共用，不因布局改动。
class AppDock extends StatelessWidget {
  const AppDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static double heightOf(BuildContext context) =>
      _barHeight +
      MediaQuery.textScalerOf(context).scale(_labelSize) -
      _labelSize;

  static double _bottomMarginOf(BuildContext context) =>
      math.max(_edgeMargin, MediaQuery.paddingOf(context).bottom);

  static bool _dockedOf(BuildContext context) =>
      DockModeScope.of(context) == DockMode.docked;

  /// 列表滚到底要留的空白：整条底栏（含底部安全区）+ 一点呼吸。
  static double insetOf(BuildContext context) =>
      heightOf(context) +
      (_dockedOf(context)
          ? MediaQuery.paddingOf(context).bottom
          : _bottomMarginOf(context)) +
      AppSpacing.md;

  @override
  Widget build(BuildContext context) {
    final height = heightOf(context);
    final docked = _dockedOf(context);
    final scheme = prism.Theme.of(context).colorScheme;
    final bottom = docked
        ? MediaQuery.paddingOf(context).bottom
        : _bottomMarginOf(context);
    // 固定档贴底通栏：不留浮边、不留阴影位，顶上那条分隔就是栏身的边。
    final room = docked ? 0.0 : _shadowRoom;
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(
        docked ? 0 : _edgeMargin,
        room,
        docked ? 0 : _edgeMargin,
        docked ? 0 : bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: docked
                ? double.infinity
                : destinations.length >= _fullWidthCount
                ? _widestPhone - _edgeMargin * 2
                : destinations.length * _maxItemExtent + _barPadding * 4,
          ),
          child: SizedBox(
            // 测试用：栏身（玻璃/纯色表面）的盒子，量几何不靠私有类型。
            key: const ValueKey('dock-surface'),
            height: docked ? height + bottom : height,
            child: _DockSurface(
              docked: docked,
              // 固定档栏身压到屏幕底边，顶上补一条分隔；悬浮档自己就是一块浮片。
              hairline: docked ? scheme.outlineVariant : null,
              child: docked
                  // 安全区算在栏身里，图标文字仍在 62dp 的内容高度里居中。
                  ? Padding(
                      padding: EdgeInsets.only(bottom: bottom),
                      child: _DockBar(
                        destinations: destinations,
                        selectedIndex: selectedIndex,
                        onSelected: onSelected,
                      ),
                    )
                  : _DockBar(
                      destinations: destinations,
                      selectedIndex: selectedIndex,
                      onSelected: onSelected,
                    ),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: double.infinity,
      height: room + height + bottom,
      child: RepaintBoundary(child: LayoutBuilder(builder: (_, _) => bar)),
    );
  }
}

/// 底栏布局从根节点下发：页面只算底部留白，不用一路传控制器。
class DockModeScope extends InheritedWidget {
  const DockModeScope({
    super.key,
    required this.mode,
    required super.child,
  });

  final DockMode mode;

  static DockMode of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockModeScope>()?.mode ??
      DockMode.floating;

  @override
  bool updateShouldNotify(DockModeScope oldWidget) => mode != oldWidget.mode;
}

/// 玻璃三档：无=纯色、标准=轻模糊、极致=强模糊 + 折射。
///
/// shader 可用时交给 prism 的 LiquidGlass（它按 quality 把 haze/折射降级）；
/// shader 不可用时用 BackdropFilter 自己做两级模糊，保证三档仍然肉眼可分。
class _DockSurface extends StatelessWidget {
  const _DockSurface({
    required this.child,
    required this.docked,
    this.hairline,
  });

  final Widget child;
  final bool docked;
  final Color? hairline;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = GlassModeScope.modeOf(context);
    final quality = prism.LiquidGlassScope.qualityOf(context);
    final ultra = quality == prism.LiquidGlassQuality.ultra;
    final radius = docked
        ? BorderRadius.zero
        : BorderRadius.circular(AppRadii.pill);
    final surface = switch (mode) {
      GlassMode.shader => prism.LiquidGlass(
        style: _pillStyle(scheme, standard: !ultra),
        borderRadius: radius,
        shadows: docked ? const [] : _dockShadows(scheme),
        child: child,
      ),
      GlassMode.fallback => _FrostedSurface(
        radius: radius,
        blur: ultra ? 18 : 8,
        tint: prism.SurfaceLevel.card
            .colorOf(scheme)
            .withValues(alpha: ultra ? .72 : .88),
        rim: ultra ? .9 : .5,
        shadows: docked ? const [] : _dockShadows(scheme),
        child: child,
      ),
      GlassMode.off => DecoratedBox(
        decoration: ShapeDecoration(
          color: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
          shape: docked ? prism.AppShape.none : prism.AppShape.full,
          shadows: docked ? const [] : _dockShadows(scheme),
        ),
        child: child,
      ),
    };
    final hairline = this.hairline;
    if (hairline == null) return surface;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: hairline, width: 1)),
      ),
      child: surface,
    );
  }
}

/// 标准档没有雾面与色散，边缘只剩 rim 一层白光。实物参照是叠在白卡上拍的：
/// 白底把同一层光顶到看不见；我们底下叠的是列表卡（浅色 tone 90 上下），同一
/// 数值就读成一圈亮环。标准档把 rim 0.6→0.42（×0.7）、衰减宽度 1.3→0.9dp，
/// 让高光收回一条细线；极致档有折射分担，保持照抄值不动。
///
/// 这个 const 是 prism ace24ee 的 `LiquidGlassStyle.pill` 浅色值，只改了
/// rim / rimWidth；升 prism 时要跟着核对。
prism.LiquidGlassStyle _pillStyle(
  prism.ColorScheme scheme, {
  required bool standard,
}) {
  if (!standard || scheme.brightness == Brightness.dark) {
    return prism.LiquidGlassStyle.pill(scheme);
  }
  return const prism.LiquidGlassStyle(
    tint: Color(0x93F4F4F4),
    contrast: 0.4,
    blur: 0,
    haze: 0.72,
    hazeBlur: 15.6,
    saturation: 2.1,
    hairline: 0.35,
    rim: 0.42,
    rimWidth: 0.9,
  );
}

/// 同上，抬起的镜头：标准档把 rim 0.6→0.42，其余照抄 `LiquidGlassStyle.lens`。
prism.LiquidGlassStyle _lensStyle(
  prism.ColorScheme scheme, {
  required bool standard,
}) {
  if (!standard || scheme.brightness == Brightness.dark) {
    return prism.LiquidGlassStyle.lens(scheme);
  }
  return const prism.LiquidGlassStyle(
    tint: Color(0x00000000),
    blur: 0,
    refraction: -4.3,
    bevel: 5.5,
    saturation: 1,
    brightness: 1,
    rim: 0.42,
    rimWidth: 1.1,
    endShade: 0.045,
    dispersion: 6.5,
    rimBlur: 1.5,
    hairline: 0.42,
  );
}

class _FrostedSurface extends StatelessWidget {
  const _FrostedSurface({
    required this.radius,
    required this.blur,
    required this.tint,
    required this.rim,
    required this.shadows,
    required this.child,
  });

  final BorderRadius radius;
  final double blur;
  final Color tint;
  final double rim;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final shape = radius;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tint,
              borderRadius: shape,
              border: Border.all(
                color: scheme.onSurface.withValues(alpha: .08 * rim),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _DockBar extends StatefulWidget {
  const _DockBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_DockBar> createState() => _DockBarState();
}

class _DockBarState extends State<_DockBar> with TickerProviderStateMixin {
  late final _Spring _lens = _Spring(this, _index.toDouble());
  late final _Spring _lift = _Spring(this, 0);
  late final Listenable _motion = Listenable.merge([_lens, _lift]);
  List<double> _labelWidths = const [];
  String? _measuredLabels;
  String? _logged;

  /// 最近一次布局，拖拽时把手指的 x 换算成镜头位置。
  _DockLayout _layout = _DockLayout.even(0, 0, 0);

  int? _pointer;
  int? _pressedIndex;
  double _pressX = 0;
  bool _dragging = false;
  bool _dropping = false;
  VelocityTracker? _tracker;

  int get _lastIndex => math.max(0, widget.destinations.length - 1);

  int get _index => widget.selectedIndex.clamp(0, _lastIndex);

  @override
  void initState() {
    super.initState();
    _lens.addListener(_dropLift);
    _lift.addListener(_dropLift);
  }

  @override
  void didUpdateWidget(covariant _DockBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rest = _index.toDouble();
    if (_pressedIndex == null && _lens.target != rest) {
      _lens.springTo(rest, _travelSpring);
    }
  }

  @override
  void dispose() {
    _lens.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _measureLabels(TextStyle style) {
    _measuredLabels = widget.destinations.map((d) => d.label).join('\u0000');
    _labelWidths = [
      for (final destination in widget.destinations)
        _measure(context, destination.label, style),
    ];
  }

  /// 分辨率与档位只打一行，装机后用 logcat 就能确认走的是哪条玻璃路径。
  void _logOnce(BuildContext context) {
    final mode = GlassModeScope.modeOf(context);
    final quality = prism.LiquidGlassScope.qualityOf(context);
    final capability = GlassModeScope.maybeOf(context)?.capability.description;
    final line =
        '${mode.name}/${quality.name} '
        'enabled=${prism.LiquidGlassScope.of(context)} capability=$capability';
    if (line == _logged) return;
    _logged = line;
    debugPrint('[dock] glass $line');
  }

  /// 手指落点换算成镜头位置：先减掉栏内 padding，再按格中心插值，夹在首末格。
  /// 上游在这里留了 0.35 格橡皮筋，靠整条栏的拉伸兜住出界；我们不搬拉伸，
  /// 所以直接夹住，第一格继续左滑、最后一格继续右滑镜头都不动。
  double _positionAt(Offset localPosition) {
    final dx = localPosition.dx - _barPadding;
    return _layout.positionOf(dx).clamp(0.0, _lastIndex.toDouble());
  }

  int _indexAt(double position) =>
      _layout.indexAt(_layout.centerAt(position)).clamp(0, _lastIndex);

  void _handlePointerDown(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kPrimaryButton == 0) {
      return;
    }
    _pointer = event.pointer;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.localPosition);
    _press(event.localPosition);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _tracker?.addPosition(event.timeStamp, event.localPosition);
    _slide(event.localPosition);
  }

  void _handlePointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    final tracker = _tracker;
    _tracker = null;
    if (event is PointerUpEvent && tracker != null) {
      _fling(tracker.getVelocity().pixelsPerSecond.dx);
    }
    _release(commit: event is PointerUpEvent);
  }

  /// 按下：镜头先弹到手指下的格，指针整条栏抬升成玻璃镜头。
  void _press(Offset localPosition) {
    if (widget.destinations.isEmpty) {
      return;
    }
    final index = _indexAt(_positionAt(localPosition));
    _pressedIndex = index;
    _pressX = localPosition.dx;
    _dragging = false;
    _dropping = false;
    _lift.springTo(1, _liftSpring);
    _lens.springTo(index.toDouble(), _travelSpring);
  }

  /// 拖过 kTouchSlop 之后镜头实时跟手；跨格给一次 selectionClick。
  void _slide(Offset localPosition) {
    if (_pressedIndex == null) {
      return;
    }
    if (!_dragging) {
      if ((localPosition.dx - _pressX).abs() < kTouchSlop) {
        return;
      }
      _dragging = true;
    }
    final position = _positionAt(localPosition);
    _lens.springTo(position, _followSpring);
    final index = _indexAt(position);
    if (index != _pressedIndex) {
      HapticFeedback.selectionClick();
      _pressedIndex = index;
    }
  }

  /// 松手前按 100ms 的位移外推落点，最多越过手指下那一格一格。
  void _fling(double velocityX) {
    final pressed = _pressedIndex;
    if (!_dragging || pressed == null) {
      return;
    }
    final extent = _layout.pitchAt(_lens.target);
    final lead =
        velocityX /
        extent *
        _flingProjection.inMicroseconds /
        Duration.microsecondsPerSecond;
    final index = (_lens.target + lead)
        .round()
        .clamp(pressed - 1, pressed + 1)
        .clamp(0, _lastIndex);
    if (index != pressed) {
      HapticFeedback.selectionClick();
      _pressedIndex = index;
    }
  }

  void _release({required bool commit}) {
    final index = _pressedIndex;
    if (index == null) {
      return;
    }
    final dragged = _dragging;
    _pressedIndex = null;
    _dragging = false;
    _lens.springTo((commit ? index : _index).toDouble(), _travelSpring);
    // 拖拽松手后才等镜头归位再收玻璃；轻点不等（上游连轻点也让它升满再落，
    // 那样每次切页都会完整弹一次玻璃，比这一版原先的按下态重一档）。
    _dropping = dragged;
    if (dragged) {
      _dropLift();
    } else {
      _lift.springTo(0, _liftSpring);
    }
    // 轻点由各格的 GestureDetector 提交；只有拖拽在这里提交，免得选两次。
    if (commit && dragged && index != widget.selectedIndex) {
      widget.onSelected(index);
    }
  }

  /// 镜头到位之前不落镜头（上游 _dropLift）：跨格那一下先走完再收玻璃。
  void _dropLift() {
    if (!_dropping || _pointer != null || _lift.value < _liftSnap) {
      return;
    }
    if ((_lens.target - _lens.value).abs() > _liftRelease) {
      return;
    }
    _dropping = false;
    _lift.springTo(0, _liftSpring);
  }

  @override
  Widget build(BuildContext context) {
    _logOnce(context);
    final scheme = prism.Theme.of(context).colorScheme;
    final labelStyle = prism.AppTextStyle.caption2
        .of(context)
        .copyWith(fontSize: _labelSize, color: scheme.onSurfaceVariant);
    if (_measuredLabels !=
        widget.destinations.map((d) => d.label).join('\u0000')) {
      _measureLabels(labelStyle);
    }
    final glass = GlassModeScope.modeOf(context) == GlassMode.shader;
    final ultra =
        prism.LiquidGlassScope.qualityOf(context) ==
        prism.LiquidGlassQuality.ultra;
    return Listener(
      // 只收原始指针：拖拽没有手势竞争，点击照旧落到各格的 GestureDetector。
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerEnd,
      onPointerCancel: _handlePointerEnd,
      child: Padding(
        padding: const EdgeInsets.all(_barPadding),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _layout = _dockLayout(
              constraints.maxWidth,
              _labelWidths,
            );
            final height = constraints.maxHeight;
            Rect lensRect() => layout.lensRect(
              position: _lens.value,
              height: height,
              lift: _lift.value,
            );
            // 两层内容：镜头外的那层画次要色并挖掉镜头，镜头里的那层画主色并被
            // 镜头路径裁住。抬起来时后者多罩一层 lensContent，图标与文字就跟着
            // 玻璃的折射走；挖掉镜头外那层，是为了不在折射图下面留一份没放大的原图。
            // 两层都接点击（挖掉的那半归另一层），语义只留镜头外那层。
            final outside = _items(
              layout: layout,
              labelStyle: labelStyle.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              ),
              tint: scheme.onSurfaceVariant,
              magnify: false,
            );
            final inside = _items(
              layout: layout,
              labelStyle: labelStyle.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
              tint: scheme.primary,
              magnify: true,
            );
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (widget.destinations.isNotEmpty)
                  AnimatedBuilder(
                    animation: _motion,
                    builder: (context, _) =>
                        _Lens(rect: lensRect(), lift: _lift.value),
                  ),
                if (widget.destinations.isNotEmpty)
                  AnimatedBuilder(
                    animation: _motion,
                    builder: (context, _) =>
                        _GlassLens(rect: lensRect(), lift: _lift.value),
                  ),
                AnimatedBuilder(
                  animation: _motion,
                  builder: (context, child) => ClipPath(
                    clipper: _LensOutside(rect: lensRect()),
                    child: child,
                  ),
                  child: outside,
                ),
                AnimatedBuilder(
                  animation: _motion,
                  builder: (context, child) => _LensContent(
                    rect: lensRect(),
                    lift: _lift.value,
                    warp: glass && ultra,
                    child: child!,
                  ),
                  child: inside,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _items({
    required _DockLayout layout,
    required TextStyle labelStyle,
    required Color tint,
    required bool magnify,
  }) {
    Widget item(int index, AppDockDestination destination) => _DockItem(
      destination: destination,
      labelStyle: labelStyle,
      tint: tint,
      selected: index == widget.selectedIndex,
      onTap: () => widget.onSelected(index),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: layout.inset),
      child: Row(
        children: [
          for (final (index, destination) in widget.destinations.indexed)
            SizedBox(
              width: layout.cells[index],
              child: magnify
                  // 抬升时镜头里的图标与文字放大 [_lensMagnify]（上游 _LensTint）。
                  ? AnimatedBuilder(
                      animation: _lift,
                      builder: (context, child) => Transform.scale(
                        scale: 1 + _lensMagnify * _lift.value,
                        child: child,
                      ),
                      child: item(index, destination),
                    )
                  : item(index, destination),
            ),
        ],
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.labelStyle,
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final AppDockDestination destination;
  final TextStyle labelStyle;
  final Color tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final content = DefaultTextStyle.merge(
      style: labelStyle,
      child: Padding(
        padding: const EdgeInsets.only(bottom: _contentLift),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 40,
              height: _iconSize,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  IconTheme.merge(
                    data: IconThemeData(color: tint, size: _iconSize),
                    child: destination.icon,
                  ),
                  Positioned(
                    top: -4,
                    right: -2,
                    // 两层各画一遍、各被自己的裁切切掉一半，合起来才是整颗，
                    // 选中项那颗也跟着镜头一起放大。
                    child: destination.badge > 0
                        ? UnreadBadge(count: destination.badge)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: _labelGap),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// 镜头托盘：玻璃上是一块 secondary 色阶的托盘（浅色 90、深色 4，alpha .85），
/// 按下抬升时淡出，交给 [_GlassLens]；纯色档用 secondaryContainer。
class _Lens extends StatelessWidget {
  const _Lens({required this.rect, required this.lift});

  final Rect rect;
  final double lift;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = GlassModeScope.modeOf(context);
    final Color color;
    if (mode == GlassMode.off) {
      color = scheme.secondaryContainer;
    } else {
      final secondary = Hct.fromInt(scheme.secondary.toARGB32());
      final tone = scheme.brightness == Brightness.dark ? 4.0 : 90.0;
      color = Color(Hct.from(secondary.hue, secondary.chroma, tone).toInt())
          .withValues(alpha: 0.85);
    }
    final opacity = mode == GlassMode.off ? 1.0 : 1 - lift.clamp(0.0, 1.0);
    return Positioned.fromRect(
      rect: rect,
      child: Opacity(
        opacity: opacity,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: color, shape: prism.AppShape.full),
        ),
      ),
    );
  }
}

/// 抬起的镜头：一块会折射、带色散边缘的玻璃，照抄上游的 _GlassLens。
/// 它只弯栏本身，目的地画在它上面，所以这里不给 child。
class _GlassLens extends StatelessWidget {
  const _GlassLens({required this.rect, required this.lift});

  final Rect rect;
  final double lift;

  @override
  Widget build(BuildContext context) {
    if (lift <= 0) {
      return const SizedBox.shrink();
    }
    final scheme = prism.Theme.of(context).colorScheme;
    final standard =
        prism.LiquidGlassScope.qualityOf(context) ==
        prism.LiquidGlassQuality.standard;
    final strength = scheme.brightness == Brightness.dark ? 3.0 : 1.0;
    final clamped = lift.clamp(0.0, 1.0);
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: prism.LiquidGlass(
          style: _lensStyle(scheme, standard: standard).scale(clamped),
          shadows: [
            BoxShadow(
              color: scheme.shadow.withValues(
                alpha: 0.055 * strength * clamped,
              ),
              blurRadius: 5,
              offset: const Offset(0, 8),
            ),
          ],
        ),
      ),
    );
  }
}

/// 镜头里看到的那份目的地，压在玻璃镜头上：先按镜头路径裁住，极致档再罩一层
/// 同样被裁住的 lensContent，让图标与文字跟着玻璃一起弯（照抄上游 _LensContent）。
///
/// 与上游不同的一处：这里不 IgnorePointer。上游镜头外那层只裁绘制、不裁命中，
/// 所以镜头盖住的格照样能点；widget 版 ClipPath 连命中一起裁，只能让镜头里
/// 这层接手那半边的点击，两层加起来正好盖住整条栏。语义树只留镜头外那层
/// （ExcludeSemantics），免得每个目的地被读两遍。
class _LensContent extends StatelessWidget {
  const _LensContent({
    required this.rect,
    required this.lift,
    required this.warp,
    required this.child,
  });

  final Rect rect;
  final double lift;
  final bool warp;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clipper = _LensShape(rect);
    if (!warp) {
      return Positioned.fill(
        child: ExcludeSemantics(
          child: ClipPath(clipper: clipper, child: child),
        ),
      );
    }
    return Positioned.fill(
      child: ExcludeSemantics(
        child: ClipPath(
          clipper: clipper,
          clipBehavior: Clip.antiAliasWithSaveLayer,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: child),
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  child: prism.LiquidGlass(
                    style: prism.LiquidGlassStyle.lensContent(
                      prism.Theme.of(context).colorScheme,
                    ).scale(lift),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 栏减去镜头：镜头外的那层内容画在这里，镜头里的那份由 [_LensContent] 画。
class _LensOutside extends CustomClipper<Path> {
  const _LensOutside({required this.rect});

  final Rect rect;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addPath(prism.AppShape.full.getOuterPath(rect), Offset.zero);

  @override
  bool shouldReclip(_LensOutside oldClipper) => rect != oldClipper.rect;
}

class _LensShape extends CustomClipper<Path> {
  const _LensShape(this.rect);

  final Rect rect;

  @override
  Path getClip(Size size) => prism.AppShape.full.getOuterPath(rect);

  @override
  bool shouldReclip(_LensShape oldClipper) => rect != oldClipper.rect;
}

/// 一段会朝目标弹簧逼近的值；照抄 navigation_dock.dart 的 [_Spring]。
class _Spring extends ChangeNotifier implements ValueListenable<double> {
  _Spring(TickerProvider vsync, this._value) {
    _ticker = vsync.createTicker(_tick);
  }

  static const double _rest = 1e-3;

  late final Ticker _ticker;
  double _value;
  double _target = 0;
  SpringSimulation? _simulation;
  double _now = 0;
  double _start = 0;

  @override
  double get value => _value;

  /// 正在靠近的目标；停在原地时就是当前值。
  double get target => _simulation == null ? _value : _target;

  void springTo(double target, SpringDescription spring) {
    _simulation = SpringSimulation(
      spring,
      _value,
      target,
      _simulation?.dx(_now - _start) ?? 0,
      tolerance: Tolerance(
        distance: _rest,
        velocity: _rest * math.sqrt(spring.stiffness / spring.mass),
      ),
    );
    _target = target;
    if (_ticker.isActive) {
      _start = _now;
      return;
    }
    _now = _start = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final simulation = _simulation!;
    final time = _now - _start;
    if (simulation.isDone(time)) {
      _value = _target;
      _simulation = null;
      _ticker.stop();
    } else {
      _value = simulation.x(time);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

// ---- 布局：照抄 _dockLayout / _DockLayout -----------------------------------

class _DockLayout {
  _DockLayout({required this.inset, required this.cells, required this.lenses})
    : centers = _centersOf(inset, cells);

  factory _DockLayout.even(double span, int count, double lens) {
    if (count <= 1) {
      return _DockLayout(
        inset: _barPadding,
        cells: [if (count == 1) math.max(span - _barPadding * 2, 0)],
        lenses: [if (count == 1) span],
      );
    }
    final overlap = (lens * count - span) / (count - 1);
    return _DockLayout(
      inset: overlap / 2,
      cells: List.filled(count, math.max(lens - overlap, 0)),
      lenses: List.filled(count, lens),
    );
  }

  factory _DockLayout.titled(double span, List<double> rooms, double overlap) {
    final room = math.max(span - overlap, 0.0);
    final total = rooms.fold(0.0, (sum, room) => sum + room);
    final cells = total <= room
        ? [for (final want in rooms) want * room / total]
        : _squeeze(rooms, room);
    return _DockLayout(
      inset: overlap / 2,
      cells: cells,
      lenses: [for (final cell in cells) cell + overlap],
    );
  }

  final double inset;
  final List<double> cells;
  final List<double> lenses;
  final List<double> centers;

  static List<double> _squeeze(List<double> rooms, double room) {
    final floor = math.min(room / rooms.length, _iconSize + _labelInset * 2);
    final wide = rooms.toList()..sort((a, b) => b.compareTo(a));
    var cut = 0.0;
    var taken = 0.0;
    for (var count = 1; count <= wide.length; count++) {
      taken += wide[count - 1];
      cut = (taken - (room - (wide.length - count) * floor)) / count;
      if (count == wide.length || wide[count] - cut <= floor) {
        break;
      }
    }
    return [for (final want in rooms) math.max(want - cut, floor)];
  }

  static List<double> _centersOf(double inset, List<double> cells) {
    final centers = <double>[];
    var start = inset;
    for (final cell in cells) {
      centers.add(start + cell / 2);
      start += cell;
    }
    return centers;
  }

  int get _last => cells.length - 1;

  double pitchAt(double position) {
    if (_last < 1) {
      return cells.isEmpty ? 1 : cells.first;
    }
    final index = position.floor().clamp(0, _last - 1);
    return centers[index + 1] - centers[index];
  }

  double centerAt(double position) {
    if (cells.isEmpty) {
      return 0;
    }
    if (_last < 1) {
      return centers.first + position * pitchAt(0);
    }
    final index = position.floor().clamp(0, _last - 1);
    return centers[index] + (position - index) * pitchAt(position);
  }

  double lensAt(double position) {
    if (cells.isEmpty) {
      return 0;
    }
    final clamped = position.clamp(0.0, _last.toDouble());
    final index = clamped.floor();
    if (index >= _last) {
      return lenses[_last];
    }
    return lenses[index] +
        (lenses[index + 1] - lenses[index]) * (clamped - index);
  }

  /// 手指落在哪一格：格右缘之前算这一格，越过末格算末格。
  int indexAt(double dx) {
    if (cells.isEmpty) {
      return 0;
    }
    var end = inset;
    for (var index = 0; index < _last; index++) {
      end += cells[index];
      if (dx < end) {
        return index;
      }
    }
    return _last;
  }

  /// 手指的 x 在目的地坐标里的位置：格中心是整数，格间线性插值。
  double positionOf(double dx) {
    if (cells.isEmpty) {
      return 0;
    }
    var index = 0;
    while (index < _last - 1 && dx > centers[index + 1]) {
      index++;
    }
    return index + (dx - centers[index]) / pitchAt(index.toDouble());
  }

  /// 镜头在 [position] 处的框；抬起来时整体放大 [_lensGrowth] × 2 × lift，
  /// 上下溢出底栏（栏顶留了 _shadowRoom 给它）。
  Rect lensRect({
    required double position,
    required double height,
    required double lift,
  }) {
    final growth = _lensGrowth * 2 * lift;
    final width = lensAt(position) + growth;
    final lensHeight = height + growth;
    return Rect.fromLTWH(
      centerAt(position) - width / 2,
      (height - lensHeight) / 2,
      width,
      lensHeight,
    );
  }
}

_DockLayout _dockLayout(double span, List<double> titles) {
  final count = titles.length;
  if (count <= 3) {
    return _DockLayout.even(
      span,
      count,
      (span + _barPadding * 2 * (count - 1)) / math.max(count, 1),
    );
  }
  final widest = titles.reduce(math.max);
  final rooms = [
    for (final title in titles) math.max(_minCell, title + _titleRoom),
  ];
  final shortTitles = widest + _titleRoom <= _minCell;
  final spread = _fourSpread;
  final wanted = rooms.reduce((sum, room) => sum + room);
  if (span < wanted + spread.slack) {
    return _DockLayout.titled(span, rooms, _crowdedOverlap);
  }
  final lens = math.max(
    (span + spread.rest * (count - 1)) / count,
    widest + spread.reach,
  );
  if ((lens * count - span) / (count - 1) > spread.most) {
    return _DockLayout.titled(span, rooms, spread.loose);
  }
  return _DockLayout.even(
    span,
    count,
    count == 4 && shortTitles ? math.max(lens, _minFourLens) : lens,
  );
}

double _measure(BuildContext context, String label, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

List<BoxShadow> _dockShadows(prism.ColorScheme colorScheme) {
  final strength = colorScheme.brightness == Brightness.dark ? 3.0 : 1.0;
  return [
    BoxShadow(
      color: colorScheme.shadow.withValues(alpha: 0.08 * strength),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
    BoxShadow(
      color: colorScheme.shadow.withValues(alpha: 0.04 * strength),
      blurRadius: 3,
      offset: const Offset(0, 1),
    ),
  ];
}
