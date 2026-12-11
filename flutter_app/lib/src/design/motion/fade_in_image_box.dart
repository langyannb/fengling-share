import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../tokens.dart';

/// 网络图淡入：200ms 淡入，占位是纯色块 + 图标，失败也留在占位。
///
/// 占位不用模糊：加载前没有可模糊的图，模糊一张纯色只会每帧多一层光栅。
class FadeInImageBox extends StatelessWidget {
  const FadeInImageBox({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.radius = AppRadii.small,
    this.fit = BoxFit.cover,
    this.cacheHeight = true,
    this.fallback,
  });

  final String url;
  final double? width;
  final double? height;
  final double radius;
  final BoxFit fit;

  /// 同时按高解码会把源图硬缩成 width×height，比例不同就变形；
  /// 需要 cover 裁切的缩略图（详情截图条）传 false，只按宽度等比解码。
  final bool cacheHeight;

  /// 自己指定的失败/空 URL 占位；不传就画带图标的中性块。
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final placeholder =
        fallback ?? _ImagePlaceholder(width: width, height: height);
    // 按显示尺寸解码：图标/封面都是小图，按原图解码既占内存又多吃解码时间，
    // 横向「精选」和长列表里一屏十几张时最明显。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = width == null ? null : (width! * dpr).round();
    final cacheHeightPx = !cacheHeight || height == null
        ? null
        : (height! * dpr).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? placeholder
          : CachedNetworkImage(
              imageUrl: url,
              width: width,
              height: height,
              fit: fit,
              memCacheWidth: cacheWidth,
              memCacheHeight: cacheHeightPx,
              fadeInDuration: const Duration(milliseconds: 200),
              placeholder: (context, _) => placeholder,
              errorWidget: (context, _, _) => placeholder,
            ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({this.width, this.height});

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
