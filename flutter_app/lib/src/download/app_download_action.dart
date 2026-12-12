import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../config/server_config.dart';
import '../models/app_item.dart';
import 'apk_link.dart';
import 'download_providers.dart';

/// 列表行「安装」的结果。
enum AppDownloadOutcome { started, failed }

class AppDownloadResult {
  const AppDownloadResult(this.outcome, this.message);

  final AppDownloadOutcome outcome;
  final String message;
}

/// 列表项自带的 APK 直链（后端 `apk_url`）。没有、或不是 `.apk` 就当没有：
/// 列表行这时显示「获取」，点进详情页由那里的网盘/下载链接处理。
String? directApkUrl(AppItem item) {
  final url = item.apkUrl?.trim() ?? '';
  return isApkLink(url) ? url : null;
}

/// 列表行直接入队：链接已经在列表数据里，不再拉 `app_detail`。
///
/// 站点现在 95 个 app 全是网盘分享（没有 `apk_url`），所以这条路平时不触发；
/// 后端补上直链字段后，按钮自动从「获取」变回「安装」。
Future<AppDownloadResult> startAppDownload(WidgetRef ref, AppItem item) async {
  if (ServerConfig.config.features.downloadRequiresLogin &&
      !ref.read(authSessionProvider).isSignedIn) {
    return const AppDownloadResult(
      AppDownloadOutcome.failed,
      '登录后才能下载，请先在「我的」登录。',
    );
  }
  final url = directApkUrl(item);
  if (url == null) {
    return const AppDownloadResult(
      AppDownloadOutcome.failed,
      '这个软件没有直链安装包，点开详情页看下载方式。',
    );
  }
  try {
    await ref.read(downloadControllerProvider).enqueue(
      url: url,
      fileName: apkFileNameFromUrl(url, fallback: '${item.name}.apk'),
      mimeType: 'application/vnd.android.package-archive',
      title: item.name,
    );
    return const AppDownloadResult(
      AppDownloadOutcome.started,
      '安装包在后台下载，完成后在「下载中心」点安装。',
    );
  } catch (error) {
    return AppDownloadResult(AppDownloadOutcome.failed, messageOf(error));
  }
}
