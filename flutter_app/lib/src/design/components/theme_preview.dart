import 'dart:math' as math;

import 'package:flutter/widgets.dart' as fw;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/theme_state.dart';
import '../../theme/tokens.dart';

/// 外观页顶部的整块预览：一台迷你手机，里面是同款界面的缩样。
///
/// 形状和比例按 FlClash 实物截图换算（卡 322×364dp、机 168×312dp），
/// 这里只画形状不排真实内容，避免预览里的假文案跟着业务漂移。
class ThemeMockup extends fw.StatelessWidget {
  const ThemeMockup({super.key, this.glass = GlassMode.off});

  /// 外观页当前的三档玻璃：预览里的迷你底栏要跟着变，才好对照。
  final GlassMode glass;

  @override
  fw.Widget build(fw.BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final dark = scheme.brightness == fw.Brightness.dark;
    final card = prism.SurfaceLevel.card.colorOf(scheme);
    final phone = prism.SurfaceLevel.block.colorOf(scheme);
    final ink = scheme.onSurface;
    final faint = scheme.onSurfaceVariant;
    final pale = dark
        ? scheme.surfaceContainerHighest
        : scheme.surfaceContainerHigh;
    return fw.Container(
      height: 364,
      decoration: fw.BoxDecoration(
        color: card,
        borderRadius: fw.BorderRadius.circular(AppRadii.xl),
      ),
      child: fw.Center(
        child: fw.Container(
          width: 168,
          height: 312,
          padding: const fw.EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: fw.BoxDecoration(
            color: phone,
            borderRadius: fw.BorderRadius.circular(24),
          ),
          child: fw.Column(
            crossAxisAlignment: fw.CrossAxisAlignment.stretch,
            children: [
              fw.Row(
                children: [
                  _Bar(width: 58, height: 10, radius: 5, color: ink, alpha: .6),
                  const fw.Spacer(),
                  fw.Container(
                    width: 22,
                    height: 22,
                    decoration: fw.BoxDecoration(
                      color: prism.SurfaceLevel.card.colorOf(scheme),
                      shape: fw.BoxShape.circle,
                    ),
                  ),
                ],
              ),
              const fw.SizedBox(height: 8),
              _Tile(
                height: 52,
                child: fw.Stack(
                  children: [
                    fw.Positioned(
                      right: -18,
                      top: -14,
                      child: fw.Container(
                        width: 78,
                        height: 78,
                        decoration: fw.BoxDecoration(
                          color: scheme.primaryContainer.withValues(
                            alpha: dark ? .35 : .5,
                          ),
                          shape: fw.BoxShape.circle,
                        ),
                        alignment: fw.Alignment.center,
                        child: fw.Container(
                          width: 26,
                          height: 26,
                          decoration: fw.BoxDecoration(
                            color: scheme.primary,
                            shape: fw.BoxShape.circle,
                          ),
                          child: fw.Center(
                            child: fw.Row(
                              mainAxisAlignment: fw.MainAxisAlignment.center,
                              children: [
                                _Bar(
                                  width: 3,
                                  height: 9,
                                  radius: 1.5,
                                  color: scheme.onPrimary,
                                ),
                                const fw.SizedBox(width: 3),
                                _Bar(
                                  width: 3,
                                  height: 9,
                                  radius: 1.5,
                                  color: scheme.onPrimary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    fw.Padding(
                      padding: const fw.EdgeInsets.fromLTRB(8, 8, 8, 6),
                      child: fw.Column(
                        crossAxisAlignment: fw.CrossAxisAlignment.start,
                        children: [
                          _Bar(width: 30, height: 5, color: faint, alpha: .5),
                          const fw.SizedBox(height: 7),
                          fw.Row(
                            children: [
                              fw.Container(
                                width: 14,
                                height: 14,
                                decoration: fw.BoxDecoration(
                                  color: pale,
                                  shape: fw.BoxShape.circle,
                                ),
                              ),
                              const fw.SizedBox(width: 6),
                              fw.Column(
                                crossAxisAlignment: fw.CrossAxisAlignment.start,
                                children: [
                                  _Bar(
                                    width: 40,
                                    height: 7,
                                    radius: 3.5,
                                    color: ink,
                                    alpha: .7,
                                  ),
                                  const fw.SizedBox(height: 3),
                                  _Bar(
                                    width: 24,
                                    height: 4,
                                    radius: 2,
                                    color: faint,
                                    alpha: .4,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const fw.SizedBox(height: 6),
                          fw.Row(
                            children: [
                              _Bar(
                                width: 22,
                                height: 5,
                                color: faint,
                                alpha: .45,
                              ),
                              const fw.SizedBox(width: 6),
                              _Bar(
                                width: 20,
                                height: 5,
                                color: faint,
                                alpha: .45,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const fw.SizedBox(height: 8),
              _Tile(
                height: 44,
                child: fw.Padding(
                  padding: const fw.EdgeInsets.fromLTRB(8, 6, 8, 7),
                  child: fw.Column(
                    crossAxisAlignment: fw.CrossAxisAlignment.start,
                    children: [
                      _Bar(width: 34, height: 5, color: faint, alpha: .5),
                      const fw.SizedBox(height: 6),
                      fw.Expanded(
                        child: fw.Row(
                          children: [
                            fw.Expanded(child: _WaveTile(scheme: scheme)),
                            const fw.SizedBox(width: 6),
                            fw.Expanded(child: _WaveTile(scheme: scheme)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const fw.SizedBox(height: 8),
              _Tile(
                height: 38,
                child: fw.Padding(
                  padding: const fw.EdgeInsets.fromLTRB(8, 6, 8, 7),
                  child: fw.Column(
                    crossAxisAlignment: fw.CrossAxisAlignment.start,
                    children: [
                      _Bar(width: 28, height: 5, color: faint, alpha: .5),
                      const fw.SizedBox(height: 6),
                      fw.Row(
                        children: [
                          _Segment(
                            fill: scheme.primary,
                            dot: scheme.onPrimary,
                            first: true,
                          ),
                          const fw.SizedBox(width: 6),
                          _Segment(fill: pale, dot: faint, first: false),
                          const fw.SizedBox(width: 6),
                          _Segment(fill: pale, dot: faint, first: false),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const fw.SizedBox(height: 8),
              _Tile(
                height: 30,
                child: fw.Padding(
                  padding: const fw.EdgeInsets.symmetric(horizontal: 8),
                  child: fw.Row(
                    children: [
                      _Dot(size: 12, color: scheme.primary),
                      const fw.SizedBox(width: 6),
                      _Bar(width: 22, height: 5, color: faint, alpha: .5),
                      const fw.Spacer(),
                      _Switch(scheme: scheme),
                    ],
                  ),
                ),
              ),
              const fw.SizedBox(height: 6),
              _Tile(
                height: 24,
                child: fw.Padding(
                  padding: const fw.EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: fw.Align(
                    alignment: fw.Alignment.topLeft,
                    child: _Bar(width: 26, height: 5, color: faint, alpha: .5),
                  ),
                ),
              ),
              const fw.SizedBox(height: 8),
              _MiniDock(scheme: scheme, glass: glass),
              const fw.SizedBox(height: 6),
              fw.Center(
                child: _Bar(width: 26, height: 4, color: faint, alpha: .4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主题缩略图：44×30dp 的迷你界面，画的是**那一档自己的色板**，不是当前页面的。
///
/// [scheme] 是这张缩略图要画的色板（深色行就传深色色板），[split] 画「自动」：
/// 左半用 [scheme]、右半用 [darkScheme]。[glassDock] 画一条半透明底栏，
/// [floating] 底栏悬浮（留出边距）还是贴底。
class ThemeThumbnail extends fw.StatelessWidget {
  const ThemeThumbnail({
    super.key,
    this.scheme,
    this.darkScheme,
    this.glassDock = false,
    this.floating = true,
    this.wide = false,
    this.split = false,
  });

  final prism.ColorScheme? scheme;
  final prism.ColorScheme? darkScheme;
  final bool glassDock;
  final bool floating;

  /// 宽版给「底栏固定」用：底栏贴满整宽。
  final bool wide;

  /// 「自动」用：左半浅色、右半深色。
  final bool split;

  @override
  fw.Widget build(fw.BuildContext context) {
    final base = scheme ?? prism.Theme.of(context).colorScheme;
    fw.Widget bodyOf(prism.ColorScheme scheme) => _ThumbBody(
      scheme: scheme,
      glassDock: glassDock,
      floating: floating,
      wide: wide,
    );
    final body = split
        // 「自动」：左浅右深，像实物那样对半劈开。
        ? fw.Stack(
            fit: fw.StackFit.expand,
            children: [
              bodyOf(base),
              fw.Align(
                alignment: fw.Alignment.centerRight,
                child: fw.FractionallySizedBox(
                  widthFactor: 0.5,
                  heightFactor: 1,
                  child: fw.ClipRect(child: bodyOf(darkScheme ?? base)),
                ),
              ),
            ],
          )
        : bodyOf(base);
    return fw.ClipRRect(
      borderRadius: fw.BorderRadius.circular(8),
      child: fw.SizedBox(width: 44, height: 30, child: body),
    );
  }
}

class _ThumbBody extends fw.StatelessWidget {
  const _ThumbBody({
    required this.scheme,
    required this.glassDock,
    required this.floating,
    required this.wide,
  });

  final prism.ColorScheme scheme;
  final bool glassDock;
  final bool floating;
  final bool wide;

  @override
  fw.Widget build(fw.BuildContext context) {
    // 底色用页面级、内容块用卡片级：和真机上「页面底 / 白卡」同一个关系，
    // 深色与纯黑缩略图因此真的变暗（以前两种都画成浅色）。
    final bright = prism.SurfaceLevel.page.colorOf(scheme);
    final tile = prism.SurfaceLevel.card.colorOf(scheme);
    final ink = scheme.onSurfaceVariant;
    return fw.Container(
      color: bright,
      padding: const fw.EdgeInsets.fromLTRB(3, 3, 3, 3),
      child: fw.Column(
        crossAxisAlignment: fw.CrossAxisAlignment.stretch,
        children: [
          fw.Row(
            children: [
              fw.Expanded(
                child: _ThumbTile(tile: tile, scheme: scheme, ink: ink),
              ),
              const fw.SizedBox(width: 2),
              fw.Expanded(
                child: _ThumbTile(tile: tile, scheme: scheme, ink: ink),
              ),
            ],
          ),
          const fw.Spacer(),
          fw.Row(
            children: [
              fw.Expanded(
                flex: 3,
                child: _ThumbSegment(fill: scheme.primary, height: 3.5),
              ),
              const fw.SizedBox(width: 1.5),
              fw.Expanded(
                flex: 4,
                child: _ThumbSegment(fill: tile, height: 3.5),
              ),
              const fw.SizedBox(width: 1.5),
              fw.Expanded(
                flex: 4,
                child: _ThumbSegment(fill: tile, height: 3.5),
              ),
            ],
          ),
          const fw.Spacer(),
          if (floating)
            fw.Padding(
              padding: const fw.EdgeInsets.symmetric(horizontal: 2),
              child: _ThumbDock(scheme: scheme, glass: glassDock),
            )
          else
            _ThumbDock(scheme: scheme, glass: glassDock, wide: wide),
        ],
      ),
    );
  }
}

/// 「选项卡动画」两行的缩略图：滑动画两屏左右错开，淡入画一屏半透明。
class TabAnimationThumbnail extends fw.StatelessWidget {
  const TabAnimationThumbnail(
    this.animation, {
    super.key,
    this.scheme,
    this.floating = true,
    this.glassDock = false,
  });

  final TabAnimation animation;
  final prism.ColorScheme? scheme;
  final bool floating;
  final bool glassDock;

  @override
  fw.Widget build(fw.BuildContext context) {
    final scheme = this.scheme ?? prism.Theme.of(context).colorScheme;
    final body = _ThumbBody(
      scheme: scheme,
      glassDock: glassDock,
      floating: floating,
      wide: false,
    );
    return fw.ClipRRect(
      borderRadius: fw.BorderRadius.circular(8),
      child: fw.SizedBox(
        width: 44,
        height: 30,
        child: switch (animation) {
          // 两个半屏：左边是上一页的右半、右边是下一页的左半。
          TabAnimation.slide => fw.Stack(
            fit: fw.StackFit.expand,
            children: [
              fw.Positioned(left: -18, width: 44, height: 30, child: body),
              fw.Positioned(left: 18, width: 44, height: 30, child: body),
            ],
          ),
          // 交叉淡入到一半：整屏都还是半透明的。
          TabAnimation.fade => fw.Opacity(opacity: 0.55, child: body),
        },
      ),
    );
  }
}


class _ThumbDock extends fw.StatelessWidget {
  const _ThumbDock({
    required this.scheme,
    required this.glass,
    this.wide = false,
  });

  final prism.ColorScheme scheme;
  final bool glass;
  final bool wide;

  @override
  fw.Widget build(fw.BuildContext context) {
    final tint = prism.SurfaceLevel.card.colorOf(scheme);
    return fw.Container(
      height: 7,
      decoration: fw.BoxDecoration(
        color: glass ? tint.withValues(alpha: .55) : tint,
        borderRadius: fw.BorderRadius.circular(wide ? 0 : 3.5),
      ),
      padding: const fw.EdgeInsets.symmetric(horizontal: 0.5),
      child: fw.Row(
        children: [
          for (var i = 0; i < 4; i++)
            fw.Expanded(
              child: fw.Center(
                child: fw.Container(
                  width: 2.2,
                  height: 2.2,
                  decoration: fw.BoxDecoration(
                    color: i == 0 ? scheme.primary : scheme.onSurfaceVariant,
                    shape: fw.BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 缩略图里的小波形卡：一块浅底 + 一条主色正弦，和实物缩略图同一套元素。
class _ThumbTile extends fw.StatelessWidget {
  const _ThumbTile({
    required this.tile,
    required this.scheme,
    required this.ink,
  });

  final fw.Color tile;
  final prism.ColorScheme scheme;
  final fw.Color ink;

  @override
  fw.Widget build(fw.BuildContext context) {
    return fw.ClipRRect(
      borderRadius: fw.BorderRadius.circular(2),
      child: fw.SizedBox(
        height: 9,
        child: fw.Stack(
          fit: fw.StackFit.expand,
          children: [
            fw.ColoredBox(color: tile),
            fw.Positioned(
              left: 2,
              top: 2,
              child: _Bar(
                width: 5,
                height: 1.5,
                radius: 0.75,
                color: ink,
                alpha: .45,
              ),
            ),
            fw.CustomPaint(painter: _WavePainter(color: scheme.primary)),
          ],
        ),
      ),
    );
  }
}

class _ThumbSegment extends fw.StatelessWidget {
  const _ThumbSegment({required this.fill, required this.height});

  final fw.Color fill;
  final double height;

  @override
  fw.Widget build(fw.BuildContext context) => fw.Container(
    height: height,
    decoration: fw.BoxDecoration(
      color: fill,
      borderRadius: fw.BorderRadius.circular(height / 2),
    ),
  );
}

/// 白色内容卡：迷你界面里所有块共用同一种底与圆角。
class _Tile extends fw.StatelessWidget {
  const _Tile({required this.height, required this.child});

  final double height;
  final fw.Widget child;

  @override
  fw.Widget build(fw.BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return fw.Container(
      height: height,
      decoration: fw.BoxDecoration(
        color: prism.SurfaceLevel.card.colorOf(scheme),
        borderRadius: fw.BorderRadius.circular(10),
      ),
      clipBehavior: fw.Clip.antiAlias,
      child: child,
    );
  }
}

class _WaveTile extends fw.StatelessWidget {
  const _WaveTile({required this.scheme});

  final prism.ColorScheme scheme;

  @override
  fw.Widget build(fw.BuildContext context) {
    return fw.ClipRRect(
      borderRadius: fw.BorderRadius.circular(5),
      child: fw.Stack(
        fit: fw.StackFit.expand,
        children: [
          fw.ColoredBox(color: scheme.primaryContainer.withValues(alpha: .35)),
          fw.Padding(
            padding: const fw.EdgeInsets.only(left: 4, top: 4),
            child: fw.Align(
              alignment: fw.Alignment.topLeft,
              child: _Bar(
                width: 16,
                height: 4,
                radius: 2,
                color: scheme.onSurfaceVariant,
                alpha: .35,
              ),
            ),
          ),
          fw.Positioned.fill(
            child: fw.CustomPaint(painter: _WavePainter(color: scheme.primary)),
          ),
        ],
      ),
    );
  }
}

class _WavePainter extends fw.CustomPainter {
  const _WavePainter({required this.color});

  final fw.Color color;

  @override
  void paint(fw.Canvas canvas, fw.Size size) {
    final paint = fw.Paint()
      ..color = color
      ..style = fw.PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = fw.StrokeCap.round;
    final midline = size.height * .62;
    final amplitude = size.height * .18;
    final path = fw.Path()..moveTo(0, midline);
    for (var x = 0.0; x <= size.width; x += 1) {
      path.lineTo(
        x,
        midline - amplitude * math.sin(x / size.width * math.pi * 2.2),
      );
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _Bar extends fw.StatelessWidget {
  const _Bar({
    required this.width,
    required this.height,
    this.radius,
    required this.color,
    this.alpha = 1,
  });

  final double width;
  final double height;
  final double? radius;
  final fw.Color color;
  final double alpha;

  @override
  fw.Widget build(fw.BuildContext context) => fw.Container(
    width: width,
    height: height,
    decoration: fw.BoxDecoration(
      color: color.withValues(alpha: alpha),
      borderRadius: fw.BorderRadius.circular(radius ?? height / 2),
    ),
  );
}

class _Dot extends fw.StatelessWidget {
  const _Dot({required this.size, required this.color});

  final double size;
  final fw.Color color;

  @override
  fw.Widget build(fw.BuildContext context) => fw.Container(
    width: size,
    height: size,
    decoration: fw.BoxDecoration(color: color, shape: fw.BoxShape.circle),
  );
}

class _Segment extends fw.StatelessWidget {
  const _Segment({required this.fill, required this.dot, required this.first});

  final fw.Color fill;
  final fw.Color dot;
  final bool first;

  @override
  fw.Widget build(fw.BuildContext context) {
    final bar = fw.Container(
      height: 12,
      decoration: fw.BoxDecoration(
        color: fill,
        borderRadius: fw.BorderRadius.circular(6),
      ),
      alignment: fw.Alignment.center,
      child: _Dot(size: 4, color: dot),
    );
    return first
        ? fw.Expanded(flex: 3, child: bar)
        : fw.Expanded(flex: 4, child: bar);
  }
}

class _Switch extends fw.StatelessWidget {
  const _Switch({required this.scheme});

  final prism.ColorScheme scheme;

  @override
  fw.Widget build(fw.BuildContext context) => fw.Container(
    width: 24,
    height: 13,
    padding: const fw.EdgeInsets.only(right: 1.5),
    decoration: fw.BoxDecoration(
      color: scheme.primary,
      borderRadius: fw.BorderRadius.circular(6.5),
    ),
    child: fw.Align(
      alignment: fw.Alignment.centerRight,
      child: fw.Container(
        width: 10,
        height: 10,
        decoration: fw.BoxDecoration(
          color: scheme.onPrimary,
          shape: fw.BoxShape.circle,
        ),
      ),
    ),
  );
}

class _MiniDock extends fw.StatelessWidget {
  const _MiniDock({required this.scheme, required this.glass});

  final prism.ColorScheme scheme;
  final GlassMode glass;

  @override
  fw.Widget build(fw.BuildContext context) {
    final base = prism.SurfaceLevel.card.colorOf(scheme);
    final ultra = glass == GlassMode.shader || glass == GlassMode.fallback;
    final bar = glass == GlassMode.off
        ? base
        : base.withValues(alpha: ultra ? .62 : .78);
    return fw.Container(
      height: 24,
      decoration: fw.BoxDecoration(
        color: bar,
        borderRadius: fw.BorderRadius.circular(12),
        border: glass == GlassMode.off
            ? null
            : fw.Border.all(
                color: scheme.onSurface.withValues(alpha: ultra ? .14 : .08),
              ),
      ),
      padding: const fw.EdgeInsets.symmetric(horizontal: 3),
      child: fw.Row(
        children: [
          for (var i = 0; i < 4; i++)
            fw.Expanded(
              child: fw.Container(
                margin: const fw.EdgeInsets.symmetric(
                  vertical: 3,
                  horizontal: 1,
                ),
                decoration: i == 0
                    ? fw.BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: .55),
                        borderRadius: fw.BorderRadius.circular(9),
                      )
                    : null,
                child: fw.Column(
                  mainAxisAlignment: fw.MainAxisAlignment.center,
                  children: [
                    _Dot(
                      size: 5,
                      color: i == 0 ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    const fw.SizedBox(height: 2),
                    _Bar(
                      width: 8,
                      height: 2.5,
                      radius: 1.2,
                      color: i == 0 ? scheme.primary : scheme.onSurfaceVariant,
                      alpha: .45,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
