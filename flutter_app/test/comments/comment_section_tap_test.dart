import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/auth/auth_session.dart';
import 'package:fengling_share/src/browse/browse_providers.dart';
import 'package:fengling_share/src/comments/comment_section.dart';
import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/models/comment.dart';
import 'package:fengling_share/src/models/user.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/realtime/realtime_providers.dart';
import 'package:fengling_share/src/storage/auth_store.dart';
import 'package:fengling_share/src/theme/glass.dart';

/// 评论区的命中回归：一次「真人时长」的按下就要生效。
///
/// 之前卡片按下时 `PressInvariant` 会换掉子树结构，输入框整棵重建 →
/// 焦点丢、键盘秒收；星星的 tap 也在同一帧被取消，要点第二次。

const _user = User(
  id: 7,
  username: 'tester',
  nickname: '测试',
  email: '',
  emailVerified: 1,
  avatar: '',
  bio: '',
  role: 'user',
  isActive: 1,
  createdAt: '',
  tags: [],
);

class _SignedInSession extends AuthSession {
  _SignedInSession(super.store);

  @override
  bool get isSignedIn => true;

  @override
  User? get user => _user;

  @override
  String get token => 'test-token';
}

class _FakeApi extends FenglingApi {
  _FakeApi(ApiClient client) : super(client);

  @override
  Future<AppCommentPage> comments({
    required int appId,
    int page = 1,
    int pageSize = 20,
  }) async => const AppCommentPage(
    list: [],
    total: 0,
    avgRating: 0,
    myComment: null,
  );
}

Widget _app(Widget home, {required List<Override> overrides}) => ProviderScope(
  overrides: overrides,
  child: prism.PrismApp(
    locale: const Locale('zh', 'CN'),
    localizationsDelegates: const [AppUiLocalizations.delegate],
    supportedLocales: const [Locale('zh', 'CN')],
    theme: prism.ThemeData(),
    builder: (context, child) => prism.ViewScope(
      size: const Size(390, 900),
      isMobile: true,
      child: child!,
    ),
    home: GlassModeScope(
      mode: GlassMode.shader,
      capability: const GlassCapability(
        shaderSupported: true,
        shaderLoaded: true,
        reason: 'test',
      ),
      forced: false,
      child: home,
    ),
  ),
);

/// 真人按下的时长（约 90ms）：`tester.tap` 同帧 down+up 测不出这类 bug。
Future<void> _realPress(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(const Duration(milliseconds: 90));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: CommentSection(appId: 1),
        ),
        overrides: [
          authSessionProvider.overrideWith(
            (ref) => _SignedInSession(AuthStore(prefs)),
          ),
          fenglingApiProvider.overrideWith(
            (ref) => _FakeApi(
              ApiClient(baseUrl: () => 'http://127.0.0.1:1', store: AuthStore(prefs)),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('一次点击星星就评上分', (tester) async {
    await pumpSection(tester);
    expect(find.text('评分可选，再点一次取消'), findsOneWidget);

    final stars = find.byIcon(CupertinoIcons.star);
    expect(stars, findsNWidgets(5));

    await _realPress(tester, stars.at(3));
    expect(find.text('4 星'), findsOneWidget, reason: '第一次按下就该生效');
  });

  testWidgets('一次点击输入框就聚焦，且键盘不被收起', (tester) async {
    await pumpSection(tester);

    await _realPress(tester, find.byType(EditableText));
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue, reason: '一次点击就该聚焦');

    await tester.pump(const Duration(milliseconds: 600));
    expect(editable.focusNode.hasFocus, isTrue, reason: '焦点要留住，键盘不能秒收');

    await tester.enterText(find.byType(EditableText), '好用');
    await tester.pumpAndSettle();
    expect(editable.focusNode.hasFocus, isTrue, reason: '打字后焦点仍在');
  });
}
