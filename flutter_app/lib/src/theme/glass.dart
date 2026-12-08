import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'tokens.dart';

/// 玻璃的三种可读状态：关、静态降级、真实 shader。
enum GlassMode { off, fallback, shader }

/// 确定性降级：能力不足、强制降级或 shader 没加载成功时只走 fallback，
/// 不抛异常、不重试。
GlassMode resolveGlassMode({
  required bool enabled,
  required bool forceFallback,
  required bool shaderSupported,
  required bool shaderLoaded,
}) {
  if (!enabled) return GlassMode.off;
  if (forceFallback || !shaderSupported || !shaderLoaded) {
    return GlassMode.fallback;
  }
  return GlassMode.shader;
}

@immutable
class GlassCapability {
  const GlassCapability({
    required this.shaderSupported,
    required this.shaderLoaded,
    required this.reason,
  });

  final bool shaderSupported;
  final bool shaderLoaded;
  final String reason;

  String get description {
    if (!shaderSupported) return '渲染器不支持 ShaderFilter：$reason';
    if (!shaderLoaded) return 'shader 未加载：$reason';
    return 'shader 可用';
  }
}

/// 启动时探测一次，结果由调用方持有；不会在 UI 里反复重试。
Future<GlassCapability> probeGlassCapability({
  bool Function()? shaderSupported,
  Future<void> Function()? loadShader,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final supported = (shaderSupported ?? _shaderFilterSupported)();
  if (!supported) {
    return const GlassCapability(
      shaderSupported: false,
      shaderLoaded: false,
      reason: 'shader_filter_unsupported',
    );
  }
  try {
    await (loadShader ?? _loadShader)().timeout(timeout);
    return const GlassCapability(
      shaderSupported: true,
      shaderLoaded: true,
      reason: 'shader',
    );
  } on TimeoutException {
    return const GlassCapability(
      shaderSupported: true,
      shaderLoaded: false,
      reason: 'shader_load_timeout',
    );
  } catch (error) {
    return GlassCapability(
      shaderSupported: true,
      shaderLoaded: false,
      reason: 'shader_load_failed: $error',
    );
  }
}

bool _shaderFilterSupported() => ui.ImageFilter.isShaderFilterSupported;

Future<void> _loadShader() async {
  // 与 prism_ui 的 liquid_glass.dart 用的是同一个 asset；提前编译一次，
  // 失败就整场会话走 fallback。
  await ui.FragmentProgram.fromAsset(
    'packages/prism_ui/shaders/liquid_glass.frag',
  );
}

/// 让整棵子树读到降级状态。prism 自己的 LiquidGlassScope 只表达开关与档位。
class GlassModeScope extends InheritedWidget {
  const GlassModeScope({
    super.key,
    required this.mode,
    required this.capability,
    required this.forced,
    required super.child,
  });

  final GlassMode mode;
  final GlassCapability capability;
  final bool forced;

  static GlassModeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassModeScope>();

  static GlassMode modeOf(BuildContext context) =>
      maybeOf(context)?.mode ?? GlassMode.off;

  @override
  bool updateShouldNotify(GlassModeScope oldWidget) =>
      mode != oldWidget.mode ||
      capability != oldWidget.capability ||
      forced != oldWidget.forced;
}

/// 只换数值、不换外观的样式微调：参数全部显式抄一遍，避免以后 prism 加字段时
/// 静默丢值（少了就编译不过，比默认值悄悄生效好）。
prism.LiquidGlassStyle _tunedStyle(
  prism.LiquidGlassStyle s, {
  required double refraction,
  required double bevel,
  required double blur,
}) => prism.LiquidGlassStyle(
  tint: s.tint,
  contrast: s.contrast,
  blur: blur,
  haze: s.haze,
  hazeBlur: s.hazeBlur,
  refraction: refraction,
  bevel: bevel,
  saturation: s.saturation,
  brightness: s.brightness,
  rim: s.rim,
  rimWidth: s.rimWidth,
  rimTail: s.rimTail,
  rimFocus: s.rimFocus,
  rimAdded: s.rimAdded,
  endShade: s.endShade,
  dispersion: s.dispersion,
  rimBlur: s.rimBlur,
  hairline: s.hairline,
  hairlineSide: s.hairlineSide,
);

double _lerp(double from, double to, double t) => from + (to - from) * t;

/// 演示页的玻璃卡片。
///
/// 三种模式都由「设备能力 / 画质设置」决定，和手指动作无关：shader 交给
/// prism_ui，fallback 是真实模糊 + 主题色半透明面（不是发白的膜），off 是
/// 画质档位「无」时的一块主题色表面。任何一条路径在滚动、按压、回弹时都
/// 保持不变，所以卡片不会在滑动中被换成纯色。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.mode,
    required this.child,
    this.radius = AppRadii.xl,
    this.padding = const EdgeInsets.all(AppSpacing.md),
  });

  final GlassMode mode;
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final corners = BorderRadius.circular(radius);
    final padded = Padding(padding: padding, child: child);
    final dark = scheme.brightness == Brightness.dark;
    final ultra =
        prism.LiquidGlassScope.qualityOf(context) ==
        prism.LiquidGlassQuality.ultra;
    switch (mode) {
      case GlassMode.shader:
        // 三档必须真的分档：prism 的 quality 只对带 haze/色散的样式生效，
        // `regular` 在标准档下会被原样返回（空操作），所以档位落在这里。
        final resting = _tunedStyle(
          prism.LiquidGlassStyle.regular(scheme),
          refraction: ultra ? 60 : 24,
          bevel: ultra ? 20 : 10,
          blur: ultra ? 2.5 : 2.2,
        );
        final scrolling =
            Scrollable.maybeOf(context)?.position.isScrollingNotifier;
        if (scrolling == null) {
          return prism.LiquidGlass(
            style: resting,
            borderRadius: corners,
            child: padded,
          );
        }
        // 滚动中只降参数（折射/斜面/模糊），仍是同一条 shader 路径、同一个
        // widget 类型，数值平滑过渡；外观不换面，所以不会闪。
        return ValueListenableBuilder<bool>(
          valueListenable: scrolling,
          builder: (context, active, _) => TweenAnimationBuilder<double>(
            tween: Tween<double>(end: active ? 1 : 0),
            duration: AppMotion.exit,
            curve: AppMotion.fade,
            builder: (context, t, _) => prism.LiquidGlass(
              style: t == 0
                  ? resting
                  : _tunedStyle(
                      resting,
                      refraction: _lerp(resting.refraction, 14, t),
                      bevel: _lerp(resting.bevel, 6, t),
                      blur: _lerp(resting.blur, 1.6, t),
                    ),
              borderRadius: corners,
              child: padded,
            ),
          ),
        );
      case GlassMode.off:
        // 画质「无」：一块实心度高的主题色表面，仍然带一点透，不是白色。
        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(
              alpha: dark ? 0.92 : 0.94,
            ),
            borderRadius: corners,
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.9),
            ),
          ),
          child: padded,
        );
      case GlassMode.fallback:
        // shader 不可用的设备：真模糊 + 主题色半透明面。深浅两档都用
        // surfaceContainer 系，不再用 surfaceBright + 白边（那会发白）。
        final blur = dark ? (ultra ? 14.0 : 8.0) : (ultra ? 16.0 : 9.0);
        final tint = dark ? scheme.surfaceContainerHigh : scheme.surfaceContainer;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: corners,
            boxShadow: AppElevation.level2,
          ),
          child: ClipRRect(
            borderRadius: corners,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: dark ? 0.66 : 0.72),
                  borderRadius: corners,
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: padded,
              ),
            ),
          ),
        );
    }
  }
}
