import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/theme_preview.dart';
import '../theme/color_scheme.dart';
import '../theme/glass.dart';
import '../theme/theme_controller.dart';
import '../theme/theme_state.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 外观设置：顶部整块预览，下面按 FlClash 实物的分组节奏排。
///
/// 分组标题是「图标 + 文字」，可选项尽量用带缩略图的行；FlClash 有、而本项目
/// 没有对应开关的分组（纯黑、底栏浮动、选项卡动画、字体、文本缩放）不画假控件。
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
      bar: PageBar(
        title: '外观',
        leading: PageBar.circleBack(context),
        titleStyle: prism.AppTextStyle.headline,
      ),
      body: PageBody(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final state = _controller.state;
            final scheme = prism.Theme.of(context).colorScheme;
            final light = _controller.schemeFor(Brightness.light);
            final dark = _controller.schemeFor(Brightness.dark);
            // 纯黑两行各自画自己的色板，不看当前选择，才好对照。
            final darkStandard = _controller.schemeFor(
              Brightness.dark,
              pureBlack: false,
            );
            final darkPure = _controller.schemeFor(
              Brightness.dark,
              pureBlack: true,
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              children: [
                ThemeMockup(glass: GlassModeScope.modeOf(context)),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.sun_max,
                  title: '主题模式',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (index, entry) in _modes(
                        light: light,
                        dark: dark,
                      ).indexed) ...[
                        if (index > 0) const _RowDivider(inset: 76),
                        _ModeRow(
                          label: entry.label,
                          thumbnail: entry.thumbnail,
                          selected: state.mode == entry.mode,
                          onTap: () => _update(
                            (state) => state.copyWith(mode: entry.mode),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.tv,
                  title: '纯黑模式',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      _ModeRow(
                        label: '标准',
                        thumbnail: ThemeThumbnail(scheme: darkStandard),
                        selected: !state.pureBlack,
                        onTap: () =>
                            _update((state) => state.copyWith(pureBlack: false)),
                      ),
                      const _RowDivider(inset: 76),
                      _ModeRow(
                        label: '纯黑',
                        thumbnail: ThemeThumbnail(scheme: darkPure),
                        selected: state.pureBlack,
                        onTap: () =>
                            _update((state) => state.copyWith(pureBlack: true)),
                      ),
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.paintbrush,
                  title: '主题色彩',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final row in _seedRows) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final preset in row)
                              _SeedSwatch(
                                fill: Color(preset.seed),
                                label: preset.label,
                                selected: state.color == preset,
                                onTap: () => _update(
                                  (state) => state.copyWith(color: preset),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      Row(
                        children: [
                          _SeedSwatch(
                            fill: Color(state.customColor),
                            label: '自定义',
                            selected: state.color == PresetColor.custom,
                            badge: CupertinoIcons.paintbrush,
                            onTap: () => _update(
                              (state) =>
                                  state.copyWith(color: PresetColor.custom),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: state.color == PresetColor.custom
                                ? prism.Slider(
                                    value: _hueOf(state.customColor),
                                    min: 0,
                                    max: 360,
                                    label:
                                        '色相 ${_hueOf(state.customColor).round()}°',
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
                                  )
                                : Text(
                                    '选「自定义」后用色相条挑颜色',
                                    style: prism.AppTextStyle.footnote
                                        .of(context)
                                        .copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _DynamicColorRow(controller: _controller),
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.square_stack_3d_up,
                  title: '配色风格',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final style in prism.ColorStyle.values)
                        _StyleChip(
                          label: style.label,
                          selected: state.style == style,
                          onTap: () => _update(
                            (state) => state.copyWith(style: style),
                          ),
                        ),
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.square_stack,
                  title: '底栏',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (index, entry) in _dockRows.indexed) ...[
                        if (index > 0) const _RowDivider(inset: 76),
                        _ModeRow(
                          label: entry.mode.label,
                          thumbnail: ThemeThumbnail(
                            floating: entry.mode == DockMode.floating,
                            wide: entry.mode == DockMode.docked,
                          ),
                          selected: state.dockMode == entry.mode,
                          onTap: () => _update(
                            (state) => state.copyWith(dockMode: entry.mode),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(
                  icon: CupertinoIcons.rectangle_split_3x1,
                  title: '选项卡动画',
                ),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (index, entry) in _tabAnimations.indexed) ...[
                        if (index > 0) const _RowDivider(inset: 76),
                        _ModeRow(
                          label: entry.label,
                          thumbnail: TabAnimationThumbnail(entry.animation),
                          selected: state.tabAnimation == entry.animation,
                          onTap: () => _update(
                            (state) =>
                                state.copyWith(tabAnimation: entry.animation),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const _SectionGap(),
                const _SectionHeader(icon: CupertinoIcons.drop, title: '液态玻璃'),
                prism.Card(
                  radius: AppRadii.xl,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (index, entry) in _glassRows(
                        _controller,
                      ).indexed) ...[
                        if (index > 0) const _RowDivider(inset: 76),
                        _ModeRow(
                          label: entry.label,
                          thumbnail: entry.thumbnail,
                          selected: entry.selected,
                          onTap: () => _controller.update(
                            _controller.state.copyWith(
                              enableBlur: entry.enableBlur,
                              glassQuality: entry.quality,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  _glassStatus(_controller),
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ModeEntry {
  const _ModeEntry(this.label, this.mode, this.thumbnail);

  final String label;
  final prism.ThemeMode mode;
  final Widget thumbnail;
}

/// 三行各自画自己的色板：深色缩略图传深色色板，才是真的深色（以前都画当前色板）。
List<_ModeEntry> _modes({
  required prism.ColorScheme light,
  required prism.ColorScheme dark,
}) => [
  _ModeEntry(
    '自动',
    prism.ThemeMode.system,
    ThemeThumbnail(scheme: light, darkScheme: dark, split: true),
  ),
  _ModeEntry('浅色', prism.ThemeMode.light, ThemeThumbnail(scheme: light)),
  _ModeEntry('深色', prism.ThemeMode.dark, ThemeThumbnail(scheme: dark)),
];

class _TabEntry {
  const _TabEntry(this.animation);

  final TabAnimation animation;

  String get label => animation.label;
}

/// 底栏两档：缩略图里悬浮是离底留边的胶囊，固定是通栏贴底。
class _DockEntry {
  const _DockEntry(this.mode);

  final DockMode mode;
}

const _dockRows = [
  _DockEntry(DockMode.floating),
  _DockEntry(DockMode.docked),
];

const _tabAnimations = [
  _TabEntry(TabAnimation.slide),
  _TabEntry(TabAnimation.fade),
];

class _GlassEntry {
  const _GlassEntry({
    required this.label,
    required this.thumbnail,
    required this.selected,
    required this.enableBlur,
    required this.quality,
  });

  final String label;
  final Widget thumbnail;
  final bool selected;
  final bool enableBlur;
  final prism.LiquidGlassQuality quality;
}

List<_GlassEntry> _glassRows(ThemeController controller) {
  final state = controller.state;
  final ultra = state.glassQuality == prism.LiquidGlassQuality.ultra;
  return [
    _GlassEntry(
      label: '无',
      thumbnail: const ThemeThumbnail(),
      selected: !state.enableBlur,
      enableBlur: false,
      quality: state.glassQuality,
    ),
    _GlassEntry(
      label: '标准',
      thumbnail: const ThemeThumbnail(glassDock: true),
      selected: state.enableBlur && !ultra,
      enableBlur: true,
      quality: prism.LiquidGlassQuality.standard,
    ),
    _GlassEntry(
      label: '极致',
      thumbnail: const ThemeThumbnail(glassDock: true),
      selected: state.enableBlur && ultra,
      enableBlur: true,
      quality: prism.LiquidGlassQuality.ultra,
    ),
  ];
}

String _glassStatus(ThemeController controller) {
  final mode = controller.glassMode;
  final state = controller.state;
  return switch (mode) {
    GlassMode.shader =>
      '当前为真实 shader 玻璃（${state.glassQuality == prism.LiquidGlassQuality.ultra ? '极致' : '标准'}）。',
    GlassMode.fallback => '当前为静态降级：${controller.glassCapability.description}。',
    GlassMode.off => '玻璃已关闭，浮层改用纯色。',
  };
}

List<List<PresetColor>> get _seedRows {
  final presets = PresetColor.presets;
  return [
    for (var i = 0; i < presets.length; i += 6)
      presets.sublist(i, i + 6 > presets.length ? presets.length : i + 6),
  ];
}

/// 分组之间的留白，和 FlClash 实物一样大：35dp 上面、22dp 下面。
class _SectionGap extends StatelessWidget {
  const _SectionGap();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 35);
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        children: [
          Icon(icon, size: 22, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(
            title,
            style: prism.AppTextStyle.headline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: inset, right: AppSpacing.md),
    child: prism.Divider(height: 1, thickness: 1),
  );
}

/// 带缩略图的一行：左缩略图、标签、右侧对勾。
class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.label,
    required this.thumbnail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Widget thumbnail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PressSurface(
      fill: const Color(0x00000000),
      shape: prism.AppShape.of(BorderRadius.circular(AppRadii.md)),
      onPressed: onTap,
      selected: selected,
      childFills: true,
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              thumbnail,
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.body
                      .of(context)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.enter,
                child: GlyphIcon(
                  Glyphs.check,
                  size: 22,
                  fill: 1,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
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
                style: prism.AppTextStyle.body
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                explanation,
                style: prism.AppTextStyle.footnote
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
                child: GlyphIcon(Glyphs.check, size: 18, fill: 1, color: check),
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
      radius: AppRadii.pill,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Text(
        label,
        style: prism.AppTextStyle.footnote
            .of(context)
            .copyWith(
              color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

double _hueOf(int argb) => HSLColor.fromColor(Color(argb)).hue;
