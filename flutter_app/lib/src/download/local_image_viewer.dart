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

  /// 每页一个变换控制器：父级要能在返回时先复位缩放，再退出。
  final Map<int, TransformationController> _transforms = {};

  /// 当前页放大中：翻页关掉，横向拖动留给平移；返回先复位。
  bool _zoomed = false;

  @override
  void dispose() {
    for (final controller in _transforms.values) {
      controller.dispose();
    }
    _pages.dispose();
    super.dispose();
  }

  TransformationController _transformOf(int index) => _transforms.putIfAbsent(
    index,
    () => TransformationController()..addListener(() => _onTransform(index)),
  );

  void _onTransform(int index) {
    if (!mounted || index != _index) return;
    final zoomed = _transforms[index]!.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  void _onPageChanged(int index) {
    setState(() {
      _index = index;
      _zoomed = false;
    });
    // 翻走的那页复位，翻回来不会停在放大状态。
    for (final entry in _transforms.entries) {
      if (entry.key != index) entry.value.value = Matrix4.identity();
    }
  }

  /// 返回：放大时先复位（再按一次才退出），否则直接关。
  void _handleBack() {
    if (_zoomed) {
      _transforms[_index]?.value = Matrix4.identity();
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.paths.length;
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
                child: PageView.builder(
                  controller: _pages,
                  // 放大时关掉翻页：横向拖动留给平移，否则放大状态下会翻走。
                  physics: _zoomed
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  itemCount: total,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, index) => InteractiveViewer(
                    transformationController: _transformOf(index),
                    minScale: 1,
                    maxScale: 4,
                    // 未放大时禁掉平移，否则它会把横向翻页的手势吃掉。
                    panEnabled: _zoomed && index == _index,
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
                left: AppSpacing.xs,
                child: PageBar.action(
                  context,
                  glyph: Glyphs.backFor(prism.Theme.of(context).platform),
                  tooltip: '返回',
                  onPressed: _handleBack,
                ),
              ),
              if (total > 1)
                Positioned(
                  top: AppSpacing.xs,
                  right: AppSpacing.xs,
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
            ],
          ),
        ),
      ),
    );
  }
}
