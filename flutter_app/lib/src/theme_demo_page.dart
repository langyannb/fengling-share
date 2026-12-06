import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'theme/color_scheme.dart';
import 'theme/glass.dart';
import 'theme/theme_controller.dart';
import 'theme/theme_state.dart';
import 'theme/tokens.dart';

/// M2 的唯一新增页面：prism_ui 主题、尺寸 token、动效与玻璃的可交互演示。
/// 不做首页 / 详情等业务页。
class ThemeDemoPage extends StatefulWidget {
  const ThemeDemoPage({super.key, required this.controller});

  final ThemeController controller;

  @override
  State<ThemeDemoPage> createState() => _ThemeDemoPageState();
}

class _ThemeDemoPageState extends State<ThemeDemoPage> {
  late final ThemeController _controller = widget.controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final state = _controller.state;
        final mode = _controller.glassMode;
        return prism.LiquidGlassScope(
          enabled: mode == GlassMode.shader,
          quality: state.glassQuality,
          child: GlassModeScope(
            mode: mode,
            capability: _controller.glassCapability,
            forced: _controller.forceFallback,
            child: prism.Surface(
              color: prism.Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.md,
                    AppSpacing.page,
                    AppSpacing.xxl,
                  ),
                  children: [
                    _Header(controller: _controller),
                    const SizedBox(height: AppSpacing.lg),
                    _modeSection(context, state),
                    const SizedBox(height: AppSpacing.lg),
                    _styleSection(context, state),
                    const SizedBox(height: AppSpacing.lg),
                    _specSection(context, state),
                    const SizedBox(height: AppSpacing.lg),
                    _seedSection(context, state),
                    const SizedBox(height: AppSpacing.lg),
                    _dynamicSection(context, state),
                    const SizedBox(height: AppSpacing.lg),
                    _glassControls(context, state),
                    const SizedBox(height: AppSpacing.md),
                    _glassPreview(context, state, mode),
                    const SizedBox(height: AppSpacing.lg),
                    _tokensSection(context),
                    const SizedBox(height: AppSpacing.lg),
                    _motionSection(context),
                    const SizedBox(height: AppSpacing.lg),
                    _rolesSection(context),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _modeSection(BuildContext context, ThemeState state) {
    return _Section(
      title: '主题模式',
      child: prism.SegmentedControl<prism.ThemeMode>(
        segments: const [
          (prism.ThemeMode.system, '跟随系统'),
          (prism.ThemeMode.light, '浅色'),
          (prism.ThemeMode.dark, '深色'),
        ],
        value: state.mode,
        size: prism.TonalButtonSize.compact,
        stretches: true,
        onChanged: (mode) => _controller.update(state.copyWith(mode: mode)),
      ),
    );
  }

  Widget _styleSection(BuildContext context, ThemeState state) {
    final scheme = prism.Theme.of(context).colorScheme;
    return _Section(
      title: '色板样式 · ${PaletteStyle.values.length} 种',
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final style in PaletteStyle.values)
            prism.Card(
              onPressed: () => _controller.update(state.copyWith(style: style)),
              fill: state.style == style
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerLow,
              radius: AppRadii.sm,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xxs,
              ),
              child: Text(
                style.label,
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(
                      color: state.style == style
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _specSection(BuildContext context, ThemeState state) {
    return _Section(
      title: '色彩规范',
      child: prism.SegmentedControl<ColorSpecVersion>(
        segments: [
          for (final spec in ColorSpecVersion.values) (spec, spec.label),
        ],
        value: state.spec,
        size: prism.TonalButtonSize.compact,
        stretches: true,
        onChanged: (spec) => _controller.update(state.copyWith(spec: spec)),
      ),
    );
  }

  Widget _seedSection(BuildContext context, ThemeState state) {
    final scheme = prism.Theme.of(context).colorScheme;
    final activeSeed = _controller.activeSeed;
    return _Section(
      title: '种子色',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.useDynamicColor && _controller.dynamicColorAvailable
                ? '当前生效：系统取色 ${_hex(Color(activeSeed))}'
                : '当前生效：${state.color.label} ${_hex(Color(state.seed))}',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final preset in PresetColor.values)
                _Swatch(
                  color: Color(preset.seed),
                  selected: state.color == preset,
                  onTap: () =>
                      _controller.update(state.copyWith(color: preset)),
                ),
            ],
          ),
          if (state.color == PresetColor.custom) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: prism.Slider(
                    value: _hueOf(state.customColor),
                    min: 0,
                    max: 360,
                    label: '色相 ${_hueOf(state.customColor).round()}°',
                    onChanged: (hue) => _controller.update(
                      state.copyWith(
                        customColor: HSLColor.fromAHSL(
                          1,
                          hue,
                          0.72,
                          0.5,
                        ).toColor().toARGB32(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Color(state.customColor),
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _dynamicSection(BuildContext context, ThemeState state) {
    final scheme = prism.Theme.of(context).colorScheme;
    final system = _controller.systemColors;
    final available = _controller.dynamicColorAvailable;
    final text = system == null
        ? '取色通道不可用，回退种子色'
        : !available
        ? 'SDK ${system.sdkInt} 无系统取色，回退种子色'
        : 'system_accent1 ${_hex(Color(system.accent1!))}';
    return _Section(
      title: '动态取色（Android 12+）',
      child: Row(
        children: [
          prism.Switch(
            value: state.useDynamicColor && available,
            onChanged: available
                ? (value) =>
                      _controller.update(state.copyWith(useDynamicColor: value))
                : null,
            semanticLabel: '动态取色',
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassControls(BuildContext context, ThemeState state) {
    final scheme = prism.Theme.of(context).colorScheme;
    final capability = _controller.glassCapability;
    final mode = _controller.glassMode;
    return _Section(
      title: '玻璃',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              prism.Switch(
                value: state.enableBlur,
                onChanged: (value) =>
                    _controller.update(state.copyWith(enableBlur: value)),
                semanticLabel: '启用玻璃',
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('启用玻璃（enable_blur）')),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          prism.SegmentedControl<prism.LiquidGlassQuality>(
            segments: const [
              (prism.LiquidGlassQuality.standard, '标准'),
              (prism.LiquidGlassQuality.ultra, '极致'),
            ],
            value: state.glassQuality,
            size: prism.TonalButtonSize.compact,
            stretches: true,
            onChanged: (quality) =>
                _controller.update(state.copyWith(glassQuality: quality)),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              prism.Switch(
                value: _controller.forceFallback,
                onChanged: _controller.setForceFallback,
                semanticLabel: '强制降级',
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('调试：强制 glassMode=fallback')),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'glassMode=${mode.name} · ${capability.description}',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _glassPreview(BuildContext context, ThemeState state, GlassMode mode) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      height: 220,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.tertiary, scheme.secondary],
        ),
        borderRadius: BorderRadius.circular(AppRadii.xl),
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: GlassSurface(
          mode: mode,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Liquid Glass',
                style: prism.AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                mode == GlassMode.shader
                    ? '真实 shader'
                    : mode == GlassMode.fallback
                    ? '静态降级（半透明 + 圆角 + 边框高光）'
                    : '玻璃已关闭（普通表面）',
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              prism.TonalButton(
                label: '玻璃按钮',
                size: prism.TonalButtonSize.section,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tokensSection(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return _Section(
      title: '尺寸 token',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('spacing'),
          const SizedBox(height: AppSpacing.xs),
          for (final entry in _spacingTokens)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      entry.$1,
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  Container(
                    width: entry.$2 * 3,
                    height: 8,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(AppRadii.xs),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '${entry.$2.toInt()}dp',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          const Text('radius'),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              for (final entry in _radiusTokens) ...[
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(entry.$2),
                  ),
                  child: Text(
                    entry.$1,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onPrimaryContainer),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text('elevation'),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              for (final entry in _elevationTokens) ...[
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    boxShadow: entry.$2,
                  ),
                  child: Text(
                    entry.$1,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _motionSection(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return _Section(
      title: '动效与转场',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '转场走 prism_ui 的 CardPageRoute 弹簧；常量来自 motion.dart。',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          prism.TonalButton(
            label: '打开转场演示',
            onPressed: () => Navigator.of(context).push(
              prism.CardPageRoute<void>(
                builder: (context) => const _TransitionDemoPage(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rolesSection(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final roles = <(String, Color)>[
      ('primary', scheme.primary),
      ('onPrimary', scheme.onPrimary),
      ('primaryContainer', scheme.primaryContainer),
      ('secondary', scheme.secondary),
      ('tertiary', scheme.tertiary),
      ('surface', scheme.surface),
      ('surfaceContainer', scheme.surfaceContainer),
      ('surfaceContainerHigh', scheme.surfaceContainerHigh),
      ('error', scheme.error),
    ];
    return _Section(
      title: '色位',
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final role in roles)
            SizedBox(
              width: 104,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: role.$2,
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    role.$1,
                    style: prism.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Text(
                    _hex(role.$2),
                    style: prism.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final state = controller.state;
    final modeLabel = switch (state.mode) {
      prism.ThemeMode.system => '跟随系统',
      prism.ThemeMode.light => '浅色',
      prism.ThemeMode.dark => '深色',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '风铃分享 · M2',
          style: prism.AppTextStyle.title1.of(context, emphasized: true),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'prism_ui 设计系统演示',
          style: prism.AppTextStyle.callout
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '$modeLabel · ${state.style.label} · ${state.spec.storageName}'
          ' · seed ${_hex(Color(controller.activeSeed))}',
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: prism.AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.sm),
        child,
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 3 : 1,
          ),
        ),
      ),
    );
  }
}

class _TransitionDemoPage extends StatefulWidget {
  const _TransitionDemoPage();

  @override
  State<_TransitionDemoPage> createState() => _TransitionDemoPageState();
}

class _TransitionDemoPageState extends State<_TransitionDemoPage>
    with SingleTickerProviderStateMixin {
  static const _springSeconds = 0.7;
  static const _springDuration = Duration(milliseconds: 700);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _springDuration,
  );
  late final Animation<double> _spring = _controller.drive(
    CurveTween(
      curve: prism.SpringCurve(prism.dropletSpring, seconds: _springSeconds),
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  prism.TonalButton(
                    label: '返回',
                    size: prism.TonalButtonSize.compact,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '弹簧与转场',
                style: prism.AppTextStyle.title2.of(context, emphasized: true),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '页面进场由 CardPageRoute 的弹簧驱动；下面这段是同一组 '
                'dropletSpring 常量。',
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.xl),
              LayoutBuilder(
                builder: (context, constraints) {
                  final travel = constraints.maxWidth - 48;
                  return SizedBox(
                    height: 72,
                    child: AnimatedBuilder(
                      animation: _spring,
                      builder: (context, child) {
                        final value = _spring.value.clamp(0.0, 1.0).toDouble();
                        return Stack(
                          children: [
                            Positioned(
                              left: value * travel,
                              top: 12,
                              child: Transform.scale(
                                scale: 0.6 + value * 0.4,
                                child: child,
                              ),
                            ),
                          ],
                        );
                      },
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              prism.TonalButton(
                label: '重播弹簧',
                onPressed: () => _controller.forward(from: 0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _hex(Color color) {
  final value = color.toARGB32() & 0xFFFFFF;
  return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

double _hueOf(int argb) => HSLColor.fromColor(Color(argb)).hue;

const _spacingTokens = <(String, double)>[
  ('xxs', AppSpacing.xxs),
  ('xs', AppSpacing.xs),
  ('sm', AppSpacing.sm),
  ('md', AppSpacing.md),
  ('lg', AppSpacing.lg),
  ('xl', AppSpacing.xl),
  ('xxl', AppSpacing.xxl),
];

const _radiusTokens = <(String, double)>[
  ('xs', AppRadii.xs),
  ('sm', AppRadii.sm),
  ('md', AppRadii.md),
  ('lg', AppRadii.lg),
  ('xl', AppRadii.xl),
];

const _elevationTokens = <(String, List<BoxShadow>)>[
  ('0', <BoxShadow>[]),
  ('1', AppElevation.level1),
  ('2', AppElevation.level2),
];
