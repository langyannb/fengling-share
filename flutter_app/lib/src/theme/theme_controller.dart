import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'color_scheme.dart';
import 'glass.dart';
import 'system_color.dart';
import 'theme_settings.dart';
import 'theme_state.dart';

/// 主题的唯一可变来源：状态、落盘、系统取色与玻璃能力都从这里读。
class ThemeController extends ChangeNotifier {
  ThemeController({
    required ThemeSettingsStore store,
    required ThemeState initial,
    required this.glassCapability,
    this.systemColors,
    bool forceFallback = false,
  }) : _store = store,
       _state = initial,
       _forceFallback = forceFallback;

  final ThemeSettingsStore _store;
  final GlassCapability glassCapability;
  final SystemColors? systemColors;

  ThemeState _state;
  bool _forceFallback;
  final Map<String, prism.ColorScheme> _schemes = <String, prism.ColorScheme>{};

  ThemeState get state => _state;

  bool get forceFallback => _forceFallback;

  int get activeSeed => effectiveSeed(
    useDynamicColor: _state.useDynamicColor,
    seed: _state.seed,
    system: systemColors,
  );

  bool get dynamicColorAvailable => systemColors?.supported ?? false;

  GlassMode get glassMode => resolveGlassMode(
    enabled: _state.enableBlur,
    forceFallback: _forceFallback,
    shaderSupported: glassCapability.shaderSupported,
    shaderLoaded: glassCapability.shaderLoaded,
  );

  prism.ColorScheme schemeFor(Brightness brightness, {bool? pureBlack}) {
    final seed = activeSeed;
    final black = pureBlack ?? _state.pureBlack;
    final key = '${brightness.name}|$seed|${_state.style.name}|$black';
    return _schemes.putIfAbsent(
      key,
      () => buildColorScheme(
        seedArgb: seed,
        brightness: brightness,
        style: _state.style,
        pureBlack: black,
      ),
    );
  }

  void update(ThemeState next) {
    if (next == _state) return;
    _state = next;
    unawaited(_store.save(next));
    notifyListeners();
  }

  void setForceFallback(bool value) {
    if (value == _forceFallback) return;
    _forceFallback = value;
    notifyListeners();
  }
}
