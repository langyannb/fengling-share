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

class _ScreenshotGalleryState extends State<ScreenshotGallery>
    with SingleTickerProviderStateMixin {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  /// 每页一个变换控制器。放在父级是因为「返回先复位缩放」要由父级发起，
  /// 而子页的缩放状态原先只在自己手里，返回键拿不到。
  final Map<int, TransformationController> _transforms = {};

  /// 当前页放大中：翻页关掉，横向拖动留给平移；返回先复位。
  bool _zoomed = false;

  /// 复位动画进行中：这期间不接第二次返回，免得边复位边退出。
  bool _resetting = false;
  AnimationController? _resetAnimation;

  /// 下滑关闭：原始指针自己分流。InteractiveViewer 的缩放手势会先赢下舞台，
  /// 纵向拖动到不了 PageView，所以关闭由这里接管。
  int _pointers = 0;
  Offset? _start;
  bool _axisLocked = false;
  bool _verticalDrag = false;

  /// 横向翻页也由原始指针驱动。PageView 的拖动识别器抢不过 InteractiveViewer
  /// 的缩放手势（后者在树里更深，先接受指针），交给它就会出现「怎么滑都不换图」。
  bool _horizontalDrag = false;

  /// 松手时的横向速度，用来判断「甩一下」而不是只看拖了多远。
  double _velocityX = 0;
  Offset _lastPosition = Offset.zero;
  Duration _lastStamp = Duration.zero;

  double _drag = 0;
  bool _dragging = false;

  @override
  void dispose() {
    _resetAnimation?.dispose();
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

  /// 缩放跨过 1.0 才重建：翻页物理与手势归属都看它。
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
      _drag = 0;
    });
    // 翻走的那页复位，翻回来不会停在放大状态。
    for (final entry in _transforms.entries) {
      if (entry.key != index) entry.value.value = Matrix4.identity();
    }
  }

  /// 复位当前页的缩放。变换里只有等比缩放与平移，直接按这两项插值，
  /// 不用矩阵分解，也不会在复位途中把画面扭一下。
  void _resetZoom({bool animate = true}) {
    final controller = _transforms[_index];
    if (controller == null) return;
    final current = controller.value;
    final scale = current.getMaxScaleOnAxis();
    if (scale <= 1.01) return;
    _resetAnimation?.dispose();
    _resetAnimation = null;
    _resetting = false;
    if (!animate || disableAnimationsOf(context)) {
      controller.value = Matrix4.identity();
      return;
    }
    final translation = current.getTranslation();
    final animation = AnimationController(vsync: this, duration: AppMotion.exit);
    _resetAnimation = animation;
    _resetting = true;
    void tick() {
      final t = animation.value;
      controller.value = Matrix4.identity()
        ..translate(translation.x * (1 - t), translation.y * (1 - t))
        ..scale(scale + (1 - scale) * t);
    }

    animation.addListener(tick);
    animation.forward().whenComplete(() {
      animation.removeListener(tick);
      animation.dispose();
      if (!mounted || _resetAnimation != animation) return;
      _resetAnimation = null;
      controller.value = Matrix4.identity();
      setState(() => _resetting = false);
    });
  }

  /// 双击：放大时复位；没放大时以触点为中心放大一档（2.5 倍）。
  void _toggleZoomAt(Offset position) {
    final controller = _transforms[_index];
    if (controller == null) return;
    if (controller.value.getMaxScaleOnAxis() > 1.01) {
      _resetZoom();
      return;
    }
    const scale = 2.5;
    // 触点保持不动：t = p(1 - s)。p 在视口内，t 就落在 InteractiveViewer
    // 允许的平移范围内，不会露出黑边。
    controller.value = Matrix4.identity()
      ..translate(-position.dx * (scale - 1), -position.dy * (scale - 1))
      ..scale(scale);
  }

  /// 返回：放大时先复位（再按一次才退出），否则直接关回详情页。
  void _handleBack() {
    if (_resetting) return;
    if (_zoomed) {
      _resetZoom();
      return;
    }
    Navigator.of(context).pop();
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers++;
    if (_pointers != 1 || _zoomed) {
      // 第二根手指进来（开始缩放）：放弃正在进行的关闭/翻页。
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
    _lastPosition = event.position;
    _lastStamp = event.timeStamp;
    _velocityX = 0;
    _axisLocked = false;
    _verticalDrag = false;
    _horizontalDrag = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final start = _start;
    if (_pointers != 1 || _zoomed || start == null) return;
    final delta = event.position - start;
    if (!_axisLocked) {
      if (delta.distance < 12) return;
      _axisLocked = true;
      _verticalDrag = delta.dy.abs() >= delta.dx.abs();
      _horizontalDrag = !_verticalDrag;
      if (_verticalDrag) setState(() => _dragging = true);
    }
    if (_verticalDrag) {
      setState(() => _drag = delta.dy.clamp(0.0, 400.0));
      return;
    }
    if (!_horizontalDrag) return;
    final elapsed = (event.timeStamp - _lastStamp).inMicroseconds;
    if (elapsed > 0) {
      _velocityX = (event.position.dx - _lastPosition.dx) * 1e6 / elapsed;
    }
    _lastPosition = event.position;
    _lastStamp = event.timeStamp;
    if (!_pages.hasClients) return;
    final position = _pages.position;
    _pages.jumpTo(
      (position.pixels - event.delta.dx).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    if (_pointers > 0) return;
    final wasVertical = _verticalDrag;
    final wasHorizontal = _horizontalDrag;
    final distance = _drag;
    final velocity = _velocityX;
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
      return;
    }
    if (!wasHorizontal || !_pages.hasClients) return;
    final page = _pages.page ?? _index.toDouble();
    // 先看甩的速度：快速横甩不看距离，直接翻一页；慢慢拖就看拖过了多少。
    var target = page.round();
    if (velocity < -400) {
      target = page.floor() + 1;
    } else if (velocity > 400) {
      target = page.ceil() - 1;
    }
    _pages.animateToPage(
      target.clamp(0, widget.urls.length - 1).toInt(),
      duration: AppMotion.enter,
      curve: AppMotion.fade,
    );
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
    return PopScope(
      // 返回先问本页：放大时复位缩放，没放大才关掉回详情页。
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Listener(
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
                    // 横滑由上面的 Listener 驱动：PageView 自己的拖动识别器抢不过
                    // InteractiveViewer 的缩放手势，交给它就滑不动。
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.urls.length,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, index) => _ZoomableShot(
                      url: widget.urls[index],
                      tag: screenshotHeroTag(widget.scope, index),
                      controller: _transformOf(index),
                      zoomed: _zoomed && index == _index,
                      // 双击：放大时复位，没放大时以触点放大一档。
                      onDoubleTapAt: index == _index ? _toggleZoomAt : null,
                      label: '${widget.appName} 截图 ${index + 1}',
                    ),
                  ),
                ),
                Positioned(
                  top: AppSpacing.xs,
                  left: AppSpacing.xs,
                  right: AppSpacing.xs,
                  child: Row(
                    children: [
                      // 浮在照片上的工具：玻璃圆片，和返回键同一个画法。
                      PageBar.action(
                        context,
                        glyph: Glyphs.backFor(prism.Theme.of(context).platform),
                        tooltip: '返回',
                        onPressed: _handleBack,
                      ),
                      const Spacer(),
                      if (widget.urls.length > 1)
                        GlassSurface(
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
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 下滑关闭的判定：拉得够远才关。拆出来便于单测。
bool shouldDismissOnDrag({required double distance}) => distance > 120;

/// 一页可缩放的照片：变换控制器由父级持有，缩放状态也在父级，
/// 这样返回键才能先复位再退出。
class _ZoomableShot extends StatefulWidget {
  const _ZoomableShot({
    required this.url,
    required this.tag,
    required this.controller,
    required this.zoomed,
    required this.label,
    this.onDoubleTapAt,
  });

  final String url;
  final String tag;
  final TransformationController controller;

  /// 当前页是否放大：只有放大时才接平移，否则横向手势交给 PageView。
  final bool zoomed;
  final String label;

  /// 双击位置（相对图片），用来决定放大时以哪里为中心。
  final ValueChanged<Offset>? onDoubleTapAt;

  @override
  State<_ZoomableShot> createState() => _ZoomableShotState();
}

class _ZoomableShotState extends State<_ZoomableShot> {
  /// 双击的按下位置：`onDoubleTap` 本身不带坐标。
  Offset? _tapPosition;

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: widget.controller,
      minScale: 1,
      maxScale: 4,
      // 未放大时禁掉平移，否则它会把横向翻页的手势吃掉。
      panEnabled: widget.zoomed,
      child: GestureDetector(
        onDoubleTapDown: widget.onDoubleTapAt == null
            ? null
            : (details) => _tapPosition = details.localPosition,
        onDoubleTap: () {
          final position = _tapPosition;
          if (position == null) return;
          widget.onDoubleTapAt?.call(position);
        },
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
