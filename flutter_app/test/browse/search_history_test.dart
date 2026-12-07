import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/browse/search_history.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SearchHistory history;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    history = SearchHistory(await SharedPreferences.getInstance());
  });

  test('空历史读到空列表', () {
    expect(history.load(), isEmpty);
  });

  test('新词插到最前，并写进 prefs', () async {
    await history.add('影视');
    await history.add('工具');
    expect(history.load(), ['工具', '影视']);
  });

  test('去重：忽略大小写与首尾空白，保留最新写法并提到最前', () async {
    await history.add('Tools');
    await history.add('影视');
    final next = await history.add('  tools ');
    expect(next, ['tools', '影视']);
    expect(history.load(), ['tools', '影视']);
  });

  test('最多 10 条，最旧的被挤掉', () async {
    for (var i = 0; i < 12; i++) {
      await history.add('词$i');
    }
    final loaded = history.load();
    expect(loaded, hasLength(SearchHistory.maxEntries));
    expect(loaded.first, '词11');
    expect(loaded, isNot(contains('词1')));
  });

  test('空串不写盘也不占位', () async {
    await history.add('影视');
    final next = await history.add('   ');
    expect(next, ['影视']);
    expect(history.load(), ['影视']);
  });

  test('清空后读到空列表', () async {
    await history.add('影视');
    await history.clear();
    expect(history.load(), isEmpty);
  });
}
