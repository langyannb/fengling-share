import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/nav/predictive_back.dart';

/// 帧证：把手势跟手、松手（commit）、取消回弹、普通返回各渲染 6 帧
/// （0/60/…/300ms），写到 build/frames/，CI 作为 artifact 上传。
///
/// 用的是真的 [prism.CardPageRoute] 和真的 [PredictiveBackScope]，只有页面
/// 内容是色块；测试环境没有 Android 13+ 的系统手势，所以走
/// `flutter/backgesture` 通道，和真机事件同一条路。

const _captureKey = Key('capture');
const _frameSize = Size(360, 780);
const _frameDir = 'build/frames';

Future<void> _backGesture(
  String method, {
  double progress = 0,
  int edge = 0,
  bool touch = true,
}) async {
  final arguments = switch (method) {
    'startBackGesture' || 'updateBackGestureProgress' => <String, Object?>{
      'progress': progress,
      'swipeEdge': edge,
      'touchOffset': touch ? <double>[2, 300] : null,
    },
    _ => null,
  };
  final data = SystemChannels.backGesture.codec.encodeMethodCall(
    MethodCall(method, arguments),
  );
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(SystemChannels.backGesture.name, data, (_) {});
}

Widget _app(GlobalKey<NavigatorState> navKey, ScrollController source) =>
    WidgetsApp(
      color: const Color(0xFFEEEEEE),
      navigatorKey: navKey,
      pageRouteBuilder: <T>(settings, builder) =>
          prism.CardPageRoute<T>(settings: settings, builder: builder),
      home: _Page(
        color: const Color(0xFF2E7D32),
        row: const Color(0xFFA5D6A7),
        title: '上一页',
        scroll: source,
      ),
      builder: (context, child) => prism.Theme(
        data: prism.ThemeData(brightness: Brightness.light),
        child: RepaintBoundary(
          key: _captureKey,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );

Future<prism.CardPageRoute<void>> _pushTop(
  WidgetTester tester,
  GlobalKey<NavigatorState> navKey,
) async {
  final route = prism.CardPageRoute<void>(
    builder: (_) => const PredictiveBackScope(
      child: _Page(
        color: Color(0xFF1565C0),
        row: Color(0xFF90CAF9),
        title: '当前页',
      ),
    ),
  );
  navKey.currentState!.push(route);
  await tester.pumpAndSettle();
  return route;
}

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  final file = File('$_frameDir/$name.png')..parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!);
}

