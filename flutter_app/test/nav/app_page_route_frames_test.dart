import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/nav/app_page_route.dart';
import 'package:fengling_share/src/nav/page_motion.dart';
import 'package:fengling_share/src/nav/predictive_back.dart';

/// 转场帧证：横向层级 / 容器变换 / 自下而上各 5 帧（0–320ms），
/// 再加右沿预测返回 4 帧。页面内容是色块 + 列表，转场用的是真的
/// [AppPageRoute] 与真的 prism 上一页。
///
/// 设备 SEA-AL00 没有 screenrecord，连拍只能在测试渲染里抓。

const _captureKey = Key('capture');
const _underKey = Key('under');
const _pageKey = Key('page');
const _middleKey = Key('middle');
const _frameDir = 'build/frames';

Future<void> _backGesture(
  String method, {
  double progress = 0,
  int edge = 0,
}) async {
  final arguments = switch (method) {
    'startBackGesture' || 'updateBackGestureProgress' => <String, Object?>{
      'progress': progress,
      'swipeEdge': edge,
      'touchOffset': <double>[2, 300],
    },
    _ => null,
  };
  final data = SystemChannels.backGesture.codec.encodeMethodCall(
    MethodCall(method, arguments),
  );
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(SystemChannels.backGesture.name, data, (_) {});
}

Widget _app(GlobalKey<NavigatorState> navKey, {ScrollController? source}) =>
    WidgetsApp(
      color: const Color(0xFFEEEEEE),
      navigatorKey: navKey,
      pageRouteBuilder: <T>(settings, builder) =>
          prism.CardPageRoute<T>(settings: settings, builder: builder),
      home: _Page(
        key: _underKey,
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

AppPageRoute<void> _route(
  PageMotionKind kind, {
  bool scope = false,
  Key key = _pageKey,
  String title = '当前页',
  Color color = const Color(0xFF1565C0),
  Color row = const Color(0xFF90CAF9),
}) => AppPageRoute<void>(
  kind: kind,
  level: PageMotionLevel.standard,
  builder: (_) {
    final page = _Page(key: key, color: color, row: row, title: title);
    return scope ? PredictiveBackScope(child: page) : page;
  },
);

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
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pumpFrames(
  WidgetTester tester,
  String prefix,
  List<double> trace,
  double Function() read,
) async {
  for (var i = 0; i < 5; i++) {
    final t = (i * 80).toString().padLeft(3, '0');
    trace.add(read());
    await _shot(tester, '$prefix-$t');
    if (i < 4) await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  testWidgets('横向层级：推入 5 帧，上一页反向错开', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    await tester.pumpAndSettle();

    final route = _route(PageMotionKind.horizontal);
    navKey.currentState!.push(route);
    await tester.pump();
    final trace = <double>[];
    await _pumpFrames(
      tester,
      'motion-horizontal',
      trace,
      () => tester.getTopLeft(find.byKey(_pageKey)).dx,
    );
    await tester.pumpAndSettle();
    expect(trace.first, greaterThan(100), reason: '从右侧进来');
    expect(trace[2], inInclusiveRange(1, 359), reason: '中间帧在屏内');
    expect(tester.getTopLeft(find.byKey(_pageKey)).dx, closeTo(0, 0.01));
    File('$_frameDir/trace-motion-horizontal.txt').writeAsStringSync(
      'dx ${trace.map((v) => v.toStringAsFixed(1)).join(' ')}\n',
    );
  });

  testWidgets('容器变换：推入 5 帧，页面原地放大', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    await tester.pumpAndSettle();

    navKey.currentState!.push(_route(PageMotionKind.container));
    await tester.pump();
    final trace = <double>[];
    await _pumpFrames(
      tester,
      'motion-container',
      trace,
      () => tester.getTopLeft(find.byKey(_pageKey)).dx,
    );
    await tester.pumpAndSettle();
    expect(trace.first, greaterThan(0), reason: '起手缩小，左上角往里收');
    expect(tester.getTopLeft(find.byKey(_pageKey)).dx, closeTo(0, 0.01));
  });

  testWidgets('自下而上：推入 5 帧，页面从底部升起', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    await tester.pumpAndSettle();

    navKey.currentState!.push(_route(PageMotionKind.rise));
    await tester.pump();
    final trace = <double>[];
    await _pumpFrames(
      tester,
      'motion-rise',
      trace,
      () => tester.getTopLeft(find.byKey(_pageKey)).dy,
    );
    await tester.pumpAndSettle();
    expect(trace.first, greaterThan(0), reason: '从底部升起');
    expect(tester.getTopLeft(find.byKey(_pageKey)).dy, closeTo(0, 0.01));
  });

  testWidgets('关档位：推入瞬时到位', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    await tester.pumpAndSettle();

    navKey.currentState!.push(
      AppPageRoute<void>(
        kind: PageMotionKind.horizontal,
        level: PageMotionLevel.off,
        builder: (_) => const _Page(
          key: _pageKey,
          color: Color(0xFF1565C0),
          row: Color(0xFF90CAF9),
          title: '当前页',
        ),
      ),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_pageKey)).dx, closeTo(0, 0.01));
    expect(find.byKey(_pageKey), findsOneWidget);
  });

  testWidgets('容器页返回一次，上一页滚动位置不变', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    final source = ScrollController();
    addTearDown(source.dispose);
    await tester.pumpWidget(_app(navKey, source: source));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    final before = source.offset;
    expect(before, greaterThan(0));

    navKey.currentState!.push(_route(PageMotionKind.container));
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsOneWidget);

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsNothing, reason: '返回一次只退一层');
    expect(find.byKey(_underKey), findsOneWidget);
    expect(source.offset, closeTo(before, 0.5), reason: '来源列表滚动位置不变');
  });

  testWidgets('右沿预测返回：页面向左退，上一页从右侧进', (tester) async {
    _prepare(tester);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    await tester.pumpAndSettle();
    navKey.currentState!.push(
      _route(
        PageMotionKind.horizontal,
        key: _middleKey,
        title: '中间页',
        color: const Color(0xFF6A1B9A),
        row: const Color(0xFFCE93D8),
      ),
    );
    await tester.pumpAndSettle();
    navKey.currentState!.push(_route(PageMotionKind.horizontal, scope: true));
    await tester.pumpAndSettle();

    await _backGesture('startBackGesture', edge: 1);
    final rightTrace = <double>[];
    for (var i = 0; i < 4; i++) {
      await _backGesture(
        'updateBackGestureProgress',
        progress: 0.2 * (i + 1),
        edge: 1,
      );
      await tester.pump(const Duration(milliseconds: 80));
      rightTrace.add(tester.getTopLeft(find.byKey(_pageKey)).dx);
      await _shot(
        tester,
        'motion-right-${(i * 80).toString().padLeft(3, '0')}',
      );
    }
    final under = tester
        .getTopLeft(find.byKey(_middleKey, skipOffstage: false))
        .dx;

    expect(rightTrace.first, greaterThan(rightTrace.last), reason: '页面持续向左');
    expect(rightTrace.last, lessThan(-200), reason: '右沿：页面跟着手指向左');
    expect(under, greaterThan(0), reason: '右沿：上一页镜像到右侧');
    File('$_frameDir/trace-motion-right.txt').writeAsStringSync(
      'top ${rightTrace.map((v) => v.toStringAsFixed(1)).join(' ')} '
      'under ${under.toStringAsFixed(1)}\n',
    );

    await _backGesture('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(_pageKey)).dx, closeTo(0, 0.5));
  });
}

class _Page extends StatelessWidget {
  const _Page({
    super.key,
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
