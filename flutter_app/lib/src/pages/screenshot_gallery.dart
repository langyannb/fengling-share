import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/motion/fade_in_image_box.dart';
import '../design/tokens.dart';
import '../theme/glass.dart';
import 'page_bar.dart';

/// 截图与全屏大图共用的 Hero tag；index 保证同一页多张不撞 tag。
String screenshotHeroTag(String scope, int index) => 'screenshot/$scope/$index';

/// 详情页的截图横排：每张按 16:9、约 78% 内容宽，滑到下一张只露一条边。
class ScreenshotStrip extends StatelessWidget {
  const ScreenshotStrip({
    super.key,
    required this.urls,
    required this.scope,
    required this.appName,
  });

  final List<String> urls;

  /// Hero tag 的命名空间：同一 app 的截图在同一页里唯一即可。
  final String scope;

  /// 只用于全屏页的无障碍文案。
  final String appName;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth * 0.78;
        final height = width * 9 / 16;
        return SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: urls.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
            itemBuilder: (context, index) => Semantics(
              button: true,
              label: '$appName 截图 ${index + 1}，点按查看大图',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openScreenshotGallery(
                  context,
                  urls: urls,
                  initialIndex: index,
                  scope: scope,
                  appName: appName,
                ),
                child: Hero(
                  tag: screenshotHeroTag(scope, index),
                  createRectTween: (begin, end) =>
                      RectTween(begin: begin, end: end),
                  // 尺寸钉在盒子上：ClipRRect 自己不吃 width/height，
                  // 只靠里面的图会在无界主轴里取错尺寸。
                  // cacheHeight: false —— 源图多是 2.2:1，再按 16:9 高度解码
                  // 会被纵向拉长；只按宽度解码，cover 在 16:9 框里裁两侧。
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: FadeInImageBox(
                      url: urls[index],
                      width: width,
                      height: height,
                      cacheHeight: false,
                      radius: AppRadii.md,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 没有截图时的占位，别在卡片里留一条空白。
class ScreenshotEmpty extends StatelessWidget {
  const ScreenshotEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      height: 96,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlyphIcon(
            Glyphs.eye,
            size: 22,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '还没有截图',
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 全屏看截图：黑底、双指缩放、左右翻、下滑或返回关闭；从缩略图 Hero 放大过去。
void openScreenshotGallery(
  BuildContext context, {
  required List<String> urls,
  required int initialIndex,
  required String scope,
  required String appName,
}) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      // 半透明：下滑时能透出详情页，收回去有落点。
      opaque: false,
      barrierColor: const Color(0x99000000),
      transitionDuration: AppMotion.enter,
      reverseTransitionDuration: AppMotion.exit,
      pageBuilder: (_, _, _) => ScreenshotGallery(
        urls: urls,
        initialIndex: initialIndex,
        scope: scope,
        appName: appName,
      ),
      transitionsBuilder: (context, animation, _, child) {
        if (disableAnimationsOf(context)) return child;
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: AppMotion.fade),
          child: child,
        );
      },
    ),
  );
}

class ScreenshotGallery extends StatefulWidget {
  const ScreenshotGallery({
    super.key,
    required this.urls,
    required this.initialIndex,
    required this.scope,
    required this.appName,
  });

  final List<String> urls;
  final int initialIndex;
  final String scope;
  final String appName;

  @override
  State<ScreenshotGallery> createState() => _ScreenshotGalleryState();
}

class _ScreenshotGalleryState extends State<ScreenshotGallery> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  /// 正在双指放大的那一页：放大时把手势留给平移，不翻页也不关闭。
  bool _zoomed = false;

  /// 用原始指针自己分流：InteractiveViewer 的缩放手势会先赢下舞台，
  /// PageView 的横滑和上下关闭都收不到事件，所以这里按位移方向手动分。
  int _pointers = 0;
  Offset? _start;
  bool _axisLocked = false;
  bool _verticalDrag = false;
  bool _horizontalDrag = false;

