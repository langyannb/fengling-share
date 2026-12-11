# M4-3：旧数据一次性迁移

范围：老用户覆盖升级后，设置与下载记录不丢。新增 Dart 迁移器，原生 `DownloadBridge`
改读迁移后的新结构；**不碰** M4-1 的 `realtime/`、`transport/`，不改页面业务逻辑。

> **状态：代码、单测、CI、真机（PHK110）已完成。**
> 仓库里旧版 XML 已不存在（`/data/data/com.fengling.share/shared_prefs` 只剩 Flutter
> 侧文件），真机验证用「按旧格式构造的旧数据」完成，见下文「真机验证」。

## 旧数据来源（两处对照）

### 1. 旧 Kotlin 代码里的 `getSharedPreferences`

| 文件 | SharedPreferences 文件名 | 内容 |
|---|---|---|
| `data/Settings.kt` | `fengling_settings` | 主题、UI 开关、版本缓存、公告去重、通知开关、引导节流 |
| `data/DownloadManager.kt` | `fengling_downloads`（key `tasks`） | 下载任务 JSON 数组 |
| `data/UserStore.kt` | `fengling_user` | token / user / recent_accounts / account_vault |
| `data/StreamCursor.kt` | `fls_stream_cursor` | `sse_last_pm_id` / `sse_last_group_id` / `sse_owner_uid` |
| `data/Outbox.kt` | `fengling_outbox`（key `pending`） | 未确认发送的消息队列 |
| `receiver/ServiceRestartReceiver.kt` | `svc_restart`（key `attempts`） | 后台服务连续拉起次数 |

全仓 `grep getSharedPreferences` 只有这 6 处，没有 `PreferenceManager` 或其它文件。
`app/src/main/kotlin/` 之外的 Compose UI 全部通过 `Settings` 单例读写，不存在运行时
另造 key 的路径。

### 2. 设备上的 XML

本机 PHK110（`com.fengling.share`）现存：

```
AwOriginVisitLoggerPrefs.xml
FlutterSharedPreferences.xml      ← 新版 Flutter 侧（含 M2/M3 已迁入的 flutter.theme_*）
WebViewChromiumPrefs.xml
fls_native_session.xml
fls_stream_cursor.xml
flutter_image_picker_shared_preference.xml
```

旧版三个文件（`fengling_settings` / `fengling_downloads` / `fengling_user`）已不在，
Flutter 侧 `flutter.theme_color=amber`、`legacy_auth_migrated=true` 说明 M2/M3 当年
确实从旧文件迁过；旧文件在此后（覆盖安装/清理）消失。因此本次以代码清单为准，
真机验证按旧格式重建这三个文件（见「真机验证」）。

## 迁移清单

判定口径：**必须迁移** = 丢了用户会痛且新版会用到；**只读** = 每次启动读一次也可接受
（写明理由）；**不迁移** = 新版没有消费方，或迁了会复活已失效状态。

