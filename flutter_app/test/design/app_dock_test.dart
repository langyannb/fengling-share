import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/components/app_dock.dart';
import 'package:fengling_share/src/design/tokens.dart';
import 'package:fengling_share/src/theme/theme_state.dart';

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

void main() {
  testWidgets('悬浮档：左右留 21dp、离底留边，留白算满整条底栏', (tester) async {
    late double inset;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) {
            inset = AppDock.insetOf(context);
            return Align(
              alignment: Alignment.bottomCenter,
              child: AppDock(
                destinations: _destinations,
                selectedIndex: 0,
                onSelected: (_) {},
              ),
            );
          },
        ),
      ),
    );

    final surface = tester.getRect(find.byKey(const ValueKey('dock-surface')));
    // 浮动档是居中的胶囊：左右至少各留 21dp，宽度按目的地数量收窄。
    expect(surface.left, greaterThanOrEqualTo(21));
    expect(surface.right, lessThanOrEqualTo(800 - 21));
    expect(
      surface.left,
      closeTo(800 - surface.right, 0.01),
      reason: '居中',
    );
    expect(surface.width, lessThanOrEqualTo(360), reason: '4×86+16 的上限');
    // 800×600、无安全区：离底 21dp，栏身高度就是 62dp（+ 文字缩放）。
    expect(surface.bottom, 600 - 21);
    final height = AppDock.heightOf(tester.element(find.byType(AppDock)));
    expect(surface.height, closeTo(height, 0.01));
    expect(inset, height + 21 + AppSpacing.md);
    // 整条脚占位再多一层阴影位，镜头抬升才不会被裁。
    expect(
      tester.getSize(find.byType(AppDock)).height,
      closeTo(8 + height + 21, 0.01),
    );
  });

  testWidgets('固定档：通栏贴底，安全区算进栏身，下方不留背景', (tester) async {
    late double inset;
    late double height;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(800, 600),
          padding: EdgeInsets.only(bottom: 24),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DockModeScope(
            mode: DockMode.docked,
            child: Builder(
              builder: (context) {
                inset = AppDock.insetOf(context);
                height = AppDock.heightOf(context);
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: AppDock(
                    destinations: _destinations,
                    selectedIndex: 0,
                    onSelected: (_) {},
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    final surface = tester.getRect(find.byKey(const ValueKey('dock-surface')));
    expect(surface.left, 0, reason: '通栏：左右没有浮边');
    expect(surface.right, 800);
    expect(surface.bottom, 600, reason: '贴底：栏身盖住安全区，下面不漏背景');
    expect(
      surface.height,
      closeTo(height + 24, 0.01),
      reason: '栏高 + 安全区，没有多余浮边',
    );
    expect(surface.top, closeTo(600 - height - 24, 0.01));
    expect(inset, height + 24 + AppSpacing.md);
    expect(inset, greaterThanOrEqualTo(height + 24), reason: '内容不会被底栏压住');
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
