import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/theme/glass.dart';
import 'package:fengling_share/src/theme/theme_controller.dart';
import 'package:fengling_share/src/theme/theme_settings.dart';
import 'package:fengling_share/src/theme/theme_state.dart';

const _glass = GlassCapability(
  shaderSupported: false,
  shaderLoaded: false,
  reason: 'test',
);

Future<ThemeSettingsStore> _store(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  return ThemeSettingsStore(await SharedPreferences.getInstance());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('默认开', () async {
    final store = await _store(<String, Object>{});
    expect(store.load().animationsEnabled, isTrue);
  });

  test('关掉后能读回', () async {
    final store = await _store(<String, Object>{});
    await store.save(ThemeState.defaults.copyWith(animationsEnabled: false));
    expect(store.load().animationsEnabled, isFalse);
  });

  test('旧的 motion_level 迁移：非关都算开，off 算关，未知算开', () async {
    for (final (legacy, expected) in [
      ('rich', true),
      ('standard', true),
      ('light', true),
      ('weird', true),
      ('off', false),
    ]) {
      final store = await _store(<String, Object>{'motion_level': legacy});
      expect(
        store.load().animationsEnabled,
        expected,
        reason: 'motion_level=$legacy',
      );
    }
  });

  test('新 key 优先于旧 key', () async {
    final store = await _store(<String, Object>{
      'motion_level': 'off',
      ThemeSettingsStore.keyMotionEnabled: true,
    });
    expect(store.load().animationsEnabled, isTrue);
  });

  test('控制器改开关后新建 store 读回', () async {
    final store = await _store(<String, Object>{});
    final controller = ThemeController(
      store: store,
      initial: store.load(),
      glassCapability: _glass,
    );
    controller.update(controller.state.copyWith(animationsEnabled: false));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final reloaded = ThemeSettingsStore(await SharedPreferences.getInstance())
        .load();
    expect(reloaded.animationsEnabled, isFalse);
  });
}
