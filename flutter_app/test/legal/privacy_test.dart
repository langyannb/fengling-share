import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/legal/privacy_consent.dart';
import 'package:fengling_share/src/legal/privacy_policy.dart';
import 'package:fengling_share/src/realtime/realtime_providers.dart';

Future<SharedPreferences> _prefs([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  return SharedPreferences.getInstance();
}

Widget _gate(SharedPreferences prefs) => prism.PrismApp(
  debugShowCheckedModeBanner: false,
  home: ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWith((ref) => prefs)],
    child: const PrivacyConsentGate(child: Text('APP')),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('首次启动要求同意，同意后写入版本并直接进入主界面', (tester) async {
    final prefs = await _prefs();
    await tester.pumpWidget(_gate(prefs));
    await tester.pumpAndSettle();

    expect(find.text('欢迎使用风铃分享'), findsOneWidget);
    expect(find.text('APP'), findsNothing);

    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(find.text('APP'), findsOneWidget);
    expect(prefs.getInt(privacyConsentPrefsKey), privacyPolicyVersion);

    // 重启：同一份 prefs 下不再出现同意页。
    await tester.pumpWidget(_gate(prefs));
    await tester.pumpAndSettle();
    expect(find.text('APP'), findsOneWidget);
    expect(find.text('欢迎使用风铃分享'), findsNothing);
  });

  testWidgets('暂不同意进入受限页，不写入标记，也不构建主界面', (tester) async {
    final prefs = await _prefs();
    await tester.pumpWidget(_gate(prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.text('暂不同意'));
    await tester.pumpAndSettle();

    expect(find.text('尚未同意隐私政策'), findsOneWidget);
    expect(find.text('退出 App'), findsOneWidget);
    expect(find.text('APP'), findsNothing);
    expect(prefs.getInt(privacyConsentPrefsKey), isNull);

    // 可以从受限页回到政策页重新同意。
    await tester.tap(find.text('重新阅读隐私政策'));
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用风铃分享'), findsOneWidget);

    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(find.text('APP'), findsOneWidget);
    expect(prefs.getInt(privacyConsentPrefsKey), privacyPolicyVersion);
  });

  testWidgets('已同意的用户不会被再次拦截', (tester) async {
    final prefs = await _prefs({
      privacyConsentPrefsKey: privacyPolicyVersion,
    });
    await tester.pumpWidget(_gate(prefs));
    await tester.pumpAndSettle();
    expect(find.text('APP'), findsOneWidget);
  });

  testWidgets('隐私政策长文在窄屏可滚动、不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const prism.PrismApp(
        debugShowCheckedModeBanner: false,
        home: prism.ViewScope(
          size: Size(320, 480),
          isMobile: true,
          child: PrivacyPolicyPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('风铃分享隐私政策'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('十一、其他'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('十一、其他'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
