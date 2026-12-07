// 源自 FlClash (GPL-3.0) 的底栏实现：plugins/prism_ui/lib/navigation_dock.dart
// （我们锁定的 prism_ui ace24ee 与 FlClash 0.9.5 的 cae9a43 共用一个实现，
// `git diff` 在该文件上为空）。几何、弹簧、玻璃调用都照抄，只把目的地从
// prism 的 Glyph 换成项目自己的图标 widget，并保留未读角标。
//
// 与上游的差异只有三处，都写在注释里：图标 widget、未读角标、
// 以及 shader 不可用时给三档做的静态降级分级。
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/hct/hct.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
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

/// FlClash 的镜头旅行弹簧：400ms、bounce 0.15。
final SpringDescription _travelSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 400),
  bounce: 0.15,
);

/// 按下抬升成玻璃镜头：上游 _liftSpring，250ms、bounce 0。
final SpringDescription _liftSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 250),
);

const double _iconSize = 24;

/// 实物里底栏标签的字高约 10.7dp，prism 用 10。
const double _labelSize = 10.5;

const ({double rest, double reach, double most, double loose, double slack})
_fourSpread = (rest: 40 / 3, reach: 40, most: 22, loose: 28, slack: 82);

/// 悬浮底栏：62dp 胶囊、左右 21dp、镜头跨格滑动（400ms / bounce 0.15）。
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

  /// 列表滚到底要留的空白：整条底栏 + 一点呼吸。
  static double insetOf(BuildContext context) =>
      heightOf(context) + _bottomMarginOf(context) + AppSpacing.md;

  @override
  Widget build(BuildContext context) {
    final height = heightOf(context);
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(
        _edgeMargin,
        _shadowRoom,
        _edgeMargin,
        _bottomMarginOf(context),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: destinations.length >= _fullWidthCount
                ? _widestPhone - _edgeMargin * 2
                : destinations.length * _maxItemExtent + _barPadding * 4,
          ),
          child: SizedBox(
            height: height,
            child: _DockSurface(
              child: _DockBar(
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
      height: _shadowRoom + height + _bottomMarginOf(context),
      child: RepaintBoundary(child: LayoutBuilder(builder: (_, _) => bar)),
    );
  }
}

/// 玻璃三档：无=纯色、标准=轻模糊、极致=强模糊 + 折射。
///
/// shader 可用时交给 prism 的 LiquidGlass（它按 quality 把 haze/折射降级）；
/// shader 不可用时用 BackdropFilter 自己做两级模糊，保证三档仍然肉眼可分。
class _DockSurface extends StatelessWidget {
  const _DockSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = GlassModeScope.modeOf(context);
    final quality = prism.LiquidGlassScope.qualityOf(context);
    final ultra = quality == prism.LiquidGlassQuality.ultra;
    switch (mode) {
      case GlassMode.shader:
        return prism.LiquidGlass(
          style: prism.LiquidGlassStyle.pill(scheme),
          shadows: _dockShadows(scheme),
          child: child,
        );
      case GlassMode.fallback:
        return _FrostedSurface(
          blur: ultra ? 18 : 8,
          tint: prism.SurfaceLevel.card
              .colorOf(scheme)
              .withValues(alpha: ultra ? .72 : .88),
          rim: ultra ? .9 : .5,
          shadows: _dockShadows(scheme),
          child: child,
        );
      case GlassMode.off:
        return DecoratedBox(
          decoration: ShapeDecoration(
            color: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
            shape: prism.AppShape.full,
            shadows: _dockShadows(scheme),
          ),
          child: child,
        );
    }
  }
}

class _FrostedSurface extends StatelessWidget {
  const _FrostedSurface({
    required this.blur,
    required this.tint,
    required this.rim,
    required this.shadows,
    required this.child,
  });

  final double blur;
  final Color tint;
  final double rim;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(AppRadii.pill);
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
  List<double> _labelWidths = const [];
  String? _measuredLabels;
  String? _logged;

  int get _index => widget.selectedIndex.clamp(
    0,
    math.max(0, widget.destinations.length - 1),
  );

