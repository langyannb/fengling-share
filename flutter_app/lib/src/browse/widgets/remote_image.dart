import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 全项目唯一的网络图片入口：图标与截图都从这里出，逐页写 Image.network
/// 会各自复制一份加载/失败/占位逻辑，而且没有磁盘缓存。
class RemoteImage extends StatelessWidget {
  const RemoteImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.radius = AppRadii.sm,
    this.fit = BoxFit.cover,
    this.fallback,
  });

  final String url;
  final double? width;
  final double? height;
  final double radius;
  final BoxFit fit;

  /// 没有图 / 加载失败时画什么；不传就画一块带图标的中性占位。
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final placeholder = fallback ?? _Placeholder(width: width, height: height);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? placeholder
          : CachedNetworkImage(
              imageUrl: url,
              width: width,
              height: height,
              fit: fit,
              fadeInDuration: const Duration(milliseconds: 180),
              placeholder: (context, _) => placeholder,
              errorWidget: (context, _, _) => placeholder,
            ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: GlyphIcon(
        Glyphs.eye,
        size: 20,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );
  }
}
