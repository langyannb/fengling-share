import 'dart:async';

import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/migration_bridge.dart';
import '../nav/page_motion.dart';
import 'color_scheme.dart';
import 'theme_state.dart';

/// 旧版 `Settings` 的偏好文件名。Flutter 的 shared_preferences 落在另一个文件，
/// 所以旧值要经 `native.legacyPrefs` 通道读出来再补进 Flutter 的 key。
class ThemeSettingsStore {
  ThemeSettingsStore(this._prefs);

  static const prefsName = 'fengling_settings';

  static const keyMode = 'theme_mode';
  static const keyColor = 'theme_color';
  static const keyCustomColor = 'custom_color';
  static const keyPaletteStyle = 'palette_style';
  static const keyEnableBlur = 'enable_blur';

  // 新增 key（旧版没有），跟随主题设置一起落盘。
  static const keyUseDynamicColor = 'theme_use_dynamic';
  static const keyGlassQuality = 'theme_glass_quality';
  static const keyPureBlack = 'theme_pure_black';
  static const keyTabAnimation = 'theme_tab_animation';
  static const keyDockMode = 'dock_mode';
  static const keyMotionLevel = 'motion_level';

  static String keyMotionKind(PageMotionKind kind) =>
      'motion_kind_${kind.name}';

  static const legacyKeys = [
    keyMode,
    keyColor,
    keyCustomColor,
    keyPaletteStyle,
    keyEnableBlur,
  ];

  final SharedPreferences _prefs;

  ThemeState load() {
    final state = ThemeState.defaults;
    final mode = _modeFromName(_prefs.getString(keyMode));
    final color = PresetColor.fromName(_prefs.getString(keyColor));
    final custom = _asInt(_prefs.get(keyCustomColor)) ?? state.customColor;
    final style = colorStyleFromName(_prefs.getString(keyPaletteStyle));
    final blur = _asBool(_prefs.get(keyEnableBlur)) ?? state.enableBlur;
    final dynamicColor =
        _asBool(_prefs.get(keyUseDynamicColor)) ?? state.useDynamicColor;
    final quality = _qualityFromName(_prefs.getString(keyGlassQuality));
    final pureBlack = _asBool(_prefs.get(keyPureBlack)) ?? state.pureBlack;
    final overrides = <PageMotionKind, PageMotionLevel>{};
    for (final kind in PageMotionKind.values) {
      final level = PageMotionLevel.tryFromName(
        _prefs.getString(keyMotionKind(kind)),
      );
      if (level != null) overrides[kind] = level;
    }
    final motion = PageMotionSettings(
      level: PageMotionLevel.fromName(_prefs.getString(keyMotionLevel)),
      overrides: overrides,
    );
    return ThemeState(
      mode: mode,
      color: color,
      customColor: custom & 0xFFFFFFFF,
      style: style,
      pureBlack: pureBlack,
      tabAnimation: TabAnimation.fromName(_prefs.getString(keyTabAnimation)),
      dockMode: DockMode.fromName(_prefs.getString(keyDockMode)),
      enableBlur: blur,
      useDynamicColor: dynamicColor,
      glassQuality: quality,
      motion: motion,
    );
  }

  Future<void> save(ThemeState state) async {
    await _prefs.setString(keyMode, state.mode.name);
    await _prefs.setString(keyColor, state.color.storageName);
    await _prefs.setInt(keyCustomColor, state.customColor & 0xFFFFFFFF);
    await _prefs.setString(keyPaletteStyle, state.style.name);
    await _prefs.setBool(keyEnableBlur, state.enableBlur);
    await _prefs.setBool(keyUseDynamicColor, state.useDynamicColor);
    await _prefs.setString(keyGlassQuality, state.glassQuality.name);
    await _prefs.setBool(keyPureBlack, state.pureBlack);
    await _prefs.setString(keyTabAnimation, state.tabAnimation.name);
    await _prefs.setString(keyDockMode, state.dockMode.name);
    await _prefs.setString(keyMotionLevel, state.motion.level.name);
    for (final kind in PageMotionKind.values) {
      final level = state.motion.overrides[kind];
      await _prefs.setString(keyMotionKind(kind), level?.name ?? 'follow');
    }
  }

  /// 只补 Flutter 侧还没有的 key，已有值绝不覆盖；通道缺失时安静跳过。
  Future<bool> importLegacy({LegacyThemeSource? source}) async {
    Map<String, Object?>? legacy;
    try {
      legacy = await (source ?? MethodChannelThemeSource()).read();
    } catch (_) {
      return false;
    }
    return (await importLegacyValues(legacy)) > 0;
  }

  /// 把旧 `fengling_settings` 的值补进空 key，返回实际写入的项数。
  ///
  /// M4-3 的一次性迁移先读一次再调这里，避免主题通道读两遍；本方法本身幂等，
  /// 半途失败后重跑不会覆盖新值。
  Future<int> importLegacyValues(Map<String, Object?>? legacy) async {
    if (legacy == null || legacy.isEmpty) return 0;

    var imported = 0;
    Future<void> putString(String key, String? value) async {
      if (value == null || value.isEmpty || _prefs.containsKey(key)) return;
      await _prefs.setString(key, value);
      imported++;
    }

    Future<void> putBool(String key, Object? value) async {
      final parsed = _asBool(value);
      if (parsed == null || _prefs.containsKey(key)) return;
      await _prefs.setBool(key, parsed);
      imported++;
    }

    await putString(keyMode, _asString(legacy[keyMode]));
    await putString(keyColor, _asString(legacy[keyColor]));
    await putString(keyPaletteStyle, _asString(legacy[keyPaletteStyle]));
    await putBool(keyEnableBlur, legacy[keyEnableBlur]);

    final custom = _asInt(legacy[keyCustomColor]);
    if (custom != null && !_prefs.containsKey(keyCustomColor)) {
      await _prefs.setInt(keyCustomColor, custom & 0xFFFFFFFF);
      imported++;
    }
    return imported;
  }

  static prism.ThemeMode _modeFromName(String? name) => switch (name) {
    'light' => prism.ThemeMode.light,
    'dark' => prism.ThemeMode.dark,
    _ => prism.ThemeMode.system,
  };

  /// 没存过值就是默认档；只有显式存了「极致」才走极致。
  static prism.LiquidGlassQuality _qualityFromName(String? name) =>
      name == prism.LiquidGlassQuality.ultra.name
      ? prism.LiquidGlassQuality.ultra
      : ThemeState.defaults.glassQuality;

  static String? _asString(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static bool? _asBool(Object? value) {
    if (value is bool) return value;
    if (value is String) {
      if (value == 'true') return true;
      if (value == 'false') return false;
    }
    return null;
  }
}

/// 旧偏好读取口；与 M1a 的迁移桥共用 `native.legacyPrefs` 通道。
abstract class LegacyThemeSource {
  Future<Map<String, Object?>?> read();
}

class MethodChannelThemeSource implements LegacyThemeSource {
  MethodChannelThemeSource({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(MethodChannelMigrationBridge.channelName);

  static const Duration timeout = Duration(seconds: 2);

  final MethodChannel _channel;

  @override
  Future<Map<String, Object?>?> read() async {
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>(
            MethodChannelMigrationBridge.methodName,
            {
              'prefs': ThemeSettingsStore.prefsName,
              'keys': ThemeSettingsStore.legacyKeys,
            },
          )
          .timeout(timeout);
      if (raw == null) return null;
      return {
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      };
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}
