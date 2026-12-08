# 内置浏览器重构（web_page）

范围：`flutter_app/lib/src/pages/web_page.dart`（页面外壳）、
`flutter_app/lib/src/browser/browser_rules.dart`（全部纯规则）、
`flutter_app/test/browser/browser_rules_test.dart`（单测）。
不动 `app_dock.dart` / `shell_page.dart` / `settings_page.dart`，不引新依赖。

## 一、返回行为

用户要求：**不管网页还能不能后退，系统返回键和左上角关闭都直接关掉浏览器，回到分享库**
（进浏览器时所在的页面）。

实现方式：

1. **没有可绕的 WebView 默认后退。** `webview_flutter` 的 Android 平台视图不注册
   `OnBackPressedCallback`，硬件返回由 Activity 交给 Flutter 的返回栈，所以按下返回
   就是 `Navigator` 弹掉浏览器这一层 —— 这正是要的结果。
   旧 Kotlin 版（`ui/browser/WebViewScreen.kt`）相反：它自己注册
   `BackHandler(enabled = canGoBack) { webView.goBack() }`，返回键先退网页。
2. **不在任何地方调用 `goBack()` 响应返回。** 页面的 `_close()` 只有
   `Navigator.of(context).maybePop()`，左上角 × 走它；网页内后退只挂在底部工具栏
   的「后退」按钮上。
3. **规则被固定成纯函数**：`BrowserChrome.backAction` 恒为
   `BrowserBackAction.closeBrowser`，`canGoBack` 只影响工具栏按钮是否可点
   （`BrowserChrome.canGoBackInPage`）。`browser_rules_test.dart` 里
   「能后退时系统返回仍然关闭浏览器」这一条专门钉住它，防止以后有人把历史后退
   加回返回键。
4. **回到原处**：浏览器是 `prism.BaseNavigator.push` 的普通路由，分享库那一页
   留在返回栈下面，不重建、不丢滚动位置；关闭即回到进入前的页面与滚动位置。
   页面里没有做额外的滚动记录（不需要，也没有 replace 路由）。

## 二、外壳结构

- **顶部栏**（`PageBar`，新增 `titleWidget` 放自绘标题）：
  - 左：× 关闭（`Glyphs.close`）。
  - 中：紧凑地址栏 —— `https` 显示锁、`http` 显示警示三角，只显示域名
    （去掉开头的 `www.`，见 `displayHostOf`），点一下展开完整 URL 面板。
  - 右：刷新。
  - 栏下 2dp 进度条：`prism.LinearProgressIndicator(value:)`，跟 `onProgress` 走，
    加载完就消失（占位高度固定 2dp，不跳）。
- **完整 URL 面板**（`_UrlPanel`，覆盖在网页上方，不挤压 WebView）：
  可选中全文 + 「复制链接」+「系统浏览器」。
- **底部工具栏**（`_BrowserToolbar`）：后退 / 前进 / 刷新 / 在系统浏览器打开 /
  复制链接。**只在用得上时出现**：`BrowserChrome.showToolbar` =
  能后退、能前进、或页面比视口长（加载完成时用 JS 量一次
  `documentElement.scrollHeight > innerHeight`，滚动过程中不再切换，避免 WebView
  反复重排）。出现时 WebView 让出一截，跟手机浏览器收放工具栏一致；不叠在网页上。
- **加载态**：进度 < 10 时用 `prism.ActivityIndicator.page()` 盖住空白（页面提交后
  就撤，不挡已画出来的内容）；主文档失败用 `ErrorState` + 重试，不再白屏。
  另外接了 `onHttpError`（只认主文档自己的 4xx/5xx，子资源 404 不打扰）与
`onWebResourceError`（只有主框架算）。

## 三、下载识别规则

`classifyLink(url)` 返回五种意图：

| 意图 | 判定 | 处理 |
|---|---|---|
| `navigate` | `http(s)` 且 path 不是下载后缀；或 `about/data/blob/javascript` | 页面自己加载 |
| `apk` | `http(s)` 且 path 以 `.apk` 结尾（忽略 query） | 确认后进下载中心（`application/vnd.android.package-archive`，带 `referer` = 当前页防网盘防盗链） |
| `download` | `http(s)` 且 path 以 `.apk/.apks/.xapk/.zip/.rar/.7z/.exe/.ipa/.dmg/.torrent` 结尾 | 确认后进下载中心，落盘名取 URL 末段（`downloadFileNameOf`） |
| `externalApp` | 命中 `externalSchemes`（mqqapi/weixin/alipay/uclink/mailto/tel…） | 沿用旧版确认弹窗，确认后 `launchUrl` |
| `otherScheme` | 其它 scheme（`intent:`、`ftp:` …） | 确认「用浏览器打开」，确认后交系统 |

