import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import 'download_channel.dart';
import 'download_controller.dart';

/// 平台实现只在真机上可用；测试与桌面端覆盖这个 provider。
final downloadPlatformProvider = Provider<DownloadPlatform>((ref) {
  final platform = MethodChannelDownloadPlatform();
  ref.onDispose(platform.dispose);
  return platform;
});

final downloadControllerProvider = ChangeNotifierProvider<DownloadController>((
  ref,
) {
  final controller = DownloadController(ref.watch(downloadPlatformProvider));
  ref.onDispose(controller.dispose);
  return controller;
});
