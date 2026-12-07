import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../theme/color_scheme.dart';
import '../theme/glass.dart';
import '../theme/theme_controller.dart';
import '../theme/theme_state.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 正式的外观设置页：改任何一项立即落盘并整站生效。
///
/// 顶部先给实时预览（FlClash 的 ThemeView 同样把预览放在第一屏），
/// 下面是模式、种子色、配色风格、玻璃四组；不再保留 M2 的 token 演示。
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key, required this.controller});

  final ThemeController controller;

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  late final ThemeController _controller = widget.controller;

  void _update(ThemeState Function(ThemeState state) change) =>
      _controller.update(change(_controller.state));

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(title: '外观', leading: PageBar.back(context)),
      body: PageBody(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final state = _controller.state;
            final scheme = prism.Theme.of(context).colorScheme;
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              children: [
                _LivePreview(controller: _controller),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '颜色、玻璃与模式改完立即生效，并随主题设置一起保存。',
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.section),
                _Section(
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
                    onChanged: (mode) =>
                        _update((state) => state.copyWith(mode: mode)),
                  ),
                ),
                const SizedBox(height: AppSpacing.section),
                _Section(
                  title: '种子色',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final preset in PresetColor.values)
                            _SeedSwatch(
                              fill: preset == PresetColor.custom
                                  ? Color(state.customColor)
                                  : Color(preset.seed),
                              label: preset.label,
                              selected: state.color == preset,
                              badge: preset == PresetColor.custom
                                  ? CupertinoIcons.paintbrush
                                  : null,
                              onTap: () => _update(
                                (state) => state.copyWith(color: preset),
                              ),
                            ),
                        ],
                      ),
                      if (state.color == PresetColor.custom) ...[
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: prism.Slider(
                                value: _hueOf(state.customColor),
                                min: 0,
                                max: 360,
                                label: '色相 ${_hueOf(state.customColor).round()}°',
                                onChanged: (hue) => _update(
                                  (state) => state.copyWith(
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
                            const SizedBox(width: AppSpacing.md),
                            _SeedDot(fill: Color(state.customColor)),
                          ],
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      _DynamicColorRow(controller: _controller),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.section),
                _Section(
                  title: '配色风格',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final style in PaletteStyle.values)
                            _StyleChip(
                              label: style.label,
                              selected: state.style == style,
                              onTap: () => _update(
                                (state) => state.copyWith(style: style),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      prism.SegmentedControl<ColorSpecVersion>(
                        segments: [
                          for (final spec in ColorSpecVersion.values)
                            (spec, spec.label),
                        ],
                        value: state.spec,
                        size: prism.TonalButtonSize.compact,
                        stretches: true,
                        onChanged: (spec) =>
                            _update((state) => state.copyWith(spec: spec)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.section),
                _Section(
                  title: '玻璃效果',
                  child: _GlassControls(controller: _controller),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LivePreview extends StatelessWidget {
  const _LivePreview({required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = controller.glassMode;
    // 深色下用容器色阶做背景：primary/tertiary 在深色是高亮的，直接铺满
    // 会把玻璃卡片洗成一块白。
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      height: 236,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [scheme.primaryContainer, scheme.tertiaryContainer]
              : [scheme.primary, scheme.secondary, scheme.tertiary],
        ),
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: GlassSurface(
        mode: mode,
        radius: AppRadii.md,
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _PreviewAvatar(),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '实时预览',
                        style: prism.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                      Text(
                        mode == GlassMode.shader
                            ? 'Liquid Glass · shader'
                            : mode == GlassMode.fallback
                            ? '静态降级 · 半透明纯色'
                            : '玻璃已关闭',
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                prism.Switch(value: true, onChanged: (_) {}),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: prism.TonalButton(
                      label: '主按钮',
                      size: prism.TonalButtonSize.compact,
                      onPressed: () {},
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: prism.OutlinedButton(
                      onPressed: () {},
                      child: const Text('次按钮'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const _PreviewDock(),
          ],
        ),
      ),
    );
  }
}

class _PreviewAvatar extends StatelessWidget {
  const _PreviewAvatar();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: scheme.primary,
        shape: prism.AppShape.circle,
      ),
      child: Text(
        '铃',
        style: prism.AppTextStyle.subheadline
            .of(context, emphasized: true)
            .copyWith(color: scheme.onPrimary),
      ),
    );
  }
}

/// 预览里的迷你底栏：选中镜头 + 四格图标，验证底栏配色与种子色同步。
class _PreviewDock extends StatelessWidget {
  const _PreviewDock();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final lens = prism.SurfaceLevel.floatingOf(scheme).next.colorOf(scheme);
    return Container(
      height: 38,
      padding: const EdgeInsets.all(AppSpacing.xxs),
      decoration: ShapeDecoration(
        color: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
        shape: prism.AppShape.full,
      ),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: Container(
                decoration: i == 0
                    ? ShapeDecoration(
                        color: lens,
                        shape: prism.AppShape.full,
                      )
                    : null,
                alignment: Alignment.center,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: ShapeDecoration(
                    color: i == 0 ? scheme.primary : scheme.onSurfaceVariant,
                    shape: prism.AppShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DynamicColorRow extends StatelessWidget {
  const _DynamicColorRow({required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final scheme = prism.Theme.of(context).colorScheme;
    final available = controller.dynamicColorAvailable;
    final system = controller.systemColors;
    final explanation = available
        ? '取系统壁纸主色，关闭后使用上面的种子色'
        : system == null
        ? '这台设备读不到系统取色，只能用种子色'
        : '系统版本低于 Android 12，只能用种子色';
    return Row(
      children: [
        prism.Switch(
          value: state.useDynamicColor && available,
          onChanged: available
              ? (value) =>
                    controller.update(state.copyWith(useDynamicColor: value))
              : null,
          semanticLabel: '动态取色',
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '动态取色',
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                explanation,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GlassControls extends StatelessWidget {
  const _GlassControls({required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final scheme = prism.Theme.of(context).colorScheme;
    final capability = controller.glassCapability;
    final mode = controller.glassMode;
    final status = mode == GlassMode.shader
        ? '当前为真实 shader 玻璃（${state.glassQuality == prism.LiquidGlassQuality.ultra ? '极致' : '标准'}）'
        : mode == GlassMode.fallback
        ? '当前为静态降级：${capability.description}'
        : '玻璃已关闭，浮层改用纯色';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            prism.Switch(
              value: state.enableBlur,
              onChanged: (value) =>
                  controller.update(state.copyWith(enableBlur: value)),
              semanticLabel: '玻璃效果',
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                '玻璃效果',
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
            ),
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
              controller.update(state.copyWith(glassQuality: quality)),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '$status。低端机或 shader 不可用时自动降级为半透明纯色，不影响功能。',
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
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

/// FlClash 的色板格：44dp 格子里 32dp 色点，选中时外环淡入、对勾弹入。
class _SeedSwatch extends StatelessWidget {
  const _SeedSwatch({
    required this.fill,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  static const double _size = 44;
  static const double _dot = 32;

  final Color fill;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 右下角小徽标：自定义色用画笔，和预设圆片区分开。
  final IconData? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final badge = this.badge;
    final reduced = disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : AppMotion.enter;
    final check = fill.computeLuminance() > 0.5
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: prism.AppShape.circle,
        onPressed: onTap,
        selected: selected,
        childFills: true,
        child: SizedBox.square(
          dimension: _size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: duration,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: prism.AppShape.circle.copyWith(
                      side: BorderSide(color: fill, width: 2.5),
                    ),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
              _SeedDot(fill: fill),
              AnimatedScale(
                scale: selected ? 1 : 0,
                duration: duration,
                curve: AppMotion.settle,
                child: GlyphIcon(
                  Glyphs.check,
                  size: 18,
                  fill: 1,
                  color: check,
                ),
              ),
              if (badge != null)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: ShapeDecoration(
                      color: scheme.surface,
                      shape: prism.AppShape.circle.copyWith(
                        side: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Icon(
                      badge,
                      size: 10,
                      color: scheme.onSurfaceVariant,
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

class _SeedDot extends StatelessWidget {
  const _SeedDot({required this.fill});

  final Color fill;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _SeedSwatch._dot,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: fill, shape: prism.AppShape.circle),
    ),
  );
}

class _StyleChip extends StatelessWidget {
  const _StyleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      isSelected: selected,
      fillsSelection: selected,
      onPressed: onTap,
      radius: AppRadii.sm,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      child: Text(
        label,
        style: prism.AppTextStyle.footnote.of(context).copyWith(
          color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

double _hueOf(int argb) => HSLColor.fromColor(Color(argb)).hue;