  double _drag = 0;
  bool _dragging = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() {
      _index = index;
      _zoomed = false;
      _drag = 0;
    });
  }

  void _onZoomChanged(bool zoomed) {
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers++;
    if (_pointers != 1 || _zoomed) {
      // 第二根手指进来（开始缩放）：放弃正在进行的翻页/关闭。
      _start = null;
      _axisLocked = false;
      _verticalDrag = false;
      _horizontalDrag = false;
      if (_drag > 0 || _dragging) {
        setState(() {
          _dragging = false;
          _drag = 0;
        });
      }
      return;
    }
    _start = event.position;
    _axisLocked = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final start = _start;
    if (_pointers != 1 || _zoomed || start == null) return;
    final delta = event.position - start;
    if (!_axisLocked) {
      if (delta.distance < 12) return;
      _axisLocked = true;
      if (delta.dy.abs() >= delta.dx.abs()) {
        _verticalDrag = true;
        setState(() => _dragging = true);
      } else {
        _horizontalDrag = true;
      }
    }
    if (_verticalDrag) {
      setState(() => _drag = delta.dy.clamp(0.0, 400.0));
    } else if (_horizontalDrag && _pages.hasClients) {
      final position = _pages.position;
      _pages.jumpTo(
        (position.pixels - event.delta.dx).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    if (_pointers > 0) return;
    final wasVertical = _verticalDrag;
    final wasHorizontal = _horizontalDrag;
    final distance = _drag;
    _start = null;
    _axisLocked = false;
    _verticalDrag = false;
    _horizontalDrag = false;
    if (wasVertical) {
      if (shouldDismissOnDrag(distance: distance)) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _dragging = false;
        _drag = 0;
      });
    } else if (wasHorizontal && _pages.hasClients) {
      final page = (_pages.page ?? _index.toDouble()).round().clamp(
        0,
        widget.urls.length - 1,
      );
      _pages.animateToPage(
        page,
        duration: AppMotion.enter,
        curve: AppMotion.fade,
      );
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    if (_pointers > 0) return;
    _start = null;
    _axisLocked = false;
    _verticalDrag = false;
    _horizontalDrag = false;
    if (_dragging || _drag > 0) {
      setState(() {
        _dragging = false;
        _drag = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final faded = (_drag / 320).clamp(0.0, 0.9);
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: AnimatedContainer(
        duration: _dragging ? Duration.zero : AppMotion.exit,
        curve: AppMotion.fade,
        transform: Matrix4.translationValues(0, _drag, 0),
        color: Color.fromRGBO(0, 0, 0, 1 - faded),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: PageView.builder(
                  controller: _pages,
                  // 横滑由上面的 Listener 手动驱动，避免和缩放手势抢舞台。
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.urls.length,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, index) => _ZoomableShot(
                    url: widget.urls[index],
                    tag: screenshotHeroTag(widget.scope, index),
                    active: index == _index,
                    label: '${widget.appName} 截图 ${index + 1}',
                    onZoomChanged: _onZoomChanged,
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
              if (widget.urls.length > 1)
                Positioned(
                  bottom: AppSpacing.md,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: GlassSurface(
                      layer: AppGlassLayer.glass,
                      radius: AppRadii.pill,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xxs,
                      ),
                      child: Text(
                        '${_index + 1} / ${widget.urls.length}',
                        style: prism.AppTextStyle.caption1.of(context),
                      ),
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

/// 下滑关闭的判定：拉得够远才关。拆出来便于单测。
bool shouldDismissOnDrag({required double distance}) => distance > 120;

class _ZoomableShot extends StatefulWidget {
  const _ZoomableShot({
    required this.url,
    required this.tag,
    required this.active,
    required this.label,
    required this.onZoomChanged,
  });

  final String url;
  final String tag;
  final bool active;
  final String label;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableShot> createState() => _ZoomableShotState();
}

class _ZoomableShotState extends State<_ZoomableShot> {
  final _transform = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  @override
  void didUpdateWidget(covariant _ZoomableShot oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 翻到别页时复位，回到这页不会停在放大状态。
    if (!widget.active && _zoomed) _transform.value = Matrix4.identity();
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
    widget.onZoomChanged(zoomed);
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 4,
      // 未放大时禁掉平移，否则它会把下滑关闭的手势吃掉。
      panEnabled: _zoomed,
      child: Hero(
        tag: widget.tag,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        child: FadeInImageBox(
          url: widget.url,
          radius: 0,
          fit: BoxFit.contain,
          fallback: _GalleryPlaceholder(label: widget.label),
        ),
      ),
    );
  }
}

/// 加载失败/空 URL 时也要有内容：黑底上给一句说明。
class _GalleryPlaceholder extends StatelessWidget {
  const _GalleryPlaceholder({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Center(
        child: Text(
          '这张图加载失败',
          style: TextStyle(
            color: const Color(0x99FFFFFF),
            fontSize: 14,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}
