import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/theme/theme_settings.dart';
import 'package:fengling_share/src/theme/theme_state.dart';

class _FakeLegacySource implements LegacyThemeSource {
  _FakeLegacySource(this.values);

  final Map<String, Object?>? values;
  int calls = 0;

  @override
  Future<Map<String, Object?>?> read() async {
    calls++;
    return values;
  }
}

Future<ThemeSettingsStore> _store(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  return ThemeSettingsStore(await SharedPreferences.getInstance());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('空偏好读出默认值', () async {
    final store = await _store(<String, Object>{});
    final state = store.load();
    expect(state.mode, prism.ThemeMode.system);
    expect(state.color, PresetColor.blue);
    expect(state.style, prism.ColorStyle.vivid);
    expect(state.pureBlack, isFalse);
    expect(state.tabAnimation, TabAnimation.fade);
    expect(state.dockMode, DockMode.floating);
    expect(state.enableBlur, isTrue);
    expect(state.useDynamicColor, isFalse);
  });

  test('保存后能完整读回（含纯黑与选项卡动画）', () async {
    final store = await _store(<String, Object>{});
    final next = ThemeState.defaults.copyWith(
      mode: prism.ThemeMode.dark,
      color: PresetColor.custom,
      customColor: 0xFF112233,
      style: prism.ColorStyle.tinted,
      pureBlack: true,
      tabAnimation: TabAnimation.slide,
      dockMode: DockMode.docked,
      enableBlur: false,
      useDynamicColor: true,
      glassQuality: prism.LiquidGlassQuality.standard,
      animationsEnabled: false,
    );
    await store.save(next);
    expect(store.load(), next);
  });

  test('旧版 fengling_settings 的值补进空偏好', () async {
    final store = await _store(<String, Object>{});
    final source = _FakeLegacySource({
      'theme_mode': 'dark',
      'theme_color': 'custom',
      'custom_color': 0xFF445566,
      'palette_style': 'RAINBOW',
      'enable_blur': false,
    });

    expect(await store.importLegacy(source: source), isTrue);
    final state = store.load();
    expect(state.mode, prism.ThemeMode.dark);
    expect(state.color, PresetColor.custom);
    expect(state.customColor, 0xFF445566);
    expect(state.style, prism.ColorStyle.tinted);
    expect(state.enableBlur, isFalse);
    expect(source.calls, 1);
  });

  test('已有值不被旧值覆盖', () async {
    final store = await _store(<String, Object>{
      ThemeSettingsStore.keyMode: 'light',
      ThemeSettingsStore.keyColor: 'green',
      ThemeSettingsStore.keyEnableBlur: true,
    });
    final source = _FakeLegacySource({
      'theme_mode': 'dark',
      'theme_color': 'red',
      'enable_blur': false,
    });

    await store.importLegacy(source: source);
    final state = store.load();
    expect(state.mode, prism.ThemeMode.light);
    expect(state.color, PresetColor.green);
    expect(state.enableBlur, isTrue);
  });

  test('旧值里的未知枚举回落到默认，不抛异常', () async {
    final store = await _store(<String, Object>{});
    await store.importLegacy(
      source: _FakeLegacySource({
        'theme_mode': 'weird',
        'theme_color': 'no-such-color',
        'palette_style': 'NOPE',
      }),
    );
    final state = store.load();
    expect(state.mode, prism.ThemeMode.system);
    expect(state.color, PresetColor.blue);
    expect(state.style, prism.ColorStyle.vivid);
  });

  test('通道缺失时迁移安静失败', () async {
    final store = await _store(<String, Object>{});
    expect(await store.importLegacy(source: _FakeLegacySource(null)), isFalse);
  });
}
