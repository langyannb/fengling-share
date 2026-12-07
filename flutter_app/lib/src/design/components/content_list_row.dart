import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 列表行：图标、标题、副标题、尾随徽标，支持禁用态与拖拽手柄占位。
///
/// 行本身不接点击，交给外层 [AppCard]；这样一张卡就是一行，按压反馈统一。
class ContentListRow extends StatelessWidget {
  const ContentListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    this.trailing,
    this.enabled = true,
    this.showDragHandle = false,
    this.showChevron = true,
    this.danger = false,
    this.minHeight,
    this.subtitleMaxLines = 1,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;

  /// 尾随小徽标（版本、数量、状态），放在 trailing 前面。
  final String? badge;
  final Widget? trailing;
  final bool enabled;

  /// 拖拽手柄占位；排序功能接上之前只画不接手势。
  final bool showDragHandle;

  /// 没有 trailing/badge 时补一个 chevron，表示整行可点。
  final bool showChevron;

  /// 危险操作（退出群聊、删除）用错误色。
  final bool danger;

  final double? minHeight;

  /// 副标题行数。通知正文需要多行，默认仍是一行。
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final subtitle = this.subtitle;
    final badge = this.badge;
    final trailing = this.trailing;
    final titleColor = danger ? scheme.error : scheme.onSurface;
    final detailColor = danger ? scheme.error : scheme.onSurfaceVariant;
    final handle = showDragHandle
        ? SizedBox.square(
            dimension: 24,
            child: Center(
              child: GlyphIcon(
                Glyphs.dragHandle,
                size: 18,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
          )
        : null;
    final chevron = (trailing == null && badge == null && handle == null)
        ? (showChevron
              ? GlyphIcon(
                  Glyphs.chevronForward,
                  size: 16,
                  color: detailColor,
                )
              : null)
        : null;
    final end = (badge == null && trailing == null && handle == null)
        ? chevron
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.xs,
            children: [
              ?trailing,
              if (badge != null) _Badge(label: badge),
              ?handle,
            ],
          );
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: prism.ListRow(
        leading: leading,
        minHeight: minHeight,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: prism.AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(color: titleColor),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                maxLines: subtitleMaxLines,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: detailColor),
              ),
        trailing: end,
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: scheme.onPrimaryContainer),
      ),
    );
  }
}
