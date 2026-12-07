import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../browse/widgets/browse_states.dart' show SectionTitle;
import '../../theme/tokens.dart';

/// 设置页的分组：小标题 + 一组同色卡片行。
///
/// 行本体用 prism 的 [prism.DecorationListItem]，贴相邻行自动拼成一张卡片，
/// 首尾圆角、行间发丝线、按压墨迹都由 prism 给，不在页面里手画。
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      prism.generateGroup(children),
    ],
  );
}

/// 一行设置项：左侧图标井、标题、可选副标题，右侧值/开关/箭头。
///
/// [danger] 把标题与图标染成 error；业务上仍需二次确认，颜色只是提示。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.enabled = true,
    this.showChevron = true,
    this.subtitleMaxLines = 2,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// 覆盖 [icon] 的任意前导件（头像等）。
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  final bool enabled;
  final bool showChevron;
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final subtitle = this.subtitle;
    final icon = this.icon;
    final leading = this.leading;
    final value = this.value;
    final trailing = this.trailing;
    final end =
        trailing ??
        (value != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpacing.xs,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 168),
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: prism.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (showChevron && onTap != null)
                    GlyphIcon(
                      Glyphs.chevronForward,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                ],
              )
            : (showChevron && onTap != null
                  ? GlyphIcon(
                      Glyphs.chevronForward,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    )
                  : null));
    return prism.DecorationListItem(
      leading: leading ??
          (icon == null ? null : _RowIcon(icon: icon, danger: danger)),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: prism.AppTextStyle.subheadline
            .of(context, emphasized: true)
            .copyWith(color: danger ? scheme.error : scheme.onSurface),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
      trailing: end,
      onPressed: enabled ? onTap : null,
    );
  }
}

/// 图标井：抬升一级的中性表面，图标本身不上色，只有危险项借 error。
class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.icon, required this.danger});

  final IconData icon;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: prism.SurfaceScope.of(context).next.colorOf(scheme),
          shape: prism.AppShape.md,
        ),
        child: Icon(
          icon,
          size: 20,
          color: danger ? scheme.error : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
