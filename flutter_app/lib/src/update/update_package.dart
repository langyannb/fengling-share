import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../config/app_info.dart';
import '../models/version_info.dart';
import 'version_check.dart';

/// 设备架构没有对应安装包时的统一文案（设置页与测试共用）。
const String unsupportedAbiTitle = '当前设备架构暂无安装包';
const String unsupportedAbiMessage =
    '这个版本没有适配当前设备架构的安装包，可以到 GitHub Releases 手动选择。';
const String checksumMismatchMessage = '下载的安装包与服务器记录不一致，已删除，请重新下载。';
const String githubReleasesUrl =
    'https://github.com/langyannb/fengling-share/releases';

/// dart:ffi 的 ABI -> Android ABI 目录后缀（`lib/<这里>/`）；不认识的平台返回 null。
String? androidAbiName(Abi abi) => switch (abi) {
  Abi.androidArm64 => 'arm64-v8a',
  Abi.androidArm => 'armeabi-v7a',
  Abi.androidX64 => 'x86_64',
  _ => null,
};

/// 选包结果。[unsupported] 为 true 时不能退回 [VersionInfo.url]：那会下错架构。
class UpdateChoice {
  const UpdateChoice({
    this.url = '',
    this.abi = '',
    this.sizeBytes,
    this.sha256,
    this.unsupported = false,
  });

  final String url;
  final String abi;
  final int? sizeBytes;
  final String? sha256;
  final bool unsupported;

  bool get hasUrl => url.trim().isNotEmpty;
}

/// apks 缺失 -> 旧 url；有匹配项 -> 该项；有 apks 但无匹配 -> unsupported。
UpdateChoice chooseUpdatePackage(VersionInfo info, {String? abi}) {
  final apks = info.apks;
  if (apks == null) return UpdateChoice(url: info.url.trim());
  final current = abi ?? androidAbiName(Abi.current());
  if (current != null) {
    for (final apk in apks) {
      if (apk.abi == current) {
        return UpdateChoice(
          url: apk.url.trim(),
          abi: apk.abi,
          sizeBytes: apk.size,
          sha256: apk.sha256,
        );
      }
    }
  }
  return const UpdateChoice(unsupported: true);
}

/// 强制更新：后台 `force_update=1`，或 config.json 的 `min_app_version` 已高于
/// 当前版本。`force_update` 只在服务端确实有更新时生效，避免同版本一直挡住用户。
bool isForceUpdate(VersionInfo? info, {required bool minVersionExceeded}) {
  if (minVersionExceeded) return true;
  return info != null &&
      info.forceUpdate == 1 &&
      isNewerVersion(latest: info.version, current: appVersionName);
}

/// 流式计算文件 SHA-256；传输是 HTTP，下载后只能靠它发现坏包。
Future<String> sha256OfFile(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}

bool sha256Matches({required String actual, required String expected}) =>
    actual.trim().toLowerCase() == expected.trim().toLowerCase();

/// 校验失败时删掉落盘文件；DownloadManager.remove 在部分 ROM 上只删记录不删文件。
Future<void> deleteDownloadedFile(String path) async {
  if (path.trim().isEmpty) return;
  try {
    await File(path).delete();
  } catch (_) {
    // 文件已经不在了（或没有权限）就保持原状，错误由调用方的提示承接。
  }
}
