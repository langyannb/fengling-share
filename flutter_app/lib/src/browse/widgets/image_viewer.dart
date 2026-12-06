import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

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
              child: prism.IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  CupertinoIcons.xmark_circle_fill,
                  color: Color(0xCCFFFFFF),
                  size: 30,
                ),
                tooltip: '关闭',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
