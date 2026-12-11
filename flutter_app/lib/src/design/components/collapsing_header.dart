import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 折叠头图：滚动时收起，图片有轻度视差，标题/徽标渐隐。
///
/// 作为 sliver 用：`CustomScrollView(slivers: [CollapsingHeader(...)])`。
/// 视差只改 transform，内容只改 opacity，不逐帧读 MediaQuery、不重排列表。
class CollapsingHeader extends StatelessWidget {
  const CollapsingHeader({
    super.key,
    required this.image,
    required this.title,
    this.subtitle,
    this.badge,
    this.icon,
    this.leading,
    this.height = defaultHeight,
  });

  /// 头图展开高度；详情页用它算「内容不够长时要补多少底部空白」。
  static const double defaultHeight = 240;

  /// 铺满头图的背景（可以是渐变 + 大图标）。
  final Widget image;
  final String title;
  final String? subtitle;
  final String? badge;

  /// 标题左侧的图标（详情页的 app 图标 / Hero 落点）。
  final Widget? icon;

  /// 浮在图上的返回按钮等。
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: false,
      delegate: _CollapsingHeaderDelegate(
        image: image,
        title: title,
        subtitle: subtitle,
        badge: badge,
        icon: icon,
        leading: leading,
        maxExtent: height,
      ),
    );
  }
}

class _CollapsingHeaderDelegate extends SliverPersistentHeaderDelegate {
  _CollapsingHeaderDelegate({
    required this.image,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.icon,
    required this.leading,
    required this.maxExtent,
  });

  final Widget image;
  final String title;
  final String? subtitle;
  final String? badge;
  final Widget? icon;
  final Widget? leading;

  @override
  final double maxExtent;

  @override
  double get minExtent => 0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final progress = (shrinkOffset / maxExtent).clamp(0.0, 1.0).toDouble();
    final remaining = (1 - progress * 1.35).clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        bottom: Radius.circular(AppRadii.sheet),
      ),
      child: SizedBox(
        height: maxExtent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(0, -shrinkOffset * 0.35),
              child: image,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xB3000000)],
                  stops: [0.45, 1],
                ),
              ),
            ),
            if (leading != null)
              Positioned(
                left: AppSpacing.sm,
                top: AppSpacing.xs,
                child: leading!,
              ),
            Positioned(
              left: AppSpacing.page,
              right: AppSpacing.page,
              bottom: AppSpacing.md,
              child: Opacity(
                opacity: remaining,
                child: Transform.translate(
                  offset: Offset(0, AppSpacing.sm * progress),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (icon != null) ...[
                        icon!,
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: prism.AppTextStyle.title2
                                        .of(context, emphasized: true)
                                        .copyWith(
                                          color: const Color(0xFFFFFFFF),
                                        ),
                                  ),
                                ),
                                if (badge != null)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: AppSpacing.xs,
                                    ),
                                    child: _Badge(label: badge!),
                                  ),
                              ],
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: AppSpacing.xxs),
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: prism.AppTextStyle.footnote
                                    .of(context)
                                    .copyWith(
                                      color: const Color(0xFFFFFFFF)
                                          .withValues(alpha: 0.82),
                                    ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_CollapsingHeaderDelegate oldDelegate) => true;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: const Color(0xFFFFFFFF).withValues(alpha: 0.3),
        ),
      ),
      child: Text(
        label,
        style: prism.AppTextStyle.caption1
            .of(context, emphasized: true)
            .copyWith(color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}
