import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;

import '../../pages/page_bar.dart';
import '../../theme/tokens.dart';
import 'remote_image.dart';

/// 全屏图片：黑底、可缩放、右上角关闭。聊天页与群相册共用。
class FullScreenImage extends StatefulWidget {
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
  State<FullScreenImage> createState() => _FullScreenImageState();
}

class _FullScreenImageState extends State<FullScreenImage> {
  final TransformationController _transform = TransformationController();

  /// 放大中：返回先复位缩放，再按一次才关。
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransform);
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  /// 返回：放大时先复位，没放大才关掉。
  void _handleBack() {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Container(
        color: const Color(0xFF000000),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: 0.8,
                  maxScale: 4,
                  child: SizedBox.expand(
                    child: RemoteImage(
                      url: widget.url,
                      fit: BoxFit.contain,
                      radius: 0,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: AppSpacing.xs,
                right: AppSpacing.xs,
                // 浮在照片上的工具：玻璃圆片，和返回键同一个画法。
                child: PageBar.action(
                  context,
                  glyph: Glyphs.close,
                  tooltip: '关闭',
                  onPressed: _handleBack,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
