import 'dart:async';

import 'package:flutter/services.dart';

/// Android 12+ 的系统取色。只读 `system_accent1..3` / `system_neutral1..2`，
/// 读不到或低于 API 31 时返回 null，调用方回退到种子色。
class SystemColors {
  const SystemColors({
    required this.sdkInt,
    required this.accent1,
    this.accent2,
    this.accent3,
    this.neutral1,
    this.neutral2,
  });

  final int sdkInt;
  final int? accent1;
  final int? accent2;
  final int? accent3;
  final int? neutral1;
  final int? neutral2;

  bool get supported => sdkInt >= 31 && accent1 != null;

  /// 原生返回的 Map 在平台通道里是 `Map<Object?, Object?>`，这里做一次收敛。
  static SystemColors? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;
    final sdkInt = _asInt(map['sdkInt']);
    if (sdkInt == null) return null;
    return SystemColors(
      sdkInt: sdkInt,
      accent1: _asColor(map['accent1']),
      accent2: _asColor(map['accent2']),
      accent3: _asColor(map['accent3']),
      neutral1: _asColor(map['neutral1']),
      neutral2: _asColor(map['neutral2']),
    );
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  static int? _asColor(Object? value) {
    final raw = _asInt(value);
    return raw == null ? null : raw & 0xFFFFFFFF;
  }
}

/// 取色来源。抽象出来是为了单测能注入低版本/异常结果。
abstract class SystemColorSource {
  Future<SystemColors?> read();
}

class MethodChannelSystemColorSource implements SystemColorSource {
  MethodChannelSystemColorSource({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'fengling/dynamicColor';
  static const methodName = 'systemColors';
  static const Duration timeout = Duration(seconds: 2);

  final MethodChannel _channel;

  @override
  Future<SystemColors?> read() async {
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>(methodName)
          .timeout(timeout);
      return SystemColors.fromMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}

/// 动态取色开关打开且系统取色可用时用系统色，否则用 App 内种子色。
int effectiveSeed({
  required bool useDynamicColor,
  required int seed,
  SystemColors? system,
}) {
  final accent = system?.accent1;
  if (useDynamicColor && system != null && system.supported && accent != null) {
    return accent;
  }
  return seed;
}
