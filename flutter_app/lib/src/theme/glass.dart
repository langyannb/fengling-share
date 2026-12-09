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

/// 档位的样式：只换数值，不换渲染路径。参数全部显式抄一遍，避免以后 prism
/// 加字段时静默丢值（少了就编译不过，比默认值悄悄生效好）。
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

/// 浮层的「玻璃面」：只有浮在内容之上的东西（底栏以外）才用它。
///
/// 两个档位由组件自己声明（见 [AppGlassLayer]），能不能给玻璃由设备决定：
/// 画质「无」或 [AppGlassLayer.solid] 画实心，shader 可用画玻璃，没有 shader
/// 退到内部的 frosted（真模糊 + 主题色半透明面，不是发白的膜）。任何一条路径
/// 在滚动、按压、回弹时都不变，所以浮层不会在滑动中被换成纯色。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.layer,
    required this.child,
    this.radius = AppRadii.xl,
    this.padding = const EdgeInsets.all(AppSpacing.md),
  });

  final AppGlassLayer layer;
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = GlassModeScope.modeOf(context);
    final corners = BorderRadius.circular(radius);
    final padded = Padding(padding: padding, child: child);
    final dark = scheme.brightness == Brightness.dark;
    if (layer == AppGlassLayer.solid || mode == GlassMode.off) {
      final edge = solidEdgeOf(scheme);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
          borderRadius: corners,
          border: edge == null ? null : Border.all(color: edge),
          boxShadow: AppElevation.level2,
        ),
        child: padded,
      );
    }
    final ultra =
        prism.LiquidGlassScope.qualityOf(context) ==
        prism.LiquidGlassQuality.ultra;
    return switch (mode) {
      GlassMode.shader => prism.LiquidGlass(
        // 三档必须真的分档：prism 的 quality 只对带 haze/色散的样式生效，
        // `regular` 在标准档下会被原样返回（空操作），所以档位落在这里。
        style: _tunedStyle(
          prism.LiquidGlassStyle.regular(scheme),
          refraction: ultra ? 60 : 24,
          bevel: ultra ? 20 : 10,
          blur: ultra ? 2.5 : 2.2,
        ),
        borderRadius: corners,
        child: padded,
      ),
      // 要玻璃但设备给不了 shader：真模糊 + 主题色半透明面，深浅两档都用
      // surfaceContainer 系，不再用 surfaceBright + 白边（那会发白）。
      _ => _FrostedSurface(
        radius: radius,
        blur: dark ? (ultra ? 14.0 : 8.0) : (ultra ? 16.0 : 9.0),
        tint: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
        alpha: dark ? 0.66 : 0.72,
        child: padded,
      ),
    };
  }
}

/// 实心面的 1px 边：浅色靠阴影分界，深色才需要；纯黑模式卡与页底的色差更小。
Color? solidEdgeOf(prism.ColorScheme scheme) {
  if (scheme.brightness != Brightness.dark) return null;
  final pureBlack = scheme.surface.toARGB32() == 0xFF000000;
  return scheme.outlineVariant.withValues(alpha: pureBlack ? 0.16 : 0.10);
}

/// 无 shader 时的内部降级：模糊 + 半透明主题色。组件看不到这一层。
class _FrostedSurface extends StatelessWidget {
  const _FrostedSurface({
    required this.radius,
    required this.blur,
    required this.tint,
    required this.alpha,
    required this.child,
  });

  final double radius;
  final double blur;
  final Color tint;
  final double alpha;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final corners = BorderRadius.circular(radius);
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
              color: tint.withValues(alpha: alpha),
              borderRadius: corners,
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
