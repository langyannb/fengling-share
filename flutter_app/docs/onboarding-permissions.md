# 首次引导：权限检查 / 网盘缺失引导 / 外链弹窗

分支 `feat/onboarding`（基于 `feat/m3-pages`）。三条都是「用户第一次遇到」的引导，
不改动浏览、返回与主题。

## 一、首次打开引导开权限

- 位置：`lib/src/pages/permission_check_page.dart`。`PermissionOnboardingGate` 包在
  `PrivacyConsentGate` 的 child 外层（`app.dart`），所以顺序是
  **同意隐私政策 → 权限引导整页 → 主界面**。
- 只弹一次：走完或跳过都写 `permission_onboarding_done`（SharedPreferences）；
  之后启动直接进主界面。设置 → 通知与保活 →「权限检查」可重进同一个页面。
- 没有原生层（桌面 / 单测）时 `PermissionOnboardingGate` 直接放行，设置里的入口显示
  「当前平台没有需要检查的系统权限」。
- 允许跳过：「完成」和「跳过，稍后在设置里检查」都不会拦截，不给权限也能浏览与下载。

### 四项与对应系统页

| 项 | 状态来源 | 跳转 |
|---|---|---|
| 通知权限 | `permissions()` → `notifications` | Android 13+ 未授权先弹系统框（`ActivityCompat.requestPermissions(POST_NOTIFICATIONS)`）；已授权或低版本走 `ACTION_APP_NOTIFICATION_SETTINGS` |
| 安装未知应用 | `fengling/download` → `canInstall()`（API < 26 恒 true） | `ACTION_MANAGE_UNKNOWN_APP_SOURCES` + `package:` |
| 电池优化 | `permissions()` → `battery`（`isIgnoringBatteryOptimizations`） | `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`（`package:`），失败退 `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` |
| 自启动 | 没有公开 API，固定显示「需手动确认」 | 厂商自启动页（`AUTOSTART_PAGES`：华为 / 荣耀 / 小米 / OPPO / vivo / 三星…），失败退应用详情 |

**存储权限没有加**：下载走 `DownloadManager.setDestinationInExternalFilesDir(...)`，
落在本应用私有外部目录，任何 API 级别都不需要 `WRITE_EXTERNAL_STORAGE`；
加了只是多一条用不上、还要用户点的授权。

## 二、没装 UC 网盘时引导下载

- 判定点有两处，都走 `PackageManager`：
  1. 详情页点 `pan_type=uc` 的网盘链接时（`detail_page.dart`），先查再决定要不要加载页面；
  2. 内置浏览器收到 `uclink://` 时（`web_page.dart`）——UC 分享页会强制跳这个 scheme，
     其它入口（首页 banner、通知里的链接）也在这里兜住。
  弹的卡片是同一个 `missingAppDialog`（`browse/widgets/dialogs.dart`）。
- 包名（不猜，取自 UC 官网下载页的客户端配置 `pkgName:"com.UCMobile"`，并核对了真机
  上该包的 `versionName=19.3.2.1568` 与下载地址 302 到的 APK 同名版本）：
  - `com.UCMobile`（国内版，真机 / 测试机的 UC 都是它，声明了 `uclink`、`uclink2`、`ucweb`）
  - `com.UCMobile.intl`（国际版）
  - 任一装了就算已安装。Android 11+ 需要 `AndroidManifest.xml` 的 `<queries>` 声明这
    两个包，否则查询永远返回「没装」。
- 卡片文案：标题「需要 UC 网盘（UC 浏览器）」，正文说明链接要在它里面打开；
  按钮：取消 /「用系统浏览器打开」（打开当前网盘页面）/「下载 UC 网盘」。
- 主按钮把官方地址丢进**内置下载中心**（不跳系统浏览器）：
  `https://download.uc.cn/download/ucbrowser?ch=uc@gw_dl`，`DownloadManager` 跟随 302
  拿到当前最新 APK（实测跳到 `UCBrowser_V19.3.2.1568_...apk`），落盘名 `UC浏览器.apk`，
  MIME 用 `application/vnd.android.package-archive`；下载中心里点「安装」即走
  `FileProvider` + 未知来源权限（第 1 条已引导过）。
- 只给 UC 做安装引导：现有网盘里只有 UC 分享页会以自定义 scheme 强推 App；其它网盘
  （蓝奏 / 123 / 夸克等）仍按原逻辑在内置浏览器里打开，不猜它们的包名与下载地址。

## 三、外链弹窗不再显示长链接

`WebPage._confirmExternal`：只有标题 + 一句话 +（可选）域名，三个按钮
「取消 / 复制链接 / 打开」。

- 应用 scheme：标题「打开 UC 浏览器？」，正文「要离开风铃分享，用 UC 浏览器打开这个链接。」
  ——不再出现 `uclink://router?url=https%3A%2F%2F...` 那一长串。
- 域名只给 `http(s)` 的真域名（`externalLinkHost`）；自定义 scheme 的 authority
  （`uclink://router` 的 `router`）不是域名，不显示。
- 完整链接需要时用「复制链接」拿走。
- scheme 判定没动：`classifyLink` / `externalSchemes` 原样，只把 UC 的几个别名
  （`uclink2` / `ucweb` / `uc`）补进映射，与旧 Kotlin 版一致。

## Android 10 与 13+ 的差别（测试机 SEA-AL00 是 Android 10）

- 通知：Android 13+ 有 `POST_NOTIFICATIONS` 运行时权限，按钮「开启」弹系统框；
  Android 10 没有该权限，装了就是开的，按钮直接去通知设置页，`canRequestNotifications`
  原生返回 false。
- 安装未知应用：两者都有（API 26+），同一个 `ACTION_MANAGE_UNKNOWN_APP_SOURCES` 页。
- 电池优化：两者都有（API 23+），同一个申请忽略页。
- 自启动：都没有系统 API，都靠厂商页面。
- 包可见性：Android 10 不需要 `<queries>`，Android 11+ 必须，否则 UC 检测恒为「没装」。

## 测试与限制

- 单测：`test/browser/browser_rules_test.dart` 覆盖 UC scheme 映射、安装引导地址/包名、
  `externalLinkHost` 不把 authority 当域名；`test/download/download_controller_test.dart`
  的假实现补了 `isInstalled`。
- 华为测试机上已装 `com.UCMobile`（19.3.2.1568），所以「未装 UC」的卡片在它上面不会
  出现；要验这条需要一个没装 UC 的设备（或临时卸载 UC），不擅自卸用户的 App。
- 权限页的「自启动」只有入口没有状态，任何第三方都没法查询。
- 上机实测修掉的坑：下载中心的 `COLUMN_LOCAL_URI` 是百分号编码（中文文件名会变成
  `UC%E6%B5%8F%E8%A7%88%E5%99%A8.apk`），原来直接 `removePrefix("file://")` 得到
  不存在的路径，点安装只报「安装包不存在」。改为按 URI 解析（`Uri.parse(...).path`），
  列表与安装两处共用 `filePathOf`。
- 华为 EMUI 10 的「自启动」厂商页（`StartupNormalAppListActivity`）连 shell 都被
  `HwActivityManagerService` 拦，跳转按设计退到应用详情页；华为安装器在「继续安装」
  之后还有自己的「正在查验」流程，属于系统侧，不在本 App 范围内。
