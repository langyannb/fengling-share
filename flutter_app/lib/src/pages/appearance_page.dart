import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/settings_group.dart';
import '../design/components/theme_preview.dart';
import '../theme/color_scheme.dart';
import '../theme/glass.dart';
import '../theme/theme_controller.dart';
import '../theme/theme_state.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 外观设置：顶部整块预览，其余全是 FlClash 那种「行 → 弹出菜单」的选择器。
///
/// 多选一一律用 prism 的 `PopupAnchor` + `PopupMenu`（和长按撤回菜单同一个组件），
/// 行右侧只显示当前值；行下面不放说明小字。开关类（纯黑、动态取色）仍然用
/// `prism.Switch`，不塞进菜单。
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
            final dynamicOk = _controller.dynamicColorAvailable;
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              children: [
                ThemeMockup(glass: GlassModeScope.modeOf(context)),
                SettingsGroup(
                  title: '主题',
                  children: [
                    SettingsChoiceRow<prism.ThemeMode>(
                      icon: CupertinoIcons.sun_max,
                      title: '主题模式',
                      value: state.mode,
                      options: const [
                        (prism.ThemeMode.system, '自动'),
                        (prism.ThemeMode.light, '浅色'),
                        (prism.ThemeMode.dark, '深色'),
                      ],
                      onSelected: (mode) =>
                          _update((state) => state.copyWith(mode: mode)),
                    ),
                    SettingsRow(
                      icon: CupertinoIcons.tv,
                      title: '纯黑模式',
                      showChevron: false,
                      trailing: prism.Switch(
                        value: state.pureBlack,
                        onChanged: (value) => _update(
                          (state) => state.copyWith(pureBlack: value),
                        ),
                      ),
                    ),
                    SettingsRow(
                      icon: CupertinoIcons.paintbrush,
                      title: '动态取色',
                      showChevron: false,
                      trailing: prism.Switch(
                        value: state.useDynamicColor && dynamicOk,
                        onChanged: dynamicOk
                            ? (value) => _update(
                                (state) =>
                                    state.copyWith(useDynamicColor: value),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
                const prism.ListHeader(title: '主题色彩'),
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
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SettingsGroup(
                  title: '界面',
                  children: [
                    SettingsChoiceRow<prism.ColorStyle>(
                      icon: CupertinoIcons.square_stack_3d_up,
                      title: '配色风格',
                      value: state.style,
                      options: [
                        for (final style in prism.ColorStyle.values)
                          (style, style.label),
                      ],
                      onSelected: (style) => _update(
                        (state) => state.copyWith(style: style),
                      ),
                    ),
                    SettingsChoiceRow<DockMode>(
                      icon: CupertinoIcons.square_stack,
                      title: '底栏',
                      value: state.dockMode,
                      options: const [
                        (DockMode.floating, '悬浮'),
                        (DockMode.docked, '固定'),
                      ],
                      onSelected: (mode) => _update(
                        (state) => state.copyWith(dockMode: mode),
                      ),
                    ),
                    SettingsChoiceRow<(bool, prism.LiquidGlassQuality)>(
                      icon: CupertinoIcons.drop,
                      title: '液态玻璃',
                      value: (state.enableBlur, state.glassQuality),
                      options: const [
                        ((false, prism.LiquidGlassQuality.standard), '无'),
                        ((true, prism.LiquidGlassQuality.standard), '标准'),
                        ((true, prism.LiquidGlassQuality.ultra), '极致'),
                      ],
                      onSelected: (tier) => _controller.update(
                        state.copyWith(
                          enableBlur: tier.$1,
                          glassQuality: tier.$2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

List<List<PresetColor>> get _seedRows {
  final presets = PresetColor.presets;
  return [
    for (var i = 0; i < presets.length; i += 6)
      presets.sublist(i, i + 6 > presets.length ? presets.length : i + 6),
  ];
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
              Opacity(
                opacity: selected ? 1 : 0,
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
              Transform.scale(
                scale: selected ? 1 : 0,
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

double _hueOf(int argb) => HSLColor.fromColor(Color(argb)).hue;
