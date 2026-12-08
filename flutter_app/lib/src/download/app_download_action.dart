import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../models/app_item.dart';
import '../models/pan_link.dart';
import 'apk_link.dart';
import 'download_providers.dart';

/// 列表行「安装」的结果：UI 只认这三档，具体文案也由这里给。
enum AppDownloadOutcome { started, noDirectLink, failed }

class AppDownloadResult {
  const AppDownloadResult(this.outcome, this.message);

  final AppDownloadOutcome outcome;
  final String message;
}

/// 列表行的下载动作：`app_detail` → APK 直链 → `link_click` → 入队下载中心。
///
/// detail 页里有一段同样的私有实现（`_PanLinkCard._downloadApk`），这份是给
/// 列表行用的；两条路由独立，detail 页以后可以切过来。
///
/// shortcut: 行内只有「正在取链接」的忙碌态，没有下载进度与「已装」。
/// `DownloadTask` 不带 appId/packageName，按文件名反查不可靠；原生任务带上
/// 包名后再做行内进度、下载完变「安装」。也不处理整合包/多版本，拿不到
/// 直链就让用户进详情页。
Future<AppDownloadResult> startAppDownload(WidgetRef ref, AppItem item) async {
  try {
    final detail = await ref.read(appDetailProvider(item.id).future);
    final link = preferredApkLink(detail.panLinks);
    if (link == null) {
      return const AppDownloadResult(
        AppDownloadOutcome.noDirectLink,
        '这个软件没有直链安装包，点开详情页看下载方式。',
      );
    }
    final api = ref.read(fenglingApiProvider);
    final target = await api.linkClick(link.id);
    final url = target.url.isNotEmpty ? target.url : link.url;
    if (!isApkLink(url)) {
      return const AppDownloadResult(
        AppDownloadOutcome.noDirectLink,
        '这个软件没有直链安装包，点开详情页看下载方式。',
      );
    }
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

/// 挑一条链接去解析：优先本身就是 `.apk` 的那条，没有就拿第一条
/// （服务端常存中转地址，`link_click` 才返回真实文件）。
PanLink? preferredApkLink(List<PanLink> links) {
  for (final link in links) {
    if (isApkLink(link.url)) return link;
  }
  return links.isEmpty ? null : links.first;
}
