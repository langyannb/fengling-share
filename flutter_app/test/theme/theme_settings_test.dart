import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/theme/color_scheme.dart';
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
    expect(state.style, PaletteStyle.tonalSpot);
    expect(state.spec, ColorSpecVersion.v2021);
    expect(state.enableBlur, isTrue);
    expect(state.useDynamicColor, isFalse);
  });

  test('保存后能完整读回', () async {
    final store = await _store(<String, Object>{});
    final next = ThemeState.defaults.copyWith(
      mode: prism.ThemeMode.dark,
      color: PresetColor.custom,
      customColor: 0xFF112233,
      style: PaletteStyle.expressive,
      spec: ColorSpecVersion.v2025,
      enableBlur: false,
      useDynamicColor: true,
      glassQuality: prism.LiquidGlassQuality.standard,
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
      'color_spec': 'V2025',
      'enable_blur': false,
    });

    expect(await store.importLegacy(source: source), isTrue);
    final state = store.load();
    expect(state.mode, prism.ThemeMode.dark);
    expect(state.color, PresetColor.custom);
    expect(state.customColor, 0xFF445566);
    expect(state.style, PaletteStyle.rainbow);
    expect(state.spec, ColorSpecVersion.v2025);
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
        'color_spec': 'V1999',
      }),
    );
    final state = store.load();
    expect(state.mode, prism.ThemeMode.system);
    expect(state.color, PresetColor.blue);
    expect(state.style, PaletteStyle.tonalSpot);
    expect(state.spec, ColorSpecVersion.v2021);
  });

  test('通道缺失时迁移安静失败', () async {
    final store = await _store(<String, Object>{});
    expect(await store.importLegacy(source: _FakeLegacySource(null)), isFalse);
  });
}
