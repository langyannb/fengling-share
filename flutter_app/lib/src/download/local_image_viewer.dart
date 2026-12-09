import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../pages/page_bar.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';

/// 下载中心的全屏看图：黑底、双指缩放、左右翻同一批已下载的图片。
///
/// 与聊天页的 `FullScreenImage` 分开：那边是网络地址，这里是应用私有目录里
/// 的本地文件，走 `Image.file` 不做网络缓存。
class LocalImageViewer extends StatefulWidget {
  const LocalImageViewer({
    super.key,
    required this.paths,
    this.initialIndex = 0,
  }) : assert(paths.length > 0, '至少给一张图片');

  final List<String> paths;
  final int initialIndex;

  static Future<void> open(
    BuildContext context, {
    required List<String> paths,
    required int index,
  }) {
    final start = index.clamp(0, paths.length - 1).toInt();
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (_, _, _) =>
            LocalImageViewer(paths: paths, initialIndex: start),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<LocalImageViewer> createState() => _LocalImageViewerState();
}

class _LocalImageViewerState extends State<LocalImageViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.paths.length;
    return Container(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: PageView.builder(
                controller: _pages,
                itemCount: total,
                onPageChanged: (index) => setState(() => _index = index),
                itemBuilder: (context, index) => InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4,
                  child: SizedBox.expand(
                    child: Image.file(
                      File(widget.paths[index]),
                      fit: BoxFit.contain,
                      errorBuilder: (context, _, _) => const Center(
                        child: Icon(
                          CupertinoIcons.exclamationmark_triangle,
                          color: Color(0xCCFFFFFF),
                        ),
                      ),
                    ),
                  ),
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
            if (total > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: AppSpacing.md,
                child: Center(
                  child: GlassSurface(
                    layer: AppGlassLayer.glass,
                    radius: AppRadii.pill,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    child: Text(
                      '${_index + 1} / $total',
                      style: prism.AppTextStyle.caption1.of(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
