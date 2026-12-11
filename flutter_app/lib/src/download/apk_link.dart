/// APK 直链判断：只看 URL 的 path 后缀，忽略 query（网盘签名参数都在 query 里）。
///
/// 只识别 `.apk`；`.apks`/`.xapk`/`.zip` 这类打包格式仍交给系统浏览器，
/// 系统 DownloadManager 装不了它们。
bool isApkLink(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  return uri.path.toLowerCase().endsWith('.apk');
}

/// 从链接取一个能落盘的文件名；取不到或不是 .apk 时用 [fallback]。
String apkFileNameFromUrl(String url, {String fallback = 'download.apk'}) {
  final uri = Uri.tryParse(url.trim());
  final segments = uri?.pathSegments ?? const <String>[];
  if (segments.isEmpty) return fallback;
  // pathSegments 已经做过百分号解码，这里不再 decodeComponent（文件名里带 % 会抛）。
  final last = segments.last.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  if (last.toLowerCase().endsWith('.apk')) return last;
  return fallback;
}
