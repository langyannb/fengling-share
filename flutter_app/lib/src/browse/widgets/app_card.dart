import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../design/components/app_card.dart' as design;
import '../../design/motion/app_hero.dart';
import '../../design/motion/fade_in_image_box.dart';
import '../../models/app_item.dart';
import '../../theme/tokens.dart';
import '../catalog.dart';

/// 商店式软件卡：左图标、中间名称/版本/下载数/分类标签、右侧箭头。
///
/// 首页与分类/搜索共用。图标 18dp 圆角 + 轻阴影是商店列表的层次来源；
/// [heroScope] 传了才包 Hero（详情头图会从这张卡飞过去）。
class StoreAppRow extends StatelessWidget {
  const StoreAppRow({
    super.key,
    required this.item,
    this.onPressed,
    this.heroScope,
    this.bottomGap = AppSpacing.card,
  });

  final AppItem item;
  final VoidCallback? onPressed;
  final String? heroScope;
  final double bottomGap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = appMetaLine(item);
    final category = (item.categoryName ?? '').trim();
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: design.AppCard(
        padding: EdgeInsets.zero,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              AppHero(
                scope: heroScope ?? '',
                appId: item.id,
                enabled: heroScope != null,
                child: _Icon(item: item),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (category.isNotEmpty || item.isNew == 1) ...[
                      const SizedBox(height: AppSpacing.xs - 2),
                      Row(
                        children: [
                          if (category.isNotEmpty)
                            _CategoryTag(
                              label: category,
                              tint: categoryColor(
                                item.categoryColor ?? '',
                                scheme.primary,
                              ),
                            ),
                          if (category.isNotEmpty && item.isNew == 1)
                            const SizedBox(width: AppSpacing.xxs),
                          if (item.isNew == 1) const _NewTag(),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              const _ArrowButton(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon({required this.item});

  final AppItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppElevation.card,
      ),
      child: FadeInImageBox(
        url: item.icon,
        width: 58,
        height: 58,
        radius: AppRadii.card,
        fallback: _IconFallback(name: item.name),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Center(
        child: Text(
          name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
          style: prism.AppTextStyle.title2
              .of(context, emphasized: true)
              .copyWith(color: scheme.primary),
        ),
      ),
    );
  }
}

/// 分类标签：中性底 + 分类色圆点，深色主题下也不会读不出字。
class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.label, required this.tint});

  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            label,
            maxLines: 1,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _NewTag extends StatelessWidget {
  const _NewTag();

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
        '新',
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: scheme.onPrimaryContainer),
      ),
    );
  }
}

/// 右侧入口：圆形底 + 细箭头。下载动作在详情页的链接卡上，这里只表达「进去」。
class _ArrowButton extends StatelessWidget {
  const _ArrowButton();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: GlyphIcon(
          Glyphs.chevronForward,
          size: 16,
          color: scheme.primary,
        ),
      ),
    );
  }
}

/// 无卡片的紧凑条目（横向精选栏用）：图标 + 名称 + 一行元信息。
class StoreAppTile extends StatelessWidget {
  const StoreAppTile({
    super.key,
    required this.item,
    this.onPressed,
    this.heroScope,
    this.width = 156,
  });

  final AppItem item;
  final VoidCallback? onPressed;

  /// 精选栏和主列表会同时挂同一个 app，tag 必须按来源分开。
  final String? heroScope;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = appMetaLine(item);
    return SizedBox(
      width: width,
      child: design.AppCard(
        padding: const EdgeInsets.all(AppSpacing.sm),
        onTap: onPressed,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppHero(
              scope: heroScope ?? '',
              appId: item.id,
              enabled: heroScope != null,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  boxShadow: AppElevation.card,
                ),
                child: FadeInImageBox(
                  url: item.icon,
                  width: 52,
                  height: 52,
                  radius: AppRadii.card,
                  fallback: _IconFallback(name: item.name),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
