/// 内置浏览器的全部判断都在这里：地址展示、链接意图、返回、进度、工具栏可见性。
/// 页面只做状态搬运，规则可以直接测。
library;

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

/// 下载意图的后缀；命中就进下载中心，`.apk` 额外带安装包 MIME。
const downloadEndings = {
  '.apk',
  '.apks',
  '.xapk',
  '.zip',
  '.rar',
  '.7z',
  '.exe',
  '.ipa',
  '.dmg',
  '.torrent',
};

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

/// 链接意图：页面自己加载 / APK 进下载中心 / 其它文件 / 交某个应用 / 未知 scheme。
enum BrowserLinkKind { navigate, apk, download, externalApp, otherScheme }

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

/// 下载落盘用的文件名：取 URL 最后一段，替换掉非法字符；取不到用 [fallback]。
String downloadFileNameOf(String url, {String fallback = 'download'}) {
  final segments = Uri.tryParse(url.trim())?.pathSegments ?? const <String>[];
  if (segments.isEmpty) return fallback;
  final name = segments.last.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return name.isEmpty ? fallback : name;
}

BrowserLink classifyLink(String url) {
  final uri = Uri.tryParse(url.trim());
  final scheme = (uri?.scheme ?? '').toLowerCase();
  if (scheme.isEmpty) return const BrowserLink(BrowserLinkKind.navigate);
  if (scheme == 'http' || scheme == 'https') {
    if (isApkLink(url)) return const BrowserLink(BrowserLinkKind.apk);
    if (isDownloadLink(url)) return const BrowserLink(BrowserLinkKind.download);
    return const BrowserLink(BrowserLinkKind.navigate);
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

/// 详情页的 `pan_type` 对应的安装引导：点网盘链接时就能提前判断，
/// 不用等 UC 分享页加载完再跳 `uclink://`。其它网盘没有确认过包名，不猜。
ExternalAppInstall? installGuideForPanType(String panType) =>
    panType.trim().toLowerCase() == 'uc' ? ucBrowserInstall : null;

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
