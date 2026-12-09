import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;

import '../../pages/page_bar.dart';
import '../../theme/tokens.dart';
import 'remote_image.dart';

/// 全屏图片：黑底、可缩放、右上角关闭。聊天页与群相册共用。
class FullScreenImage extends StatelessWidget {
  const FullScreenImage({super.key, required this.url});

  final String url;

  /// 淡入推入，不依赖页面路由的转场。
  static void open(BuildContext context, String url) {
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (context, _, _) => FullScreenImage(url: url),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: SizedBox.expand(
                  child: RemoteImage(url: url, fit: BoxFit.contain, radius: 0),
                ),
              ),
            ),
            Positioned(
              top: AppSpacing.xs,
              right: AppSpacing.xs,
              // 浮在照片上的工具：玻璃圆片，和返回键同一个画法。
              child: PageBar.glassCircle(
                context,
                glyph: Glyphs.close,
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
