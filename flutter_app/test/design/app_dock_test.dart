import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/components/app_dock.dart';

Widget _wrap(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(800, 600)),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

const List<AppDockDestination> _destinations = [
  AppDockDestination(icon: SizedBox.square(dimension: 24), label: '首页'),
  AppDockDestination(icon: SizedBox.square(dimension: 24), label: '分类'),
  AppDockDestination(icon: SizedBox.square(dimension: 24), label: '群组'),
  AppDockDestination(icon: SizedBox.square(dimension: 24), label: '我的'),
];

const List<AppDockDestination> _five = [
  ..._destinations,
  AppDockDestination(icon: SizedBox.square(dimension: 24), label: '消息'),
];

/// 和 ShellPage 一样：选中项回灌给 AppDock，切页就是一次 setState。
class _Host extends StatefulWidget {
  const _Host({required this.destinations, required this.picked});

  final List<AppDockDestination> destinations;
  final List<int> picked;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _index = 0;

  @override
  Widget build(BuildContext context) => AppDock(
    destinations: widget.destinations,
    selectedIndex: _index,
    onSelected: (index) {
      widget.picked.add(index);
      setState(() => _index = index);
    },
  );
}

/// 镜头里那层会再画一遍标签，所以 find.text 有两份，位置相同，取哪份都一样。
Offset _labelCenter(WidgetTester tester, String label) =>
    tester.getCenter(find.text(label).first);

List<String> _haptics() {
  final kinds = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      kinds.add('${call.arguments}');
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return kinds;
}

/// 真机轻点：按下约 100ms 再抬起（真手指不会在同一帧 down+up）。
Future<void> _tapAndRelease(WidgetTester tester, Offset point) async {
  final gesture = await tester.startGesture(point);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('轻点 5 个目的地逐个都提交对应 index', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(_wrap(_Host(destinations: _five, picked: picked)));
    _haptics();

    // 每次点的都不是当前格，选中项由 _Host 回灌，走的就是切页那条路径。
    for (final label in ['分类', '群组', '我的', '消息', '首页']) {
      await _tapAndRelease(tester, _labelCenter(tester, label));
    }

    expect(picked, [1, 2, 3, 4, 0]);
  });

  testWidgets('轻点提交不依赖各格手势层：栏内边距带也归最近一格', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(_wrap(_Host(destinations: _five, picked: picked)));
    _haptics();

    // 各格那一层被 4dp Padding 包住；落点取在栏顶这条内边距带里，
    // 那里不属于任何一格，只有外层 Listener 收得到。
    final content = tester.getRect(find.byType(ClipPath).first);
    final point = Offset(_labelCenter(tester, '群组').dx, content.top - 2);
    await _tapAndRelease(tester, point);

    expect(picked, [2], reason: '内边距带同样按落点最近的格提交');
  });

  testWidgets('按住拖拽跨格时给触觉反馈，松手吸附到手指下的格', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(
      _wrap(
        AppDock(
          destinations: _destinations,
          selectedIndex: 0,
          onSelected: picked.add,
        ),
      ),
    );
    final haptics = _haptics();

    final from = _labelCenter(tester, '首页');
    final to = _labelCenter(tester, '群组');
    const frame = Duration(milliseconds: 16);
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 20));
    // 40 帧走完两格：速度约 260px/s，外推不到第三格，落点确定。
    for (var step = 1; step <= 40; step++) {
      await gesture.moveTo(
        Offset.lerp(from, to, step / 40)!,
        timeStamp: frame * step,
      );
      await tester.pump(frame);
    }
    await gesture.up(timeStamp: frame * 41);
    await tester.pumpAndSettle();

    expect(picked, [2], reason: '松手落在「群组」');
    expect(haptics, hasLength(2), reason: '跨两格震两下，松手不再震');
    expect(haptics, everyElement('HapticFeedbackType.selectionClick'));
  });

  testWidgets('拖过首格继续左滑，镜头停在首格不越界', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(
      _wrap(
        AppDock(
          destinations: _destinations,
          selectedIndex: 2,
          onSelected: picked.add,
        ),
      ),
    );
    _haptics();

    final from = _labelCenter(tester, '我的');
    const frame = Duration(milliseconds: 16);
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 20));
    for (var step = 1; step <= 20; step++) {
      await gesture.moveTo(
        from - Offset(step * 20, 0),
        timeStamp: frame * step,
      );
      await tester.pump(frame);
    }
    await gesture.up(timeStamp: frame * 21);
    await tester.pumpAndSettle();

    expect(picked, [0], reason: '越过首格的位移被夹住，仍选中「首页」');
  });

  testWidgets('轻点某一格只提交一次选中', (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(
      _wrap(
        AppDock(
          destinations: _destinations,
          selectedIndex: 0,
          onSelected: picked.add,
        ),
      ),
    );
    _haptics();

    await tester.tap(find.text('群组').first);
    await tester.pumpAndSettle();

    expect(picked, [2]);
  });
}