void _prepare(WidgetTester tester) {
  tester.view.physicalSize = _frameSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// 一帧一帧地推时钟，收下每一帧的路由动画值。
Future<List<double>> _record(
  WidgetTester tester, {
  required prism.CardPageRoute<void> route,
  required String prefix,
}) async {
  final values = <double>[];
  for (var i = 0; i < 6; i++) {
    final t = (i * 60).toString().padLeft(3, '0');
    values.add(route.animation!.value);
    await _shot(tester, '$prefix-$t');
    if (i < 5) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
  return values;
}

void main() {
  testWidgets('预测返回：跟手 6 帧 + 普通返回 6 帧', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    final source = ScrollController();
    addTearDown(source.dispose);
    await tester.pumpWidget(_app(navKey, source));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final scrolled = source.offset;
    expect(scrolled, greaterThan(0));

    final route = await _pushTop(tester, navKey);

    // 手指从左边沿往右划：0 → 5/6 屏，每 60ms 一帧。
    await _backGesture('startBackGesture');
    await tester.pump();
    final follow = <double>[];
    for (var i = 0; i < 6; i++) {
      follow.add(route.animation!.value);
      await _shot(tester, 'follow-${(i * 60).toString().padLeft(3, '0')}');
      if (i == 5) break;
      await _backGesture('updateBackGestureProgress', progress: (i + 1) / 6);
      await tester.pump(const Duration(milliseconds: 60));
    }
    for (var i = 0; i < follow.length; i++) {
      expect(follow[i], closeTo(1 - i / 6, 1e-6), reason: '第 $i 帧要 1:1 跟手指');
    }

    // 收手取消，让页面回到原位，换成普通返回再抓一组。
    await _backGesture('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1);

    navKey.currentState!.pop();
    await tester.pump();
    final normal = await _record(tester, route: route, prefix: 'normal');
    await tester.pumpAndSettle();

    for (var i = 1; i < normal.length; i++) {
      expect(normal[i], lessThanOrEqualTo(normal[i - 1]), reason: '普通返回不能回弹');
    }
    // 第一帧在 pump 之后，时钟已经走了约一帧（~17ms），不要求正好 1。
    expect(normal.first, greaterThan(0.8));
    expect(normal.last, lessThan(0.2), reason: '300ms 时应该基本退完');
    expect(source.offset, closeTo(scrolled, 0.5), reason: '来源页滚动位置不变');

    File('$_frameDir/trace-follow-normal.txt').writeAsStringSync(
      'follow ${follow.map((v) => v.toStringAsFixed(3)).join(' ')}\n'
      'normal ${normal.map((v) => v.toStringAsFixed(3)).join(' ')}\n',
    );
  });

  testWidgets('预测返回：松手 6 帧 + 取消回弹 6 帧', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    final source = ScrollController();
    addTearDown(source.dispose);
    await tester.pumpWidget(_app(navKey, source));
    await tester.pumpAndSettle();

    // 先抓松手（commit）：拖到一半再抬手。
    final route = await _pushTop(tester, navKey);
    await _backGesture('startBackGesture');
    await _backGesture('updateBackGestureProgress', progress: 0.5);
    await tester.pump();
    expect(route.animation!.value, closeTo(0.5, 1e-6));

    await _backGesture('commitBackGesture');
    await tester.pump();
    final commit = await _record(tester, route: route, prefix: 'commit');
    await tester.pumpAndSettle();
    expect(find.text('当前页'), findsNothing, reason: '松手只退一层');

    for (var i = 1; i < commit.length; i++) {
      expect(commit[i], lessThanOrEqualTo(commit[i - 1]), reason: '松手后不能往回跳');
    }
    expect(commit.first, inInclusiveRange(0.35, 0.5));
    expect(commit.last, lessThan(0.1));

    // 再抓取消：同样拖到一半，松手不退出。
    final again = await _pushTop(tester, navKey);
    await _backGesture('startBackGesture');
    await _backGesture('updateBackGestureProgress', progress: 0.5);
    await tester.pump();
    await _backGesture('cancelBackGesture');
    await tester.pump();
    final cancel = await _record(tester, route: again, prefix: 'cancel');
    // ignore: avoid_print
    print('CANCEL VALUES $cancel');
    await tester.pumpAndSettle();

    for (var i = 1; i < cancel.length; i++) {
      expect(cancel[i], greaterThanOrEqualTo(cancel[i - 1]), reason: '取消只能回位');
    }
    expect(cancel.first, inInclusiveRange(0.5, 0.6));
    expect(cancel.last, greaterThan(0.99), reason: '取消要回到原位');
    expect(find.text('当前页'), findsOneWidget, reason: '取消不退页');
    // 弹簧回位：第一段位移明显大于最后一段位移（匀速收尾会近似相等）。
    final first = cancel[1] - cancel[0];
    final last = cancel[5] - cancel[4];
    expect(first, greaterThan(last + 0.02), reason: '取消要减速回位，不能匀速急停');

    File('$_frameDir/trace-commit-cancel.txt').writeAsStringSync(
      'commit ${commit.map((v) => v.toStringAsFixed(3)).join(' ')}\n'
      'cancel ${cancel.map((v) => v.toStringAsFixed(3)).join(' ')}\n',
    );
  });

  testWidgets('右沿手势不做反向预览，松手按普通返回退出', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    final source = ScrollController();
    addTearDown(source.dispose);
    await tester.pumpWidget(_app(navKey, source));
    await tester.pumpAndSettle();
    final route = await _pushTop(tester, navKey);

    await _backGesture('startBackGesture', edge: 1);
    await _backGesture('updateBackGestureProgress', progress: 0.6, edge: 1);
    await tester.pump();
    expect(route.animation!.value, 1, reason: '转场只认一个方向，右沿不能反着跟手');

    await _backGesture('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('当前页'), findsNothing, reason: '松手仍然正常退出');
  });
}

class _Page extends StatelessWidget {
  const _Page({
    required this.color,
    required this.row,
    required this.title,
    this.scroll,
  });

  final Color color;
  final Color row;
  final String title;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: Column(
      children: [
        Container(
          height: 64,
          color: const Color(0x33000000),
          alignment: Alignment.center,
          child: Text(title, style: const TextStyle(fontSize: 20)),
        ),
        Expanded(
          child: ListView.builder(
            controller: scroll,
            itemCount: 24,
            itemBuilder: (context, index) => Container(
              height: 56,
              margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              color: row,
              child: Text('$title 第 $index 行'),
            ),
          ),
        ),
      ],
    ),
  );
}
