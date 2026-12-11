import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 设置页的分组：灰棕色小标题 + 一组同色卡片行。
///
/// 标题用 prism 自己的 [prism.ListHeader]（35dp 上留白、17sp w600、两侧 16dp），
/// 行本体用 [prism.DecorationListItem]，贴相邻行自动拼成一张卡片。
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.title,
    required this.children,
    this.atTop = false,
  });

  final String title;
  final List<Widget> children;

  /// 分组位于列表最顶端时省掉上面的 35dp 留白。
  final bool atTop;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      prism.ListHeader(title: title, atTop: atTop),
      prism.generateGroup(children),
    ],
  );
}

/// 一行设置项：左侧裸图标 + 标题，右侧值/开关/箭头，单行。
///
/// 行高、内边距、图标尺寸、分割线（从标题左沿起）全部由 prism 的
/// [prism.DecorationListItem] 决定，这里不写数字；[danger] 只染图标与标题。
/// 行下面不放说明小字：需要值就进 `value`/`trailing`。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.enabled = true,
    this.showChevron = true,
  });

  final String title;
  final IconData? icon;

  /// 覆盖 [icon] 的任意前导件（头像等）。
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  final bool enabled;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final icon = this.icon;
    final leading = this.leading;
    final value = this.value;
    final trailing = this.trailing;
    // 右端统一成「值 + 可选徽标 + 箭头」：trailing 与 value 不再互斥，
    // 这样通知中心能同时带未读角和箭头。
    final chevron = showChevron && onTap != null
        ? GlyphIcon(Glyphs.chevronForward, color: scheme.onSurfaceVariant)
        : null;
    final end =
        trailing == null && value == null && chevron == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpacing.xs,
                children: [
                  if (value != null)
                    ConstrainedBox(
                      // prism 的 ListRow 把 trailing 限高 56dp，两行正文
                      // （~48dp）还放得下；168 太窄，邮箱/时间会被截。
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: prism.AppTextStyle.body
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  if (trailing != null) trailing,
                  if (chevron != null) chevron,
                ],
              );
    return prism.DecorationListItem(
      leading:
          leading ??
          (icon == null
              ? null
              : ExcludeSemantics(
                  child: Icon(
                    icon,
                    color: danger ? scheme.error : scheme.onSurface,
                  ),
                )),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: prism.AppTextStyle.body
            .of(context)
            .copyWith(color: danger ? scheme.error : scheme.onSurface),
      ),
      trailing: end,
      onPressed: enabled ? onTap : null,
    );
  }
}

/// 多选一的行：右侧显示当前值，点开是 prism 的弹出菜单（和长按撤回同一个
/// `PopupMenu`），选中的那项带勾。面板外观、圆角、动画全部吃 prism 默认。
class SettingsChoiceRow<T> extends StatelessWidget {
  const SettingsChoiceRow({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onSelected,
    this.icon,
  });

  final String title;
  final T value;

  /// (选项值, 菜单里显示的名字)，顺序就是菜单顺序。
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;
  final IconData? icon;

  String get _label {
    for (final (option, label) in options) {
      if (option == value) return label;
    }
    return options.first.$2;
  }

  @override
  Widget build(BuildContext context) => prism.PopupAnchor(
    targetBuilder: (open) =>
        SettingsRow(icon: icon, title: title, value: _label, onTap: open),
    popupBuilder: (_) => prism.PopupMenu(
      items: [
        for (final (option, label) in options)
          prism.PopupMenuItem(
            label: label,
            checked: option == value,
            onPressed: () => onSelected(option),
          ),
      ],
    ),
  );
}
