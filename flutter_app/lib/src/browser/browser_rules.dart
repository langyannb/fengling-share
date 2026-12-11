/// 内置浏览器的全部判断都在这里：地址展示、链接意图、返回、进度、工具栏可见性。
/// 页面只做状态搬运，规则可以直接测。
library;

import 'dart:convert';

import '../download/apk_link.dart';

/// 非 http(s) 链接归属的应用名（旧版 ExternalJumpDialog 的子集，不要删项）。
const externalSchemes = <String, String>{
  'uclink': 'UC 浏览器',
  'uclink2': 'UC 浏览器',
  'ucbrowser': 'UC 浏览器',
  'ucweb': 'UC 浏览器',
  'uc': 'UC 浏览器',
  'weixin': '微信',
  'wechat': '微信',
  'mqq': 'QQ',
  'mqqapi': 'QQ',
  'mqqwpa': 'QQ',
  'mqqopensdkapi': 'QQ',
  'alipay': '支付宝',
  'alipays': '支付宝',
  'taobao': '淘宝',
  'bilibili': '哔哩哔哩',
  'baiduboxapp': '百度',
  'thunder': '迅雷',
  'mailto': '电子邮件',
  'tel': '电话',
  'sms': '短信',
};

/// 页面自己该加载的 scheme：http(s) 与页面内联内容，其余一律交系统。
const _internalSchemes = {
  'http',
  'https',
  'about',
  'data',
  'blob',
  'javascript',
};

/// 明确的下载后缀：命中就直接进下载中心，不用再问服务器。
///
/// 这里只收「常见」的，不是白名单：没命中不等于不能下——后缀不明的链接会先发
/// HEAD 看 `Content-Type`，不是 HTML 就按文件处理（[BrowserLinkKind.probe]）。
const downloadEndings = {
  // 安装包
  '.apk', '.apks', '.xapk', '.exe', '.msi', '.dmg', '.pkg', '.ipa',
  '.deb', '.rpm', '.appimage',
  // 压缩包与镜像
  '.zip', '.rar', '.7z', '.tar', '.gz', '.tgz', '.bz2', '.xz', '.zst',
  '.iso', '.torrent',
  // 图片
  '.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.avif', '.heic',
  '.ico', '.tif', '.tiff',
  // 文档
  '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt',
  '.md', '.csv', '.rtf', '.epub', '.mobi', '.azw3',
  // 音视频；H5 播放器的播放列表与分片也算文件，别丢给 WebView 硬啃
  '.mp3', '.m4a', '.aac', '.flac', '.wav', '.ogg', '.opus', '.mp4',
  '.m4v', '.mkv', '.avi', '.mov', '.wmv', '.flv', '.webm', '.ts', '.m3u8',
  // 字体
  '.ttf', '.otf', '.woff', '.woff2',
};

/// 明确的网页后缀：这些直接当网页加载，不问服务器。
const _webPageEndings = {
  '.html', '.htm', '.xhtml', '.shtml',
  '.php', '.asp', '.aspx', '.jsp', '.jspx', '.do',
};

/// 安装包的 MIME；下载中心按它给「安装」按钮。
const apkMime = 'application/vnd.android.package-archive';

/// 紧凑地址栏要显示的东西。
class BrowserAddress {
  const BrowserAddress({
    required this.url,
    required this.host,
    required this.secure,
  });

  factory BrowserAddress.of(String url) {
    final scheme = (Uri.tryParse(url.trim())?.scheme ?? '').toLowerCase();
    return BrowserAddress(
      url: url,
      host: displayHostOf(url),
      secure: scheme == 'https',
    );
  }

  final String url;
  final String host;

  /// https 才显示锁；http 显示警示。
  final bool secure;

  /// 地址栏文案：域名优先，非 http(s) 的页面退回整条 URL。
  String get label => host.isNotEmpty ? host : (url.isEmpty ? '加载中…' : url);
}