只看 URL，**看不到 `Content-Disposition`**：`webview_flutter` 没有 DownloadListener
（旧 Kotlin 版有 `setDownloadListener`，能从响应头取文件名与 MIME）。要补需要自定义
平台视图，本批不做，代码里留了 `shortcut:` 注释。

## 四、与旧版的差异

| # | 旧 Kotlin `WebViewScreen` | 现在 |
|---|---|---|
| 1 | 返回键有历史就 `goBack()`，退完才回 App | 返回键/× 一律关浏览器；网页后退只在工具栏 |
| 2 | 顶栏是标题 + 右上角 ⋯ 菜单（复制/浏览器/刷新/下载管理） | 地址栏（域名 + 锁）+ 刷新 + 关闭，链接操作下到底部工具栏与 URL 面板 |
| 3 | 底部只有一条提取码浮层 | 底部工具栏按需出现；提取码卡片保留在网页上方 |
| 4 | 下载走 `setDownloadListener`，能拿 Content-Disposition / MIME / Content-Length | 只能按 URL 后缀判断（**回归点**）；识别到的全部进下载中心，落盘名与 MIME 从 URL 末段推 |
| 5 | 失败只在整页盖一层文字 + 重试 | `ErrorState`（卡片 + 重试），另接 HTTP 状态码 |
| 6 | 无骨架/首屏态，空白等加载 | 首屏轻量加载态 + 2dp 进度条 |
| 7 | 每次进入新建并 `destroy()` WebView，`clearHistory()` | 每个路由一个 `WebViewController`，随路由销毁；不手动 clearHistory（初始历史本来就空） |
| 8 | 伪装 UA（去 `; wv` / `Version/4.0`，补一次 `Mobile`） | 保留，同样在首次 `loadRequest` 之前设置（`browserUserAgentOf`） |
| 9 | 多窗口 `onCreateWindow`（`window.open` 承接）、文件选择器、摄像头/定位授权 | 未接（`webview_flutter` 需平台侧实现；本批不做，列在这里） |
| 10 | 强制关闭系统深色反色（API 33 `setAlgorithmicDarkeningAllowed(false)`） | `webview_flutter` 未暴露该开关，网页跟随系统（`prefers-color-scheme`）；外壳用主题色，WebView 底色设为页面底色，换页不闪白 |
| 11 | 混合内容 `MIXED_CONTENT_ALWAYS_ALLOW`、多窗口、缩放控件、播放手势等 WebSettings | `webview_flutter` 跨平台 API 未暴露，走平台默认 |
| 12 | 反爬挑战页（TADs PoW）检测与重载重试、布局塌陷注入脚本 | 未移植（都是站点特定补丁，不是浏览器功能） |

## 五、安全

- 首屏只加载 `http(s)`（调用方传入的就是 http(s) 链接）；导航时非 `http(s)` 一律
  不交给 WebView，按 `classifyLink` 确认后交系统。
- `javascriptMode` 仍是 `unrestricted`：网盘（蓝奏 / 123 / 夸克）没有 JS 就不能用，
  关掉等于打不开；它只作用于本页这一个 WebView 实例，且页面来源受上一条限制。
  `about/data/blob` 这些内联 scheme 放行是页面自身行为（验证码、图片预览）需要。

## 六、测试

`test/browser/browser_rules_test.dart`（纯规则，不需要 WebView 平台实现）：

- 地址栏：去 `www.`、https 锁 / http 警示、无域名与空 URL 的退路；
- 下载：`.apk` 忽略 query、其它后缀、`?file=a.zip` 不算下载、落盘名取 URL 末段；
- 外链 scheme：微信 / QQ / 支付宝 / mailto / tel 的映射，`intent:` / `ftp:` 归 unknown；
- 进度：0 → 加载中 + 首屏态，40 → 只有加载中，100 → 结束；越界钳到 0..1；
- 外壳：工具栏出现条件（能后退/前进/可滚），失败收尾进度并隐藏工具栏，
  重新加载清错误保留历史，`copyWith` 不误清错误；
- **返回：`canGoBack` 为 true 时 `backAction` 仍是关闭**；
- JS 滚动探测结果（bool / 1 / `"true"`）与 UA 规整。

页面本身没有 widget 测试：`WebViewController()` 在测试环境没有平台实现，测不到；
返回规则已由上面的状态机覆盖。

## 七、验证

- `flutter analyze --no-fatal-infos`：CI 的 `flutter-analyze-gate`，warning/error 为 0；
- `flutter test`：全量 + 本批新增；
- 真机：装包后从详情页/首页/通知进浏览器，验证「返回键直接回原页面」「工具栏按需
  出现」「APK 直链进下载中心」「失败可重试」。
