import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/nav/predictive_back.dart';

/// 模拟引擎发来的预测返回手势：方法名与参数同 `flutter/backgesture` 通道。
Future<void> _backGesture(
  String method, {
  double progress = 0,
  bool touch = true,
}) async {
  final arguments = switch (method) {
    'startBackGesture' || 'updateBackGestureProgress' => <String, Object?>{
      'progress': progress,
      'swipeEdge': 0,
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

Widget _app(GlobalKey<NavigatorState> navKey, {Widget? home}) => WidgetsApp(
  color: const Color(0xFFFFFFFF),
  navigatorKey: navKey,
  pageRouteBuilder: <T>(settings, builder) =>
      PageRouteBuilder<T>(settings: settings, pageBuilder: (context, _, _) => builder(context)),
  home: home ?? const SizedBox.expand(),
);

PageRouteBuilder<void> _page(Key key, {void Function()? onInit}) =>
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 50),
      reverseTransitionDuration: const Duration(milliseconds: 50),
      pageBuilder: (context, _, _) => PredictiveBackScope(
        child: onInit == null
            ? ColoredBox(key: key, color: const Color(0xFFEEDDDD), child: const SizedBox.expand())
            : _CounterPage(key: key, onInit: onInit),
      ),
    );

class _CounterPage extends StatefulWidget {
  const _CounterPage({super.key, required this.onInit});

  final VoidCallback onInit;

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Color(0xFFEEDDDD));
}

void main() {
  testWidgets('进度单向跟手：重复 start 不把动画拉回原位', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    final route = _page(const Key('page'));
    navKey.currentState!.push(route);
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1);

    await _backGesture('startBackGesture');
    await tester.pump();
    expect(route.animation!.value, 1, reason: '起手停在原位');

    await _backGesture('updateBackGestureProgress', progress: 0.3);
    await tester.pump();
    expect(route.animation!.value, closeTo(0.7, 1e-9));

    // 系统重发一次 start（或第二个观察者应答）：不能把动画写回 1。
    await _backGesture('startBackGesture');
    await tester.pump();
    expect(route.animation!.value, closeTo(0.7, 1e-9), reason: '重复 start 不能重置进度');

    await _backGesture('updateBackGestureProgress', progress: 0.8);
    await tester.pump();
    expect(route.animation!.value, closeTo(0.2, 1e-9), reason: '进度继续单向减小');

    await _backGesture('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('page')), findsNothing, reason: 'commit 后页面退出');
  });

  testWidgets('commit 只退一层：来源页还在栈里', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey, home: const SizedBox(key: Key('home'))));
    navKey.currentState!.push(_page(const Key('first')));
    await tester.pumpAndSettle();
    navKey.currentState!.push(_page(const Key('second')));
    await tester.pumpAndSettle();

    await _backGesture('startBackGesture');
    await _backGesture('updateBackGestureProgress', progress: 0.6);
    await tester.pump();
    await _backGesture('commitBackGesture');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('second')), findsNothing);
    expect(find.byKey(const Key('first')), findsOneWidget, reason: '不能连退两层');
    expect(navKey.currentState!.canPop(), isTrue);
  });

  testWidgets('cancel 回弹到原位且不退页；没有 start 的 cancel 不算数', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    final route = _page(const Key('page'));
    navKey.currentState!.push(route);
    await tester.pumpAndSettle();

    // 没有 start 的 cancel：不 pop、不动画。
    await _backGesture('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1);
    expect(find.byKey(const Key('page')), findsOneWidget);

    // 没有 start 的 update：不改动画。
    await _backGesture('updateBackGestureProgress', progress: 0.5);
    await tester.pump();
    expect(route.animation!.value, 1);

    await _backGesture('startBackGesture');
    await _backGesture('updateBackGestureProgress', progress: 0.5);
    await tester.pump();
    expect(route.animation!.value, closeTo(0.5, 1e-9));

    await _backGesture('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1, reason: '取消要回到原位');
    expect(find.byKey(const Key('page')), findsOneWidget, reason: '取消不退页');
  });

  testWidgets('手势期间页面不重建，来源页滚动位置不变', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    final source = ScrollController();
    var inits = 0;
    addTearDown(source.dispose);

    await tester.pumpWidget(
      _app(
        navKey,
        home: ListView.builder(
          controller: source,
          itemCount: 60,
          itemBuilder: (context, index) => SizedBox(height: 40, child: Text('$index')),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final scrolled = source.offset;
    expect(scrolled, greaterThan(0));

    final route = _page(const Key('page'), onInit: () => inits++);
    navKey.currentState!.push(route);
    await tester.pumpAndSettle();
    expect(inits, 1);

    await _backGesture('startBackGesture');
    await _backGesture('updateBackGestureProgress', progress: 0.4);
    await tester.pump();
    expect(inits, 1, reason: '手势期间不能重建页面，否则滚动位置会归零');

    await _backGesture('commitBackGesture');
    await tester.pumpAndSettle();
    expect(source.offset, closeTo(scrolled, 0.5), reason: '返回后来源页滚动位置不变');
  });
}
