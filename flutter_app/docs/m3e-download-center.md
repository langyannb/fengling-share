# M3e：设置补全与下载中心

范围：设置页补版本检查 / 存储占用 / 开源许可；新增下载中心（系统 `DownloadManager` +
`FileProvider` 安装 APK）；详情页与内置浏览器的 APK 直链改走下载中心。不改后端，不碰
`lib/src/pages/group/`、`pm_*`、`notifications_page`、`lottery_page`，不动 M4 的前台服务。

> **状态：代码、单测、CI 已完成；本批未装真机。**
> 设备电量约 10%、未充电且锁屏，按要求不安装、不截图。原生代码只能靠 CI 的
> Flutter Android 编译验证，下载/安装/权限引导的运行时行为尚未在真机确认。

## 原生侧改动清单

| 文件 | 改动 |
|---|---|
| `android/app/src/main/kotlin/com/fengling/share/DownloadBridge.kt` | 新增。`MethodChannel("fengling/download")`：`list` / `enqueue` / `cancel` / `remove` / `install` / `canInstall` / `openInstallSettings` / `storage`；注册 `ACTION_DOWNLOAD_COMPLETE` 广播，完成时回调 `downloadComplete` |
| `MainActivity.kt` | `configureFlutterEngine` 里注册 bridge；`onDestroy` 反注册 |
| `AndroidManifest.xml` | 新增 `REQUEST_INSTALL_PACKAGES`；新增 `FileProvider`（authority `${applicationId}.fileprovider`） |
| `res/xml/file_paths.xml` | 新增。暴露 `external-files-path ... path="Download/"`，即 `DownloadManager.setDestinationInExternalFilesDir` 的落地目录 |
| `app/build.gradle.kts` | 显式声明 `androidx.core:core-ktx`（FileProvider 的来源；不依赖 embedding 的传递依赖） |

没有新增前台服务、通知渠道或保活逻辑；完成通知用系统 `DownloadManager` 自带的
`VISIBILITY_VISIBLE_NOTIFY_COMPLETED`，M4 再做应用自己的通知。

## 下载中心数据流

```
Dart DownloadController (ChangeNotifier, 1s 轮询)
  └─ DownloadPlatform → MethodChannel("fengling/download")
       └─ DownloadBridge → DownloadManager / FileProvider / SharedPreferences(旧记录)
```

- 列表：`DownloadManager.Query()` 只返回本 App 的任务；状态折成
  `pending/running/paused/done/failed`。失败原因按 `COLUMN_REASON` 翻成中文，不回传 URL。
- 速度：Dart 每秒对比两次 `downloadedBytes`（`speedBytesPerSecond`），省一条原生接口。
- 轮询只在下载中心页面打开时进行（`startPolling`/`stopPolling`）；完成广播到达时刷新一次。
- 暂停/继续：`DownloadManager.pauseDownload/resumeDownload` 是 `@hide`，targetSdk 37 编译期就
  不存在（CI 首次 APK 编译就是这么红的）。所以「暂停」= 停掉系统任务并在 controller 里留一条
  本地记录，「继续」= 用同一 URL 重新入队。**没有断点续传，继续从 0 开始**；本地暂停记录只在
  本次进程内有效，重启 App 后消失。系统自己的 `STATUS_PAUSED`（等网络重试）照常映射成「已暂停」。

## 版本比较

`lib/src/update/version_check.dart`：按 `.` 分段、每段取前导数字、缺段补 0。

| 比较 | 结果 |
|---|---|
| `1.1.29` vs `1.1.30` | 旧 |
| `1.1.30` vs `1.2.0` | 旧 |
| `1.1` vs `1.1.0` | 相同 |
| `1.1.9` vs `1.1.10` | 旧（按数值，不按字符串） |
| `v1.2.0` vs `1.1.29` | 新 |

只有服务端 `version.version` 比 `appVersionName` 大才显示「发现新版本」；相同或更旧不打扰。
`appVersionName/appVersionCode` 在 `lib/src/config/app_info.dart`，单测会读 `pubspec.yaml` 比对，
忘了同步会红。

## 安装前置条件

`installGateFor(task, canInstall)` 的三种结果：

