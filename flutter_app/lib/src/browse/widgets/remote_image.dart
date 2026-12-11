import 'package:flutter/widgets.dart';

import '../../design/motion/fade_in_image_box.dart';
import '../../theme/tokens.dart';

/// 全项目唯一的网络图片入口：图标与截图都从这里出，逐页写 Image.network
/// 会各自复制一份加载/失败/占位逻辑，而且没有磁盘缓存。
///
/// 具体淡入/占位在 [FadeInImageBox]；这里保留旧名字，其它页面不用改。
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
  Widget build(BuildContext context) => FadeInImageBox(
    url: url,
    width: width,
    height: height,
    radius: radius,
    fit: fit,
    fallback: fallback,
  );
}
