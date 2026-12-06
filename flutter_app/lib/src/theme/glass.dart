import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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

/// 演示页的玻璃卡片。
///
/// shader 路径交给 prism_ui；fallback 是「半透明纯色 + 圆角 + 边框高光」，
/// 与旧版 API<31 的观感对齐，不是把效果关掉。off 只给一块普通表面。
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
    switch (mode) {
      case GlassMode.shader:
        return prism.LiquidGlass(
          style: prism.LiquidGlassStyle.regular(scheme),
          borderRadius: corners,
          child: padded,
        );
      case GlassMode.off:
        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: corners,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: padded,
        );
      case GlassMode.fallback:
        final dark = scheme.brightness == Brightness.dark;
        final tint = dark ? scheme.surfaceContainer : scheme.surfaceBright;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tint.withValues(alpha: dark ? 0.72 : 0.78),
                tint.withValues(alpha: dark ? 0.52 : 0.58),
              ],
            ),
            borderRadius: corners,
            border: Border.all(
              color: const Color(
                0xFFFFFFFF,
              ).withValues(alpha: dark ? 0.22 : 0.62),
            ),
            boxShadow: AppElevation.level2,
          ),
          child: padded,
        );
    }
  }
}