/// 域名。真实可注册域名要公共后缀表，不为它加依赖，只去掉 `www.`。
String displayHostOf(String url) {
  final host = Uri.tryParse(url.trim())?.host ?? '';
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// 链接意图：页面自己加载 / APK 进下载中心 / 其它文件 / 先问服务器再定 /
/// 交某个应用 / 未知 scheme。
enum BrowserLinkKind { navigate, apk, download, probe, externalApp, otherScheme }

class BrowserLink {
  const BrowserLink(this.kind, [this.appName = '']);

  final BrowserLinkKind kind;

  /// [BrowserLinkKind.externalApp] 时是要拉起的应用名。
  final String appName;
}

/// 是不是下载链接：只看 path 后缀，忽略 query 与大小写。
bool isDownloadLink(String url) {
  final path = (Uri.tryParse(url.trim())?.path ?? '').toLowerCase();
  return downloadEndings.any(path.endsWith);
}

/// 是不是明确的网页（带网页后缀）。没有后缀不算网页：那种要先问服务器。
bool isWebPageLink(String url) {
  final path = (Uri.tryParse(url.trim())?.path ?? '').toLowerCase();
  return _webPageEndings.any(path.endsWith);
}

/// `Content-Type` 的媒体类型：去掉 charset 部分，小写。
String mediaTypeOf(String? contentType) =>
    (contentType ?? '').split(';').first.trim().toLowerCase();

/// HEAD 回来的结论：当网页，还是当文件。
enum ProbeIntent { page, download }

/// HEAD 的结论。判断不了时返回 null（超时、4xx/5xx、服务器没给类型），
/// 调用方照网页加载——工具栏还有「下载此页」兜底，别把一个网页盖死。
///
/// 只有 HTML 算网页：图片、文档、音视频、octet-stream 都是文件。
ProbeIntent? headIntentOf({required int? statusCode, String? contentType}) {
  if (statusCode == null || statusCode >= 400) return null;
  final type = mediaTypeOf(contentType);
  if (type.isEmpty) return null;
  return type.startsWith('text/html') || type.startsWith('application/xhtml')
      ? ProbeIntent.page
      : ProbeIntent.download;
}

/// 这个链接是不是安装包：看后缀，或看 HEAD 回来的类型（无后缀的直链）。
bool isInstallableFile({required String url, String? mimeType}) =>
    isApkLink(url) || mediaTypeOf(mimeType) == apkMime;

/// HEAD 拿到的头，够判类型与起名。
class HeadInfo {
  const HeadInfo({required this.statusCode, this.contentType, this.disposition});

  final int statusCode;
  final String? contentType;
  final String? disposition;

  String get mimeType => mediaTypeOf(contentType);
}

/// 落盘文件名：`Content-Disposition` 的文件名优先（见 [fileNameFromDisposition]），
/// 其次 URL 末段；名字没有后缀时按 MIME 补一个，最后才用 [fallback]。
String downloadFileNameOf(
  String url, {
  String? disposition,
  String? mimeType,
  String fallback = 'download',
}) {
  final fromHeader = fileNameFromDisposition(disposition);
  final fromUrl = _lastPathSegmentOf(url);
  final name = sanitizeFileName(fromHeader ?? fromUrl ?? '');
  if (name.isEmpty) return fallback;
  if (name.contains('.')) return name;
  final extension = extensionOfMime(mimeType);
  return extension == null ? name : '$name$extension';
}

/// 从 `Content-Disposition` 取文件名：先 RFC 5987 的 `filename*`（自带编码，
/// 中文名不会乱），再 `filename=`（http 包按 latin-1 读头，中文要还原一次）。
String? fileNameFromDisposition(String? header) {
  if (header == null || header.isEmpty) return null;
  final extended = RegExp(
    r"filename\*\s*=\s*([^']*)'[^']*'([^;]+)",
    caseSensitive: false,
  ).firstMatch(header);
  if (extended != null) {
    final decoded = _percentDecode(extended.group(2)!.trim());
    if (decoded.isNotEmpty) return decoded;
  }
  final plain =
      RegExp(
        r'filename\s*=\s*"([^"]*)"',
        caseSensitive: false,
      ).firstMatch(header) ??
      RegExp(r'filename\s*=\s*([^;]+)', caseSensitive: false).firstMatch(header);
  final raw = plain?.group(1)?.trim();
  if (raw == null || raw.isEmpty) return null;
  return _decodeHeaderText(raw);
}

/// 文件名里不能出现的字符换成下划线，并砍掉路径部分（别让 `../` 跑出下载目录）。
String sanitizeFileName(String name) => name
    .split(RegExp(r'[\\/]'))
    .last
    .replaceAll(RegExp(r'[\x00-\x1F:*?"<>|]'), '_')
    .trim();

/// MIME 到后缀；对不上返回 null（不猜）。
String? extensionOfMime(String? mimeType) =>
    _mimeExtensions[mediaTypeOf(mimeType)];

const _mimeExtensions = {
  'image/jpeg': '.jpg',
  'image/png': '.png',
  'image/gif': '.gif',
  'image/webp': '.webp',
  'image/bmp': '.bmp',
  'image/avif': '.avif',
  'application/pdf': '.pdf',
  'application/zip': '.zip',
  'application/json': '.json',
  apkMime: '.apk',
  'audio/mpeg': '.mp3',
  'audio/mp4': '.m4a',
  'audio/aac': '.aac',
  'video/mp4': '.mp4',
  'video/webm': '.webm',
  'video/quicktime': '.mov',
  'text/plain': '.txt',
};

String? _lastPathSegmentOf(String url) {
  final segments = Uri.tryParse(url.trim())?.pathSegments ?? const <String>[];
  return segments.isEmpty ? null : segments.last;
}

String _percentDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

/// 头是按 latin-1 读出来的：服务器发的 UTF-8 中文名会变成一串乱码字节，
/// 这里按拉丁字节拼回 UTF-8；拼不出来（本来就是 ASCII 或非法序列）就原样返回。
String _decodeHeaderText(String value) {
  try {
    return utf8.decode(latin1.encode(value));
  } catch (_) {
    return value;
  }
}

BrowserLink classifyLink(String url) {
  final uri = Uri.tryParse(url.trim());
  final scheme = (uri?.scheme ?? '').toLowerCase();
  if (scheme.isEmpty) return const BrowserLink(BrowserLinkKind.navigate);
  if (scheme == 'http' || scheme == 'https') {
    if (isApkLink(url)) return const BrowserLink(BrowserLinkKind.apk);
    if (isDownloadLink(url)) return const BrowserLink(BrowserLinkKind.download);
    if (isWebPageLink(url)) return const BrowserLink(BrowserLinkKind.navigate);
    // 后缀不明（没有后缀，或不在常见表里）：先 HEAD 问类型再定。
    return const BrowserLink(BrowserLinkKind.probe);
  }
  if (_internalSchemes.contains(scheme)) {
    return const BrowserLink(BrowserLinkKind.navigate);
  }
  final app = externalSchemes[scheme];
  if (app != null) return BrowserLink(BrowserLinkKind.externalApp, app);
  return const BrowserLink(BrowserLinkKind.otherScheme);
}

/// 链接的 scheme，小写；取不到返回空串。
String schemeOf(String url) =>
    (Uri.tryParse(url.trim())?.scheme ?? '').toLowerCase();

/// 外链弹窗里显示的地址：只有 http(s) 才有真域名。
///
/// 自定义 scheme 的 authority（`uclink://router` 的 `router`）不是域名，
/// 显示出来只会误导，所以一律不显示；完整 URL 需要时再复制。
String externalLinkHost(String url) {
  final scheme = schemeOf(url);
  if (scheme != 'http' && scheme != 'https') return '';
  return displayHostOf(url);
}

/// 需要某个外部 App 才能打开的外链：应用没装时引导去下载。
///
/// 只有确认过包名与官方下载地址的才登记，不猜（其余 scheme 仍是原来的确认弹窗）。
class ExternalAppInstall {
  const ExternalAppInstall({
    required this.title,
    required this.shortName,
    required this.packages,
    required this.apkUrl,
    required this.fileName,
  });

  /// 对话框与下载任务里显示的应用名。
  final String title;

  /// 按钮上的短名（「下载 UC 网盘」）。
  final String shortName;

  /// 其中任意一个包名装了就算已安装（国内版 / 国际版包名不同）。
  final List<String> packages;

  /// 官方地址，DownloadManager 会跟随 302 拿到当前最新 APK，不会过期成死链。
  final String apkUrl;
  final String fileName;
}

/// UC 网盘：分享页会强制唤起 `uclink://`，由 UC 浏览器（含网盘）处理。
///
/// 包名取自 UC 官网下载页的客户端配置（`pkgName:"com.UCMobile"`），国际版是
/// `com.UCMobile.intl`；下载地址是官网下载按钮的同一个 302 入口，实测跳到
/// `UCBrowser_V19.3.2.1568_...apk`，与真机上已装的版本号一致。
const ucBrowserInstall = ExternalAppInstall(
  title: 'UC 网盘（UC 浏览器）',
  shortName: 'UC 网盘',
  packages: ['com.UCMobile', 'com.UCMobile.intl'],
  apkUrl: 'https://download.uc.cn/download/ucbrowser?ch=uc@gw_dl',
  fileName: 'UC浏览器.apk',
);

/// 该链接要的 App 没装时怎么引导；null 表示不做安装检测（按原样弹确认框）。
ExternalAppInstall? installGuideFor(String url) => switch (schemeOf(url)) {
  'uclink' || 'uclink2' || 'ucbrowser' || 'ucweb' || 'uc' => ucBrowserInstall,
  _ => null,
};

/// 外链（`uclink://` 这类）最终做了什么。
enum ExternalOpenAction {
  /// 已经交给系统拉起来了。
  opened,

  /// 拉不起来，且确认没装：引导去下载那个 App。
  installGuide,

  /// 拉不起来，但没有可靠的「没装」证据：只提示没有应用能打开。
  noApp,
}

/// 外链的处理顺序：**先真拉一次**，拉起来了就结束；没拉起来才谈提示。
///
/// 反过来（先查包名再决定）会把「未下载」变成默认分支：Android 11+ 的包可见性
/// 覆盖不到时，`getApplicationInfo` 抛 NameNotFound，已装的 UC 也被判成没装，
/// 用户明明装了却只看到引导下载。
ExternalOpenAction externalOpenActionOf({
  required bool launched,
  required bool hasInstallGuide,
  required bool installed,
}) {
  if (launched) return ExternalOpenAction.opened;
  return hasInstallGuide && !installed
      ? ExternalOpenAction.installGuide
      : ExternalOpenAction.noApp;
}

/// 系统返回能做的两件事，按网页有没有历史选。
///
/// 上一轮做过「返回一律关浏览器」，被用户推翻了：返回键在网页里应该先退网页，
/// 退到没有上一级才关页面回分享库。左上角 × 不是返回，仍然直接关。
enum BrowserBackAction { goBackInPage, closeBrowser }

/// 系统返回该做什么：网页还有历史就退网页，失败页与没有历史时关掉回原页。
///
/// 历史要现问 WebView（`canGoBack()`），不能用缓存值：`onPageFinished` 只在
/// 文档加载完成时同步一次，网盘页在页面内跳转（pushState，不换文档）时缓存还
/// 是加载时的旧值，按它判断会把「还有上一级」的网页当成到头，直接关掉浏览器。
BrowserBackAction backActionOf({
  required bool canGoBack,
  required bool failed,
}) => canGoBack && !failed
    ? BrowserBackAction.goBackInPage
    : BrowserBackAction.closeBrowser;

/// 浏览器外壳状态。页面持有一份，测试直接构造。
class BrowserChrome {
  const BrowserChrome({
    this.progress = 0,
    this.canGoBack = false,
    this.canGoForward = false,
    this.scrollable = false,
    this.error,
  });

  /// 0..100，来自 `NavigationDelegate.onProgress`。
  final int progress;
  final bool canGoBack;
  final bool canGoForward;

  /// 页面比视口长（加载完成时用 JS 量一次，滚动中不再改，避免 WebView 反复重排）。
  final bool scrollable;

  /// 主文档打不开时的文案，null 表示正常。
  final String? error;

  bool get failed => error != null;
  bool get loading => !failed && progress < 100;

  /// 还没画出第一屏：用轻量加载态盖住空白。
  bool get booting => !failed && progress < 10;

  double get fraction => progress.clamp(0, 100) / 100;

  /// 底部工具栏只在用得上时出现：能后退/前进，或者页面比屏幕长。
  bool get showToolbar => !failed && (canGoBack || canGoForward || scrollable);

  /// 网页内后退：底部工具栏按钮用它。
  bool get canGoBackInPage => canGoBack && !failed;

  BrowserChrome copyWith({
    int? progress,
    bool? canGoBack,
    bool? canGoForward,
    bool? scrollable,
  }) => BrowserChrome(
    progress: progress ?? this.progress,
    canGoBack: canGoBack ?? this.canGoBack,
    canGoForward: canGoForward ?? this.canGoForward,
    scrollable: scrollable ?? this.scrollable,
    error: error,
  );

  /// 主文档失败：进度收尾，错误页顶掉网页。
  BrowserChrome withError(String message) => BrowserChrome(
    canGoBack: canGoBack,
    canGoForward: canGoForward,
    scrollable: scrollable,
    error: message,
  );

  /// 重新加载：清错误，从 0 重新走进度。
  BrowserChrome restarted() => BrowserChrome(
    canGoBack: canGoBack,
    canGoForward: canGoForward,
    scrollable: scrollable,
  );
}

/// 页面是否比视口长（`runJavaScriptReturningResult` 的表达式）。
const scrollableProbe =
    'document.documentElement.scrollHeight > window.innerHeight + 1';

/// 空白页探针：`[正文长度, 文档高度, 视口高度, HTML 长度]`。
const blankProbe =
    'document.body?[document.body.innerText.length,'
    'document.documentElement.scrollHeight,window.innerHeight,'
    'document.body.innerHTML.length]:[-1,-1,-1,-1]';

/// 探针结果是不是「空白页」：正文一个字都没有，HTML 也短得像空壳。
///
/// 布局塌陷不是这个形状（DOM 有内容、正文非空，只是高度 0），所以这里只认
/// 真空白：站点返回了空文档，或者页面脚本没跑起来。调用方据此给「重试」，
/// 别让用户对着白屏干等。
bool blankFromProbe(Object? raw) {
  final numbers = RegExp(r'-?\d+')
      .allMatches(raw?.toString() ?? '')
      .map((match) => int.tryParse(match.group(0)!) ?? 0)
      .toList();
  if (numbers.length < 4) return false;
  return numbers[0] <= 0 && numbers[3] < 2000;
}

/// 探测结果各平台回 bool / 'true' / 1，统一成 bool。
bool scrollableFromProbe(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  final text = raw?.toString().replaceAll('"', '').trim().toLowerCase();
  return text == 'true' || text == '1';
}

/// 去掉 WebView 的 `; wv` 与 `Version/4.0`，并保证 `Mobile` 只出现一次。
///
/// 部分网盘按 UA 判定「不是浏览器」后返回残缺页面；旧版 WebViewScreen 同样处理过。
String browserUserAgentOf(String userAgent) {
  final ua = userAgent
      .replaceAll('; wv', '')
      .replaceAll(' Version/4.0', '')
      .replaceAll('Version/4.0 ', '')
      .replaceAll('Version/4.0', '')
      .replaceAll('  ', ' ')
      .trim();
  return ua.contains('Mobile') ? ua : '$ua Mobile';
}
