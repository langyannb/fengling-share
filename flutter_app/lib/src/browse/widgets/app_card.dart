import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../models/app_item.dart';
import '../../theme/tokens.dart';
import 'remote_image.dart';

/// 列表里的一个软件：首页、分类/搜索、整合包子项共用同一张卡。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.item,
    this.onPressed,
    this.trailingText,
  });

  final AppItem item;
  final VoidCallback? onPressed;

  /// 代替 chevron 的右侧文字（如整合包子项的「查看」）。
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = [
      if (item.version.isNotEmpty) 'v${item.version}',
      if (item.downloadCount > 0) '${item.downloadCount} 次下载',
      if ((item.categoryName ?? '').isNotEmpty) item.categoryName!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: prism.Card(
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        child: prism.ListRow(
          leading: SizedBox.square(
            dimension: 48,
            child: RemoteImage(
              url: item.icon,
              radius: AppRadii.sm,
              fallback: _IconFallback(name: item.name),
            ),
          ),
          title: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          subtitle: meta.isEmpty
              ? null
              : Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
          trailing: trailingText != null
              ? Text(
                  trailingText!,
                  style: prism.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                )
              : GlyphIcon(
                  Glyphs.chevronForward,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
        ),
      ),
    );
  }
}

class _IconFallback extends StatelessWidget {
  const _IconFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.center,
      color: scheme.surfaceContainerHigh,
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
        style: prism.AppTextStyle.headline
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}
