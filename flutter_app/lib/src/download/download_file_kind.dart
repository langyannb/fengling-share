/// 下载完成后能拿它干什么：按 MIME 分组，MIME 不可用时按后缀兜底。
///
/// 记录里的 `Content-Type` 是下载时探到的，比后缀可信（网盘链接常带签名
/// query、文件名还可能被改写），所以永远先看 MIME。
library;

enum DownloadFileKind { image, video, archive, document, apk, other }

const _archiveMimes = <String>{
  'application/zip',
  'application/x-zip-compressed',
  'application/x-rar-compressed',
  'application/vnd.rar',
  'application/x-7z-compressed',
  'application/x-tar',
  'application/gzip',
  'application/x-gzip',
  'application/x-bzip2',
  'application/x-xz',
  'application/zstd',
  'application/x-apple-diskimage',
};
const _documentMimes = <String>{
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/epub+zip',
  'application/rtf',
  'text/plain',
  'text/markdown',
  'text/csv',
};

const _imageExts = <String>{
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'avif', 'heic', 'heif', 'ico',
  'tif', 'tiff',
};
const _videoExts = <String>{
  'mp4', 'mkv', 'avi', 'mov', 'webm', 'm4v', '3gp', 'flv', 'ts', 'm3u8',
};
const _archiveExts = <String>{
  'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'zst', 'iso',
};
const _documentExts = <String>{
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'md', 'csv',
  'rtf', 'epub', 'mobi', 'azw3',
};

/// 后缀 -> MIME，只收会出现在下载中心的常见格式；推不出就交给系统挑（`*/*`）。
const _mimeByExt = <String, String>{
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'avif': 'image/avif',
  'heic': 'image/heic',
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mkv': 'video/x-matroska',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
  'avi': 'video/x-msvideo',
  '3gp': 'video/3gpp',
  'm3u8': 'application/x-mpegurl',
  'zip': 'application/zip',
  'rar': 'application/vnd.rar',
  '7z': 'application/x-7z-compressed',
  'tar': 'application/x-tar',
  'gz': 'application/gzip',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx':
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'epub': 'application/epub+zip',
};

/// Content-Type 可能是 `image/png; charset=utf-8`，只取分号前的小写媒体类型。
String _mediaTypeOf(String mimeType) =>
    mimeType.split(';').first.trim().toLowerCase();

String _extensionOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) return '';
  return fileName.substring(dot + 1).toLowerCase();
}

DownloadFileKind downloadFileKindOf({
  required String mimeType,
  required String fileName,
}) {
  final mime = _mediaTypeOf(mimeType);
  if (mime == 'application/vnd.android.package-archive') {
    return DownloadFileKind.apk;
  }
  final ext = _extensionOf(fileName);
  if (ext == 'apk') return DownloadFileKind.apk;
  if (mime.startsWith('image/')) return DownloadFileKind.image;
  if (mime.startsWith('video/')) return DownloadFileKind.video;
  if (_archiveMimes.contains(mime)) return DownloadFileKind.archive;
  if (_documentMimes.contains(mime)) return DownloadFileKind.document;
  if (_imageExts.contains(ext)) return DownloadFileKind.image;
  if (_videoExts.contains(ext)) return DownloadFileKind.video;
  if (_archiveExts.contains(ext)) return DownloadFileKind.archive;
  if (_documentExts.contains(ext)) return DownloadFileKind.document;
  return DownloadFileKind.other;
}

/// 打开文件时给系统的 MIME：记录里的 Content-Type 优先；`octet-stream`
/// 或空值按后缀推，推不出用 `*/*` 让系统自己匹配。
String openMimeTypeOf({required String mimeType, required String fileName}) {
  final mime = _mediaTypeOf(mimeType);
  if (mime.isNotEmpty && mime != 'application/octet-stream') return mime;
  return _mimeByExt[_extensionOf(fileName)] ?? '*/*';
}