| 结果 | 条件 | 页面行为 |
|---|---|---|
| `notReady` | 任务为空 / 未完成 / 文件路径为空 | 提示「下载完成后才能安装」 |
| `needPermission` | 已完成，但 `canRequestPackageInstalls()` 为 false | 确认后跳 `ACTION_MANAGE_UNKNOWN_APP_SOURCES` |
| `ready` | 已完成且已允许未知来源 | `FileProvider.getUriForFile` + `ACTION_VIEW` + `application/vnd.android.package-archive` |

`install` 原生方法会再检查一次权限（可能在页面检查后被撤销），返回
`ok / need_permission / error`，Dart 按结果提示。

## 旧版下载记录

旧版 Kotlin 客户端把任务写在 `SharedPreferences("fengling_downloads").tasks`（JSON 数组，
字段同旧 `DownloadTask`）。M4-3 起由 `LegacyMigration` 一次性规范化到
`flutter.legacy_download_tasks`（`status`/`legacy` 等新字段）；原生侧优先读这份新结构
（`legacy_migration_version >= 1` 时），迁移未完成才回退旧文件。列表里标「旧版记录」，
只允许「安装」（文件还在时），不提供暂停/取消/删除，也不写回旧 key。
映射与判定见 `docs/m4-3-migration.md`。

旧记录里 `DONE` 但文件已不存在的，显示为失败并注明「文件已丢失」。

## 触发点

- 详情页：`link_click` 换回真实地址后，`isApkLink(url)` 为真就确认一次并加入下载中心；
  其它链接仍进内置浏览器。
- 内置浏览器：主文档跳转命中 `.apk` 时进下载中心；`.apks/.xapk/.zip/...` 仍交系统浏览器。
- 设置页版本区块：新版本「下载」按钮把 `version.url` 加入同一个下载中心，然后打开下载中心。

## 已知限制

- 系统 `DownloadManager` 带不上 `Referer`，防盗链网盘（蓝奏云等）的直链可能 403；旧版自研
  下载器就是为此存在。本批按要求只用系统下载。
- APK 直链判断只看 URL 后缀，没有接 `WebView` 的 `DownloadListener`；网盘二次跳转后的真实
  下载请求仍由系统浏览器接手。
- 旧版记录只读；没有「清空旧记录」入口（避免改旧 JSON 结构）。
- 下载目录里的文件不会被设置页「清理」删除，需在下载中心逐条删除。
- 真机未验证：安装器能否拉起、未知来源引导页在 ColorOS 上的实际落点、旧版记录在真实旧数据
  上的解析结果。
- 暂停/继续不是真正的断点续传（见上）；要真暂停得换回自研下载器，那是 M4 之后的取舍。

## 打开下载的文件（feat/fileopen）

下载中心不再只有「安装/删除」：已完成的任务按类型给主按钮，所有非 APK 文件都走
`FileProvider` 的 `content://` + MIME，不用 `file://`。

| 类型 | 主按钮 | 行为 |
|---|---|---|
| 图片 `image/*` | 查看 | 应用内全屏看图：`InteractiveViewer` 双指缩放，`PageView` 左右翻同一批已下载图片 |
| 视频 `video/*` | 播放 | 应用内 `video_player`（本地文件）；格式不支持时提示改用其他应用 |
| 压缩包 / 文档 / 其它 | 用其他应用打开 | `ACTION_VIEW` + `FileProvider`，由系统「打开方式」选解压/阅读工具 |
| APK | 安装 | 原逻辑不变（中文名路径仍按 URI 解析） |

- 分类在 `lib/src/download/download_file_kind.dart`：MIME 优先（下载时记的 `Content-Type`），
  空值或 `application/octet-stream` 才按后缀推；打开时给的 MIME 用 `openMimeTypeOf`。
- 原生 `open`（`DownloadBridge.kt`）：`path` 用于旧版记录（它的 id 不在 `DownloadManager` 里），
  没有就用任务 id 查文件；`startActivity` 抛异常 = 系统里没有能打开它的应用，返回 false，
  页面提示「系统里没有能打开它的应用」。
- 长按已完成的任务有同样的菜单：查看/播放/安装、用其他应用打开（图片/视频）、删除。
- 列表缩略图：图片用 `Image.file(cacheWidth: 88)` 解 2 倍宽的缩略图，不解原图；
  压缩包/文档/视频用 Cupertino 类型图标（视频不抽帧，避免为每行起一个解码器）。