| 旧文件 / key | 新位置 | 处理 | 理由 |
|---|---|---|---|
| `fengling_settings.theme_mode` | `flutter.theme_mode` | **迁移** | 明暗模式，用户选择 |
| `fengling_settings.theme_color` | `flutter.theme_color` | **迁移** | 预置主题色，旧枚举值同名 |
| `fengling_settings.custom_color` | `flutter.custom_color` | **迁移** | 自定义种子色（ARGB long → int） |
| `fengling_settings.palette_style` | `flutter.palette_style` | **迁移** | 旧枚举名与新 `storageName` 完全一致 |
| `fengling_settings.color_spec` | `flutter.color_spec` | **迁移** | `V2021`/`V2025` 一致 |
| `fengling_settings.enable_blur` | `flutter.enable_blur` | **迁移** | 新版玻璃模式读它 |
| `fengling_downloads.tasks` | `flutter.legacy_download_tasks` | **迁移** | 旧任务 JSON → 新结构；`RUNNING/PENDING`→`paused`，`DONE` 但文件不在→`failed` +「文件已丢失」 |
| `fengling_settings.floating_bottom_bar` | — | 不迁移 | 新版没有悬浮底栏开关 |
| `fengling_settings.glass_bottom_bar` | — | 不迁移 | 同上；玻璃档位走新 `theme_glass_quality` |
| `fengling_settings.predictive_back` | — | 不迁移 | 新版无此开关 |
| `fengling_settings.anim_list_enter` / `anim_page_switch` / `anim_sheet_spring` / `anim_progress_smooth` | — | 不迁移 | 新版无动效开关，迁进死值只会误导排查 |
| `fengling_settings.msg_service_on` | — | 不迁移 | 新版常驻服务由 M4-1 管理、没有用户开关；改它会越界到不许碰的实时通道 |
| `fengling_settings.notify_group_all` | — | 不迁移 | 新版通知范围由服务端 muted + 系统权限决定，无本地开关 |
| `fengling_settings.perm_guide_ts` / `keepalive_guide_shown` | — | 不迁移 | 一次性引导，新版 M4-2 有独立流程；迁旧时间戳反而提前抑制新引导 |
| `fengling_settings.latest_version` / `latest_version_url` / `update_checked_at` | — | 不迁移 | 纯缓存，新版每次进设置页查服务端 |
| `fengling_settings.notice_hidden_*` / `notice_shown_*` | — | 不迁移 | 旧版公告「今日不再提示」逻辑，新版没有该弹窗 |
| `fengling_user.token` / `user` / `recent_accounts` / `account_vault` | 已有 | **不重复迁移** | M3b 的 `legacy_auth_migrated` 已处理；再迁会把已登出的会话复活 |
| `fls_stream_cursor.sse_last_*` | `flutter.ws_pm_id` 等 | **不重复迁移** | M4-1 `RealtimeCursorStore.migrateLegacy` 已处理 |
| `fengling_outbox.pending` | — | 不迁移 | 旧账号的待发消息；迁后自动补发会打扰用户，且可能用旧登录态发出去 |
| `svc_restart.attempts` | — | 不迁移 | 运行期重试计数，新进程从 0 开始是正确语义 |

主题的结论：**M2 原本是「只读」**——每次启动调一次 `native.legacyPrefs`，只在
Flutter 侧缺 key 时补写，不改旧文件；M4-3 把它并进一次性迁移，写
`legacy_migration_version` 后不再读旧文件。旧文件依旧保留（回滚用）。

## 实现

| 文件 | 改动 |
|---|---|
| `lib/src/config/legacy_migration.dart` | 新增。版本标记、主题+下载一起迁、下载 JSON 规范化、失败摘要 |
| `lib/src/theme/theme_settings.dart` | 拆出 `importLegacyValues`（返回写入项数）；`importLegacy` 行为不变，供旧调用/测试 |
| `lib/src/bootstrap.dart` | 主题的每次启动 `importLegacy()` 换成 `LegacyMigration.run()` |
| `lib/src/pages/about_page.dart` | 「旧版数据迁移」只读区块，显示 `legacy_migration_summary` |
| `android/.../DownloadBridge.kt` | `legacyTasks` 先读 `FlutterSharedPreferences` 的 `flutter.legacy_download_tasks`；版本标记 <1 或读取失败才回退旧文件；两分支文案统一为「文件已丢失」 |

流程（`bootstrap`，任何一步失败都不阻塞首帧）：

```
SharedPreferences.getInstance()
  → M3b 登录态迁移（不动）
  → M4-1 游标迁移（不动）
  → LegacyMigration.run
      version >= 1 ? 直接返回
      themeSource.read() + downloadsSource.read()
      （两者都 null = 通道完全不可用 → 不写标记，下次重试）
      → importLegacyValues（只补空 key）
      → normalizeLegacyDownloads → 写 legacy_download_tasks
      → 写 summary → 写 version
      异常：只写「未完成，下次启动重试」，不写 version
```

幂等与回滚：

- 版本标记只在全部写完后落；中途抛异常则下次启动整段重跑。
- 主题写入只补空 key，重跑不覆盖用户新改的值；下载 JSON 每次按旧文件重新生成，
  结果确定。
- 旧 `fengling_settings` / `fengling_downloads` 从不删除、不写回。
- 原生读不到 Flutter prefs（版本未写、类型损坏、迁移失败）时回退旧文件，
  下载中心不会因为迁移坏掉。

`FlutterSharedPreferences` + `flutter.` 前缀是 `shared_preferences_android` 的落盘
格式；两边常量（`legacy_download_tasks`、`legacy_migration_version`）已在代码注释里
互相指认，改一边必须改另一边。

## 单测

`test/config/legacy_migration_test.dart`（8 条）：