  @override
  void didUpdateWidget(covariant _DockBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _lens.springTo(_index.toDouble(), _travelSpring);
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

  @override
  Widget build(BuildContext context) {
    _logOnce(context);
    final labelStyle = prism.AppTextStyle.caption2
        .of(context)
        .copyWith(
          fontSize: _labelSize,
          color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
        );
    if (_measuredLabels !=
        widget.destinations.map((d) => d.label).join('\u0000')) {
      _measureLabels(labelStyle);
    }
    return Listener(
      // 只用来推 lift，不参与手势竞争：点击照旧落到各格的 PressSurface。
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _lift.springTo(1, _liftSpring),
      onPointerUp: (_) => _lift.springTo(0, _liftSpring),
      onPointerCancel: (_) => _lift.springTo(0, _liftSpring),
      child: Padding(
        padding: const EdgeInsets.all(_barPadding),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _dockLayout(constraints.maxWidth, _labelWidths);
            final height = constraints.maxHeight;
            Rect lensRect(double lift) {
              final position = _lens.value;
              final width = layout.lensAt(position);
              final left = layout.centerAt(position) - width / 2;
              return Rect.fromLTWH(left, 0, width, height);
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (widget.destinations.isNotEmpty)
                  AnimatedBuilder(
                    animation: Listenable.merge([_lens, _lift]),
                    builder: (context, _) {
                      final rect = lensRect(_lift.value);
                      return Positioned.fromRect(
                        rect: rect,
                        child: _Lens(lift: _lift.value),
                      );
                    },
                  ),
                if (widget.destinations.isNotEmpty)
                  AnimatedBuilder(
                    animation: Listenable.merge([_lens, _lift]),
                    builder: (context, _) {
                      if (_lift.value <= 0) return const SizedBox.shrink();
                      final rect = lensRect(_lift.value);
                      return Positioned.fromRect(
                        rect: rect,
                        child: IgnorePointer(
                          child: _GlassLens(lift: _lift.value),
                        ),
                      );
                    },
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: layout.inset),
                  child: Row(
                    children: [
                      for (final (index, destination)
                          in widget.destinations.indexed)
                        SizedBox(
                          width: layout.cells[index],
                          child: _DockItem(
                            destination: destination,
                            labelStyle: labelStyle,
                            lens: _lens,
                            layout: layout,
                            index: index,
                            selected: index == widget.selectedIndex,
                            onTap: () => widget.onSelected(index),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.labelStyle,
    required this.lens,
    required this.layout,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final AppDockDestination destination;
  final TextStyle labelStyle;
  final _Spring lens;
  final _DockLayout layout;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: prism.AppShape.full,
        onPressed: onTap,
        child: AnimatedBuilder(
          animation: lens,
          builder: (context, child) {
            // 镜头盖到哪，图标与文字就染到哪：和上游的 _LensTint 同一个意思，
            // 只是这里按格中心算覆盖度，不复制它那套离屏渐变。
            final center = layout.centerAt(index.toDouble());
            final reach = (layout.lensAt(lens.value) + layout.cells[index]) / 2;
            final distance = (layout.centerAt(lens.value) - center).abs();
            final coverage = (1 - distance / reach).clamp(0.0, 1.0);
            final color = Color.lerp(
              scheme.onSurfaceVariant,
              scheme.primary,
              coverage,
            )!;
            return DefaultTextStyle.merge(
              style: labelStyle.copyWith(
                color: color,
                fontWeight: coverage > .5 ? FontWeight.w600 : FontWeight.w400,
              ),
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
                            data: IconThemeData(color: color, size: _iconSize),
                            child: child!,
                          ),
                          Positioned(
                            top: -4,
                            right: -2,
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
          },
          child: destination.icon,
        ),
      ),
    );
  }
}

/// 镜头托盘：玻璃上是一块 secondary 色阶的托盘（浅色 90、深色 4，alpha .85），
/// 按下抬升时淡出，交给 [_GlassLens]；纯色档用 secondaryContainer。
class _Lens extends StatelessWidget {
  const _Lens({required this.lift});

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
    return Opacity(
      opacity: opacity,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: prism.AppShape.full),
      ),
    );
  }
}

/// 抬起的镜头：一块会折射、带色散边缘的玻璃，照抄上游的 _GlassLens。
class _GlassLens extends StatelessWidget {
  const _GlassLens({required this.lift});

  final double lift;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final strength = scheme.brightness == Brightness.dark ? 3.0 : 1.0;
    final clamped = lift.clamp(0.0, 1.0);
    return prism.LiquidGlass(
      style: prism.LiquidGlassStyle.lens(scheme).scale(clamped),
      shadows: [
        BoxShadow(
          color: scheme.shadow.withValues(alpha: 0.055 * strength * clamped),
          blurRadius: 5,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }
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
