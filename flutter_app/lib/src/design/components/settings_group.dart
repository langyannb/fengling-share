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

/// 一行设置项：左侧图标、标题、可选副标题，右侧值/开关/箭头。
///
/// 图标不再垫底色容器（FlClash 实物是裸图标）；[danger] 只染图标与标题，
/// 业务上仍需二次确认。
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
                      style: prism.AppTextStyle.body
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
      leading:
          leading ??
          (icon == null
              ? null
              : ExcludeSemantics(
                  child: Icon(
                    icon,
                    size: 22,
                    color: danger ? scheme.error : scheme.onSurfaceVariant,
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
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
      trailing: end,
      onPressed: enabled ? onTap : null,
    );
  }
}
