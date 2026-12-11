import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/cross_fade_async.dart';

Widget _wrap(Widget child) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('loading → data 交叉淡入', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CrossFadeAsync<int>(
          value: const AsyncLoading<int>(),
          loading: const Text('loading'),
          data: _data,
        ),
      ),
    );
    expect(find.text('loading'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        CrossFadeAsync<int>(
          value: const AsyncData<int>(42),
          loading: const Text('loading'),
          data: _data,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('data 42'), findsOneWidget);
    expect(find.text('loading'), findsNothing);
  });

  testWidgets('error 走错误分支，并把 retry 交出去', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      _wrap(
        CrossFadeAsync<int>(
          value: AsyncValue<int>.error(Exception('boom'), StackTrace.empty),
          onRetry: () => retried++,
          error: (error, retry) =>
              GestureDetector(onTap: retry, child: Text('error $error')),
          data: _data,
        ),
      ),
    );
    expect(find.textContaining('error'), findsOneWidget);

    await tester.tap(find.textContaining('error'));
    expect(retried, 1);
  });

  testWidgets('三态切换时旧内容淡出后不再挂着', (tester) async {
    await tester.pumpWidget(
      _wrap(
        CrossFadeAsync<int>(
          value: const AsyncData<int>(1),
          loading: const Text('loading'),
          data: _data,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('data 1'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        CrossFadeAsync<int>(
          value: const AsyncLoading<int>(),
          loading: const Text('loading'),
          data: _data,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('loading'), findsOneWidget);
    expect(find.text('data 1'), findsNothing);
  });
}

Widget _data(int value) => Text('data $value');
