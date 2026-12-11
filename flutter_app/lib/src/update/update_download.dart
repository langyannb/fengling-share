import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/server_config.dart';
import '../download/download_format.dart';
import '../download/download_providers.dart';
import '../models/version_info.dart';
import 'update_package.dart';

/// 版本号 · 大小 · 日期，一行说完；与设置页的版本区块同一套文案。
String updateSummaryOf(VersionInfo info, UpdateChoice choice) {
  final parts = <String>[];
  final sizeBytes = choice.sizeBytes;
  final sizeMb = info.sizeMb;
  if (sizeBytes != null && sizeBytes > 0) {
    parts.add(formatBytes(sizeBytes));
  } else if (sizeMb != null && sizeMb > 0) {
    parts.add(formatBytes((sizeMb * 1024 * 1024).round()));
  }
  final date = info.releaseDate?.trim() ?? '';
  if (date.isNotEmpty) parts.add(date);
  return parts.isEmpty ? '有可用更新' : parts.join(' · ');
}

/// 更新包入队到下载中心，返回系统任务 id。调用方保证 [UpdateChoice.hasUrl]。
Future<int> enqueueUpdateDownload(
  WidgetRef ref,
  VersionInfo info,
  UpdateChoice choice,
) {
  final uri = Uri.parse(choice.url);
  return ref
      .read(downloadControllerProvider)
      .enqueue(
        url: choice.url,
        fileName: _fileNameFor(uri, info.version),
        mimeType: 'application/vnd.android.package-archive',
        title: '${ServerConfig.displayName} ${info.version}',
      );
}

String _fileNameFor(Uri uri, String version) {
  final last = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
  if (last.toLowerCase().endsWith('.apk')) return last;
  return 'fengling-$version.apk';
}