- 主题 4 项 + 下载 4 条一起迁移：`DONE` 文件在→`done` 原路径；`DONE` 文件不在→
  `failed`/「文件已丢失」；`RUNNING`→`paused`；`PAUSED` 保留
- 版本已写 → 0 次通道调用
- 旧数据为空（通道可用、没有 key）→ 不写下载 key、仍写版本
- 旧通道完全读不到 → 不算完成、无版本标记、下次重试
- 坏 JSON / 元素不是对象 / 空文件名 / 字符串数字 → 跳过坏条目或容错，不抛
- 通道抛异常 → `completed=false`、无版本标记、摘要含「下次启动重试」；下次成功
- 重跑不覆盖已改主题值，但仍补空 key

既有 `test/theme/theme_settings_test.dart`、`test/config/migration_test.dart` 未改，
继续覆盖主题逐 key 映射与 M3b 登录态迁移。

## 真机验证（PHK110 / Android 16）

CI：run `47819015678`（`feat/m4-migration`，commit `6fc2bec`），`flutter analyze`
**13 issues**（全部是 `realtime/ws_connection.dart` 等既有 info，本批新增文件 0 条；
workflow 的 analyze 步骤本来就 `continue-on-error` 且首次跑就不拦），`flutter test`
**318 passed**，debug/release APK 均构建成功。

设备上按旧 Kotlin 格式写入 `fengling_settings.xml`（dark / purple / RAINBOW / V2025 /
`enable_blur=false` / 4 个新版不用的 UI 开关）与 `fengling_downloads.xml`（4 条：
文件在的 `DONE`、文件不在的 `DONE`、`RUNNING`、`PAUSED`），并清掉 Flutter 侧
`flutter.theme_*` 与 `legacy_migration*`（保留 token/user），再用 CI release 包
（run `47813655137` 的 artifact，app 代码与最终 head 相同）覆盖安装。

迁移后的 `FlutterSharedPreferences.xml`：

```
flutter.theme_mode=dark          flutter.theme_color=purple
flutter.palette_style=RAINBOW    flutter.color_spec=V2025
flutter.enable_blur=false        flutter.custom_color=4286345215
flutter.legacy_download_tasks=[4 条，status: done/failed/paused/paused，
  error「文件已丢失」，legacy:true]
flutter.legacy_migration_version=1
flutter.legacy_migration_summary=v1 完成：下载记录 4 条（1 条文件已丢失）；主题设置 6 项
```

| 场景 | 证据 |
|---|---|
| 下载中心：4 条旧记录、RUNNING→已暂停、丢失文件「失败：文件已丢失」、文件在的可安装 | `docs/screenshots/m4-3-downloads.png` |
| 主题页：深色 / 彩虹 / V2025 / 种子色 `#7C4DFF`（旧 `theme_color=purple`） | `docs/screenshots/m4-3-theme.png` |
| 玻璃：`启用玻璃（enable_blur）` 关闭，`glassMode=off`（旧 `enable_blur=false`） | `docs/screenshots/m4-3-theme-glass.png` |
| 关于页「旧版数据迁移」：`v1 完成：下载记录 4 条（1 条文件已丢失）；主题设置 6 项` | `docs/screenshots/m4-3-about.png` |

另外验证：

- 旧 `fengling_settings.xml` / `fengling_downloads.xml` 迁移后仍在，mtime 未变（未写回）。
- `force-stop` 再启动：`legacy_migration_version=1`、摘要不变，未重跑（幂等）。
- 恢复原始备份后再启动：无旧文件 → `v1 完成：未发现旧版下载记录；主题设置 0 项`，
  主题回到用户原值
  `amber/light`，不崩、不覆盖。
- 覆盖安装后第一次启动曾出现 `主题设置 0 项`，原因是旧进程未真正被杀、M2 的
  `importLegacy` 抢先写入主题值；`force-stop` 后标准首次启动为 6 项。真机升级路径
  （安装即杀进程）不会经过该脏状态。

## 未覆盖项

- 真实旧包设备（红米 M2104K10AC）离线；真机用的是按旧 Kotlin 序列化格式构造的数据，
  覆盖了 6 个主题 key 与 4 种下载状态，但没有在「旧版实际运行过的 prefs」上再跑一遍。
- 下载记录里「安装」按钮沿用 M3e 结论（同包名 FileProvider），本批只确认按钮出现，
  未实际点下去装包。
- 迁移器不处理多用户 / 工作资料（`/data/user/N`），与旧版单用户前提一致。
