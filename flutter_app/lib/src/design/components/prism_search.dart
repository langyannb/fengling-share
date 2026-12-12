import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart' show SpringDescription;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../pages/page_bar.dart';
import '../../theme/glass.dart';

/// FlClash 的 docked search（`lib/ui/scaffold/scaffold.dart` `_buildDockedSearch`）：
/// 一个 `GooSurface`（`LiquidGlassStyle.pill`）里放输入胶囊；聚焦或有内容时，
/// 取消键从输入框末端长出来，输入框把这段宽度让出去。
///
/// 弹簧、时长、透明度曲线全部照抄 FlClash `scaffold_search.dart`：
/// `_searchSpring` 390/0.75、450ms、`_shownAt(t) = ((t-0.5)/0.4).clamp(0,1)`、
/// 末端间距 12。按压缩放交给 prism 的 [prism.ElasticPress]，不再自己写
/// 聚焦放大 + 主色描边（FlClash 的 SearchField 只在键盘/遥控聚焦时画 focus ring）。
class PrismSearchField extends StatefulWidget {
  const PrismSearchField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hintText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  @override
  State<PrismSearchField> createState() => _PrismSearchFieldState();
}

class _PrismSearchFieldState extends State<PrismSearchField> {
  static const _height = prism.TonalButtonSize.bar.button;
  static const _gap = 12.0;
  static const _settle = Duration(milliseconds: 450);
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 390,
    ratio: 0.75,
  );
  static final _curve = prism.SpringCurve(_spring, seconds: 0.45);

  FocusNode? _ownedFocus;

  FocusNode get _focus =>
      widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void dispose() {
    _ownedFocus?.dispose();
    super.dispose();
  }

  /// 取消：清空并收起键盘，和 FlClash `_handleCancelDockedSearch` 一样。
  void _cancel() {
    widget.controller.clear();
    widget.onChanged?.call('');
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final mode = GlassModeScope.modeOf(context);
    final shader = mode == GlassMode.shader;
    final fallback = mode == GlassMode.fallback;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final surface = prism.GooSurface(
      glass: shader ? prism.LiquidGlassStyle.pill(scheme) : null,
      // 无 shader 时和 GlassSurface 的 frosted 一样给半透明面色，模糊才看得见。
      color: fallback
          ? prism.SurfaceLevel.card.colorOf(scheme).withValues(alpha: .8)
          : prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
      child: ListenableBuilder(
        listenable: Listenable.merge([_focus, widget.controller]),
        builder: (context, _) {
          final active =
              _focus.hasFocus || widget.controller.text.isNotEmpty;
          return TweenAnimationBuilder<double>(
            // begin 0：进搜索页（autofocus）时取消键从输入框末端长出来。
            tween: Tween<double>(begin: 0.0, end: active ? 1.0 : 0.0),
            duration: context.motionDuration(_settle),
            curve: _curve,
            builder: (context, t, _) {
              final grown = math.max(t, 0.0);
              return SizedBox(
                height: _height,
                width: double.infinity,
                child: Stack(
                  children: [
                    PositionedDirectional(
                      top: 0,
                      bottom: 0,
                      start: 0,
                      end: (_height + _gap) * grown,
                      child: prism.ElasticPress(
                        child: prism.GooPane(
                          child: prism.SearchField(
                            height: _height,
                            controller: widget.controller,
                            focusNode: _focus,
                            autofocus: widget.autofocus,
                            hintText: widget.hintText,
                            onChanged: widget.onChanged,
                            onSubmitted: widget.onSubmitted,
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      width: _height,
                      height: _height,
                      child: ExcludeFocus(
                        excluding: !active,
                        child: IgnorePointer(
                          ignoring: !active,
                          child: Transform(
                            alignment: AlignmentDirectional.centerStart,
                            transform: Matrix4.translationValues(
                              (rtl ? -1 : 1) * _height / 2 * (1 - t),
                              0,
                              0,
                            )..scaleByDouble(grown, grown, 1, 1),
                            child: Opacity(
                              opacity: ((t - 0.5) / 0.4).clamp(0.0, 1.0),
                              child: TextFieldTapRegion(
                                child: prism.TonalButtonTheme(
                                  size: prism.TonalButtonSize.bar,
                                  child: prism.ElasticPress(
                                    child: prism.AppBarActionButton(
                                      data: prism.IconButtonData(
                                        glyph: Glyphs.close,
                                        tooltip: '取消',
                                        onPressed: _cancel,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
    if (!fallback) return surface;
    return ClipRRect(
      borderRadius: BorderRadius.circular(_height / 2),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
        child: surface,
      ),
    );
  }
}

/// 搜索页骨架：左上角圆形返回 + 栏里就是搜索框（iOS 那种），下面是结果。
///
/// 全局搜索、群成员、聊天记录都用它，不再各写一份「标题栏 + 正文里塞搜索框」。
class PrismSearchScaffold extends StatelessWidget {
  const PrismSearchScaffold({
    super.key,
    required this.controller,
    required this.body,
    this.focusNode,
    this.hintText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.actions = const [],
  });

  final TextEditingController controller;
  final Widget body;
  final FocusNode? focusNode;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        leading: PageBar.circleBack(context),
        titleWidget: PrismSearchField(
          controller: controller,
          focusNode: focusNode,
          hintText: hintText,
          autofocus: autofocus,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        actions: actions,
      ),
      body: PageBody(child: body),
    );
  }
}
