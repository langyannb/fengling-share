import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/tapdbg.dart';

/// 滚动中给卡片用的信号：列表滚动时玻璃退化为纯色，停手 160ms 后恢复。
///
/// 只包一层 [ScrollGlassWatcher]，组件通过 [scrollingOf] 读，不各自监听滚动。
class ScrollGlassScope extends InheritedWidget {
  const ScrollGlassScope({
    super.key,
    required this.scrolling,
    required super.child,
  });

  final bool scrolling;

  static bool scrollingOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ScrollGlassScope>()
          ?.scrolling ??
      false;

  @override
  bool updateShouldNotify(ScrollGlassScope oldWidget) =>
      scrolling != oldWidget.scrolling;
}

/// 放一个滚动视图外面；自己不作画，只把「正在滚」传给下面的卡片。
class ScrollGlassWatcher extends StatefulWidget {
  const ScrollGlassWatcher({super.key, required this.child});

  final Widget child;

  /// 停手后多久恢复玻璃。太短会在惯性滚动里反复切换，太长退场拖影。
  static const Duration idle = Duration(milliseconds: 160);

  @override
  State<ScrollGlassWatcher> createState() => _ScrollGlassWatcherState();
}

class _ScrollGlassWatcherState extends State<ScrollGlassWatcher> {
  bool _scrolling = false;
  Timer? _idle;

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  bool _handle(ScrollNotification notification) {
    tapdbg('SG notif ${notification.runtimeType} depth=${notification.depth}');
    if (notification is ScrollEndNotification) {
      _scheduleIdle();
      return false;
    }
    if (!_scrolling) {
      tapdbg('SG scrolling=true');
      setState(() => _scrolling = true);
    }
    _scheduleIdle();
    return false;
  }

  void _scheduleIdle() {
    _idle?.cancel();
    _idle = Timer(ScrollGlassWatcher.idle, () {
      if (mounted) {
        tapdbg('SG scrolling=false');
        setState(() => _scrolling = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handle,
      child: ScrollGlassScope(scrolling: _scrolling, child: widget.child),
    );
  }
}
