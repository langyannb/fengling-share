import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

const _channel = MethodChannel('fengling/capability');

/// 运行时能力探测。
///
/// `isShaderFilterSupported` 在 dart:ui 里直接映射引擎的 `_impellerEnabled`，
/// 是判断 Impeller 是否启用的可靠信号。GPU 后端（Vulkan / GLES）从宿主 EGL
/// 上下文读 GL_RENDERER，再由宿主侧 logcat 交叉确认。
Future<Map<String, Object?>> probeCapabilities() async {
  final out = <String, Object?>{
    'shaderFilterSupported': ui.ImageFilter.isShaderFilterSupported,
    'os': Platform.operatingSystem,
    'osVersion': Platform.operatingSystemVersion,
  };
  try {
    final gpu = await _channel.invokeMapMethod<String, Object?>('gpu');
    if (gpu != null) out.addAll(gpu);
  } on PlatformException catch (e) {
    out['channelError'] = e.message ?? e.code;
  } on MissingPluginException catch (_) {
    // 桌面/测试环境没有这个宿主实现。
    out['channelError'] = 'missing plugin';
  }
  return out;
}
