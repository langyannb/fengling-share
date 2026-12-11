# M4：后台保活与系统通知（设计稿，已实现）

范围：读旧 Kotlin 保活层的实现、核对它在 Flutter 工程里的存活情况、定桥接方案、
给分期实施建议。写作时不写实现；实现已在 M4-1 落地（见附录 A 与
`flutter_app/android/app/src/main/kotlin/com/fengling/share/`），Dart 侧入口是
`lib/src/realtime/native_realtime_gateway.dart`。

> **状态：设计已实现，2026-12-08 更新。**
> §1–§2 的“现状”是写作时（2026-11）的核对结果，用来说明为什么需要搬迁，**不是当前代码状态**。
> M4-1 之后 Flutter 工程已包含 `service/`、`receiver/`、`transport/RealtimeHub.kt` 与
> `native_realtime_gateway.dart`，manifest 也已声明前台服务、通知权限与开机恢复。
> 关于 ROM 行为的说法来自旧代码注释里已记录的真机结论（1.1.1 / 1.1.2 两轮），不是新测。

---

## 0. 结论摘要

1. **写作时：旧原生保活层没有随 Flutter 工程带过来。** `flutter_app/android/app/src/main/kotlin/`
   当时只有 `MainActivity.kt`（保活无关）和 `DownloadBridge.kt`（M3e 下载）；
   `AndroidManifest.xml` 里没有任何 service / receiver / `POST_NOTIFICATIONS` / 通知渠道声明。
   覆盖安装 Flutter 包之后，旧版的 `MessageService` 及三个 receiver 就随旧 APK 一起消失了。
   M4-1 之后这些组件已搬入 Flutter 工程，见附录 A。
2. **所以（写作时）现状不是「Flutter 不知道原生保活的状态」，而是「原生保活根本不在」。**
   写作时后台的行为是：`WsConnection.setAppActive(false)` 直接断开，后台零连接、零通知；
   回到前台重连。当时的工作量主体是**把旧层搬进 flutter_app/android**，桥只是最后一段。
   M4-1 之后 Android 上由原生 `MessageService` 持有唯一连接，Dart 通过
   `NativeRealtimeGateway` 收发；桌面 / 单测仍退回 Dart 直连。
3. **桥接定案：单一连接，长在原生侧。** Dart 的 `WsConnection` 在 Android 上不再 dial，
   收发都走通道（EventChannel 下行、MethodChannel 上行）。两条并行连接会重复 fanout、
   抢游标、抢 outbox，收益为零。
4. **一个必须提前知道的坑：`targetSdk` 34 → 37**。旧版 `targetSdk = 34`，`dataSync`
   前台服务没有时长限制；Flutter 工程是 `targetSdk = 37`，Android 15+ 对
   `dataSync` 类型的前台服务有 **24 小时内累计 6 小时** 的硬限制，超时后系统会回调
   `Service.onTimeout()`，不停服务就会被 ANR/杀进程。旧版「一条常驻连接 + 一条常驻通知」
   的体验在 targetSdk 37 上**无法原样复刻**。选项与建议见 §4.2。

---

## 1. 旧 Kotlin 保活层盘点

源码根：`app/src/main/kotlin/com/fengling/share/`。

### 1.1 组件与职责

| 组件 | 类型 | 职责 | 启动/触发时机 | 耗电特征 |
|---|---|---|---|---|
| `service/MessageService.kt` (604 行) | 前台服务，`foregroundServiceType="dataSync"`，`stopWithTask="false"`，`START_STICKY` | WS 长连接的**唯一持有者**；事件先转发 `MessageStream` 总线，再按前后台决定弹不弹通知；维护 15 分钟 JobScheduler、重启闹钟、守护心跳 | `MainActivity.onCreate`、`MainScreen` 的 `LaunchedEffect(foreground, hasToken)`、`NotifySettingsScreen` 开关、`BootReceiver`、`ServiceRestartReceiver`、`KeepAliveReceiver`、`MessageJobService`（全部幂等） | 一条 TCP + 应用层 `ping`（服务端 `heartbeat_sec=15s`）+ OkHttp `pingInterval(15s)`；常驻通知 |
| `receiver/KeepAliveReceiver.kt` (148 行) | 一次性精确闹钟，约 **120s** 自续期，`ELAPSED_REALTIME_WAKEUP` | 三重闸门（已登录 + 开关开 + 用户没主动停）；服务不在跑 → 拉起；服务在跑但 180s 内无任何 WS 数据 → `requestReconnect`；**每 tick 都做一次 HTTP 补拉** | `MessageService.onCreate` 先排一次，之后每次 tick 结尾自续期 | **耗电主力**：每天约 720 次唤醒 + 每次 2 个 HTTP 请求（pm_conversations / social_groups）；doze 下系统放宽到约 9 分钟一次 |
| `receiver/ServiceRestartReceiver.kt` (132 行) | 广播 receiver，显式 PendingIntent，requestCode 1001 | 服务销毁后 3s 拉回；拉起后 30s 复查一次，最多连续 3 次，计数写 `svc_restart` SP（跨进程存活），超限交给 JobService | `MessageService.onDestroy` / `onTaskRemoved` 排闹钟；`KeepAliveReceiver` 拉起服务后也排一次复查 | 低：只在异常路径触发 |
| `service/MessageJobService.kt` (47 行) | `JobService`，`setPeriodic(15min)` + `setPersisted(true)`，jobId 1002 | 最后一道兜底：进程被直接杀（`onDestroy` 没跑）时也能把服务叫回来；重启手机后仍有效 | 服务启动时注册，**从不 cancel**，自己判断「服务在跑就什么都不做」 | 低：15 分钟一次空转判断 |
| `receiver/BootReceiver.kt` (44 行) | 广播 receiver，导出 | 开机 / 应用更新后恢复服务 | `BOOT_COMPLETED`、`LOCKED_BOOT_COMPLETED`、`QUICKBOOT_POWERON`、`MY_PACKAGE_REPLACED` | 无 |
| `service/MessageNotifier.kt` (206 行) | 通知单例 | 渠道创建 + 三类通知（常驻 / 私聊 / 群）；通知 id 规则；点通知带 `open_pm_conv` / `open_group` extra | 服务收到事件、补拉发现遗漏 | 无 |
| `service/MessageCatchUp.kt` (176 行) | HTTP 补拉 | 拉会话列表 + 群列表，和 `StreamCursor` 比大小，补弹漏掉的通知；游标为 0 时只建基线不重放 | 服务连接前（首连 / 上次没连上）、守护心跳每 tick | 每次 2 个 HTTP |
| `data/StreamCursor.kt` | 游标 | `fls_stream_cursor` SP 里 `sse_last_pm_id` / `sse_last_group_id` / owner uid；只增不减；换账号归零 | 收到事件 / 补拉后推进 | 无 |
| `data/WsSocket.kt` (220 行) | 发送侧 | 保存已连接的 OkHttp `WebSocket`，供页面发文本并等 ack；`ack` / `read` / `typing` 信号流；`hello.features` 决定能力开关 | `ApiClient.streamMessagesWs` 的 `onOpen` attach | 无 |
| `data/Outbox.kt` | 幂等队列 | `client_msg_id` 待确认队列，重连后按序补发，收到 ack 才删 | 连接恢复时 flush | 无 |
| `data/AppState.kt` | 进程内状态 | `foreground`（MainActivity onResume/onPause 写）、`serviceStoppedByUser`（用户主动停才置位） | — | 无 |
| `utils/NotifySound.kt` | 前台提示音 | 前台时由页面播放系统默认通知铃声，1.5s 内不叠加 | 页面订阅 `MessageStream` 时 | 无 |
| `data/DownloadNotifier.kt` | 通知 | 旧版自研下载器的进度渠道 `download_progress` | 旧版下载页 | M3e 已改用系统 `DownloadManager`，**不必搬** |

### 1.2 谁把服务拉起来（共 6 处，全部幂等）

`MainActivity.onCreate`（`msg_service_on` 开）、`MainScreen` 的
`LaunchedEffect(foreground, hasToken)`、`NotifySettingsScreen` 开关、
`BootReceiver`、`ServiceRestartReceiver`、`KeepAliveReceiver`、`MessageJobService`
（后四个都过「已登录 + 开关 + 非用户主动停」三重闸门）。

停止只有两处：`AccountScreen` 退出登录、`NotifySettingsScreen` 关开关；都先
`AppState.serviceStoppedByUser = true` 再 `stopService`。

### 1.3 与 WS 的连接方式

- 连接的建立与解析全在 `ApiClient.streamMessagesWs()`（OkHttp `WebSocketListener`），
  `MessageService` 只负责「连 → 断 → 指数退避 → 再连」的循环；
- 收到帧后 `WsSocket.attach()` 供发送侧复用同一条 socket，事件经 `MessageStream`
  这条应用内总线分发给页面；
- 游标：连接时带 `?pm_id=&group_id=`，`hello.cursor` 只在本地游标为 0 时采用；
  收到事件即推进（免打扰 / 自己发的一样推进）；
- 退避：1s→2s→4s→8s→16s→30s + 0–500ms 抖动，401 直接退到最长间隔；
- 前后台**不分连接**：进后台服务照连，只是由服务弹通知；前台不弹通知、页面自己响铃。

### 1.4 与 brief 的一处出入

brief 说「5 个 BroadcastReceiver」。实际是 **3 个声明式 receiver**
（`BootReceiver` / `KeepAliveReceiver` / `ServiceRestartReceiver`），M3e 的
`DownloadBridge` 里另有 1 个运行时注册的 `ACTION_DOWNLOAD_COMPLETE` 接收器。
没有第 4、5 个；网络状态变化、屏幕开关都没有监听。这一点影响「哪些资产值得搬」：
真正要搬的就是这三个 + 一个 JobService。

---

## 2. 现状核对（写作时，M4-1 前）

### 2.1 Flutter 工程里有什么（写作时）

| 检查项 | 结果 |
|---|---|
| `flutter_app/android/app/src/main/kotlin/com/fengling/share/` | 只有 `MainActivity.kt`、`DownloadBridge.kt` |
| service / receiver / JobService 声明 | **没有** |
| `POST_NOTIFICATIONS` / `FOREGROUND_SERVICE*` / `RECEIVE_BOOT_COMPLETED` | **没有**（manifest 只有 `INTERNET` + `REQUEST_INSTALL_PACKAGES`） |
| 通知渠道创建 | **没有**（`DownloadBridge` 注释里写着「通知渠道留到 M4」） |
| `flutter_local_notifications` 等通知插件 | **没有**（`pubspec.yaml` 无任何通知依赖） |
| `EventChannel` | **没有**，全工程只有 4 个 MethodChannel：`fengling/download`、`fengling/capability`、`fengling/dynamicColor`、`native.legacyPrefs` |
| 实时通道前后台行为 | `realtimeLifecycleProvider` → `onHide` 时 `setAppActive(false)`，**直接断开** |
| 安装包身份 | `applicationId = "com.fengling.share"`，与旧版相同，是覆盖升级 |

### 2.2 结论

- **写作时：旧保活层在 Flutter 版里是 0。** 覆盖安装那一刻旧版进程被杀、旧 service/receiver
  声明消失，之后既不会有前台服务、也不会有通知——连「状态」都不存在，谈不上让 Dart 读。
  这是当时需要搬迁的原因；M4-1 之后已补齐 `service/`、`receiver/`、`transport/`，见附录 A。
- 升级遗留物：旧版排下的 AlarmManager / JobScheduler（jobId 1002）里指向的组件已被删除，
  系统分发时找不到类，**不会崩溃也不会拉起任何东西**；但 JobScheduler 记录可能仍在系统里。
  M4 有原生代码时顺手 `JobScheduler.cancel(1002)` + 取消两个 PendingIntent 即可清干净
  （`PendingIntent.getBroadcast(..., FLAG_NO_CREATE)` → `cancel()`）。
- `SharedPreferences` 是**共享**的（同 applicationId）：旧文件 `fengling_user` /
  `fengling_settings` / `fls_stream_cursor` 还在。好处是开关默认值和游标可继承；
  坏处是**退出登录后旧文件里 token 仍在**——原生层绝不能从旧文件读 token
  （见 §3.5）。
- 当时发现的一处陈旧说法：`flutter_app/docs/m1-network.md` 与 `m1b-realtime.md` 都写
  「`native.legacyPrefs` 原生实现留到 M4」，但 `MainActivity` 里**已经实现**
  （读 `prefs`/`keys`，见 `configureFlutterEngine`）。这两处已在 2026-12-08 的文档清理中修正；
  本节保留记录，说明当时的核对依据。

---

## 3. 桥接设计

### 3.1 核心取舍：连接放原生，Dart 只做 UI

三个候选：

| 方案 | 说明 | 判定 |
|---|---|---|
| A. 两条连接并行（前台 Dart 连、后台原生连） | 前后台切换时交接 | ❌ 同一账号两路 fanout；游标两个写者；outbox 双份；切换窗口丢事件；代码量最大 |
| B. Dart 前台连、原生后台连，按 `foreground` 交接 | 看似省电 | ❌ 每次切后台都要断一次、重连一次、补拉一次；退避期间消息延迟；等于把旧版「不按前后台断连」的资产丢掉 |
| **C. 原生永远持有唯一连接，Dart 通过通道收发** | 前台后台同一路连接 | ✅ **选它** |

C 的理由：

1. **旧版的可靠性资产全部围绕「单一长连接 + 游标 + outbox」打磨**（退避、补拉、幂等补发），
   复制一份到 Dart 等于把两套状态机的边界对齐问题变成长期债。
2. **通知必须在后台由原生发**（Dart isolate 被冻结），而「发了通知的那条连接」和
   「Dart 看到的那条连接」如果是同一条，就不需要第二套去重/游标规则。
3. 延迟代价可忽略：事件多一跳 binder + isolate，同一个进程内（服务与 Flutter engine 同进程）
   是亚毫秒级；跨进程（若把服务放 `:keepalive`）也只有一次序列化。
4. **Dart 未来不需要 `flutter_local_notifications`**：通知、渠道、点击跳转全在原生，
   省一个插件与「插件后台 isolate 不可靠」的坑。
5. Dart 侧接线最少：`realtimeProviders` 换个实现即可，页面代码一行不改。

代价（必须承认）：**Dart 的 `WsConnection` 不再是唯一真源**，它的单测价值下降；
Android 上的即时性依赖原生进程活着。所以 `WsConnection` 保留为「桥不可用时的实现」
（桌面试跑、单测、未来 iOS），由工厂二选一，**永不并行**（断言放在工厂里：
`NativeBridge.isAvailable == true` 时构造 `WsConnection` 直接 `assert` 失败）。

### 3.2 三种状态谁负责

| 状态 | 连接 | 通知 | 谁在管 |
|---|---|---|---|
| 前台（Flutter 可见） | 原生那一条，**不断** | 原生**不弹**（`foreground=true`）；前台提示音由 Dart 决定 | 原生持有；Dart 订阅事件刷新 UI |
| 后台（Activity 不可见、进程活着） | 原生同一条 | 原生弹私聊/群通知，常驻通知显示「未读 N」 | 原生 |
| 被划掉 / 进程被杀 | 新进程里由 `START_STICKY`、重启闹钟（3s）、守护心跳（120s）、JobScheduler（15min）依次拉回 | 拉回前由守护心跳的 HTTP 补拉补弹；拉回后走 WS | 原生（无 Dart 参与） |

前台的判定不要再学旧版「Dart 告诉原生」：用 `Application.registerActivityLifecycleCallbacks`
数 `started` 计数（`onActivityStarted/Stopped`）比 `AppState.foreground` 更准，
也不怕 Flutter engine 与 Activity 生命周期不同步。Dart 仍可提供
`setForeground(bool)` 作为兜底（例如用户在系统弹窗里时），但不是主判定。

登录态：`start(token, userId)` 由 Dart 显式传入，原生**自己持久化**（§3.5）。
`stop()` 必须同时清原生 token —— 否则进程重启后会拿旧 token 继续连。

### 3.3 通道契约

命名沿用现有风格（`fengling/xxx`）。一进一出两条：

**EventChannel `fengling/realtime`** —— 原生 → Dart，负载是**服务端原始帧**加一个 `state`：

```text
{"type":"state","data":{"status":"connecting|connected|reconnecting|offline|unauthorized",
                        "attempt":0,"next_retry_ms":null}}
{"type":"hello","data":{...}}                     # 原样转发，Dart 只用来判断 features
{"type":"pm","data":{"conv_id":1,"id":123,"from_user":9,"nickname":"…",
                     "content":"…","image":"","video":"","created_at":"…","mine":false}}
{"type":"group","data":{"group_id":3,"id":456,"user_id":9,"nickname":"…","content":"…",
                        "image":"","video":"","msg_type":"text",
                        "at_me":0,"at_all":0,"muted":false,"group_name":"…"}}
{"type":"ack","data":{"client_msg_id":"…","id":456,"conv_id":0,"group_id":3,"created_at":"…"}}
{"type":"read","data":{"conv_id":0,"group_id":3,"user_id":9,"last_read_id":456}}
{"type":"typing","data":{"conv_id":0,"group_id":3,"user_id":9}}
{"type":"recall","data":{"message_id":456,"group_id":3,"conv_id":0,"user_id":9}}
{"type":"error","data":{"code":"…","msg":"…"}}
{"type":"notify_tap","data":{"pm_conv_id":0,"group_id":3}}   # 点通知进来时补发一次
```

为什么直接复用服务端帧：`lib/src/realtime/ws_protocol.dart` 已有全部解析器与字段兜底，
原生只做 `JSONObject` 透传 + 补 `mine`/`muted` 这类服务端逐人计算的字段，**不新增 schema**。
Dart 侧把 `EventChannel` 的 `dynamic` map 包一层 `WsFrame.fromMap` 就得到现有
`RealtimeEvent`，`realtimeEventsProvider` 与四个页面的订阅代码零改动。

**MethodChannel `fengling/realtime`** —— Dart → 原生：

| 方法 | 参数 | 返回 | 说明 |
|---|---|---|---|
| `start` | `{token, userId, endpoint}` | `{running:bool}` | 幂等；内部 `startForegroundService` |
| `stop` | `{}` | `null` | 用户主动停：置 `stoppedByUser`、清 token、停服务 |
| `status` | `{}` | `{running, connected, attempt, lastActivityAt, notificationsEnabled, batteryUnrestricted}` | 启动/回前台时对一次状态 |
| `send` | `{payload:{…}}`（= `OutgoingSend.toData()`） | `null` 或错误码 | 写入 socket；ack 仍从 EventChannel 回来 |
| `read` | `{convId?, groupId?, lastReadId}` | `null` | |
| `typing` | `{convId?, groupId?}` | `null` | |
| `cursor` | `{}` | `{pmId, groupId}` | 冷启动首屏补拉用 |
| `requestReconnect` | `{reason}` | `null` | 设置页「重连」/网络恢复 |
| `setNotifyOptions` | `{groupAll:bool}` | `null` | 对应旧 `notify_group_all` |
| `permissions` | `{}` | `{notifications, battery, canRequestNotifications}` | |
| `openSettings` | `{target:"notifications|battery|autoStart|appDetails"}` | `{opened:bool}` | 复用旧 `PermissionHelper` 的厂商跳转表 |
| `playForegroundSound` | `{}` | `null` | 可选：前台提示音统一在原生（旧 `NotifySound` 的 1.5s 限流） |

`send` 不返回 ack：ack 走事件流，与现有 `Outbox` 的「写进队列 → 等 ack → 删」完全一致。
Dart 的 `Outbox` 继续由 Dart 写（它决定用户意图），但**补发由原生触发**——
原生连上后发一条 `{"type":"state","data":{"status":"connected"}}`，
Dart 收到再 `flush()`。这样原生不必理解 outbox 结构。

### 3.4 通知渠道

| 渠道 id | 名称 | 重要级 | 声音/震动 | 用途 | 来源 |
|---|---|---|---|---|---|
| `msg_keepalive` | 后台消息接收 | `IMPORTANCE_LOW` | 静音、无震动、不显示角标 | 前台服务常驻通知（id 1000） | 旧版已有，**沿用 id 保住用户已有的静音设置** |
| `msg_message` | 新消息提醒 | `IMPORTANCE_HIGH` | 系统默认通知铃声 + `0,200,120,200` | 私聊（id `2000+convId`）/ 群（id `3000+groupId`） | 旧版已有 |
| `msg_activity` | 活动与抽奖 | `IMPORTANCE_DEFAULT` | 默认铃声、无震动 | 抽奖中奖、活动公告 | **新增**，旧版没有（服务端也只有通知中心，没有 WS 推送） |
| `msg_system` | 系统与更新 | `IMPORTANCE_LOW` | 静音 | 版本更新、权限提醒、保活降级说明 | 旧版 1003 降级通知并入此渠道 |

规则一并沿用旧版，避免重新踩坑：

- 渠道参数在创建时就固定，**改声音必须删渠道重建**（会重置用户的静音选择）——所以
  渠道 id 与参数一次定好，之后只改 Dart 文案不动渠道；
- 同一会话一条通知（id 复用 → 覆盖），群消息 3 秒内合并成「N 条新消息」，但每条都响；
- 通知点击带 `open_pm_conv` / `open_group`；Flutter 版由 `MainActivity` 读 extra 后
  经 `notify_tap` 事件转给 Dart（首次启动用 `getInitialNotificationTap()` 取），
  由 `ShellPage`/路由跳转。
- 抽奖渠道**要等信号源**：当前服务端只有 `notifications` 轮询（`type=lottery`），
  WS 不推。可选做法：原生在收到 `notify_tap`/补拉时顺带查一次未读通知类型；
  或在 Go 侧加一个 `notice` 帧。**没有信号源就只建渠道、不弹**，不假装能推。

### 3.5 数据所有权（必须只有一个写者）

| 数据 | 写者 | 位置 | 说明 |
|---|---|---|---|
| 连接 / 游标 | **原生** | `fls_stream_cursor`（沿用旧 key `sse_last_pm_id/group`） | Dart 的 `RealtimeCursorStore` 在原生模式下只读（`cursor()` 方法）；不双写。切换实现时一次性把 `ws_pm_id` 迁到旧 key |
| outbox | Dart | `FlutterSharedPreferences`（现有） | 原生只负责「连上时通知一声」，不解析队列 |
| token / userId | **原生**持久化，来源是 Dart | `fls_native_session`（新文件） | **不从 `fengling_user` 读**：退出登录后旧文件里 token 还在，会复活会话 |
| 前后台 | 原生（Activity 计数）+ Dart 兜底 | 进程内 | |
| `msg_service_on` / `notify_group_all` | Dart 设置页持有；启动时把值推给原生 | `fengling_settings`（沿用旧 key，默认 `true`/`true`） | 原生只在启动/变更时读一次，避免两处默认值打架 |

### 3.6 与 M1b 的接缝

```text
auth_gate.dart
  └─ realtimeGatewayProvider      ← 新增：工厂
       ├─ NativeRealtimeGateway   （Android 且桥可用）→ EventChannel + MethodChannel
       └─ WsConnection            （其它平台 / 桥缺失 / 单测）
```

- `realtimeConnectionProvider` / `realtimeEventsProvider` 等对外名字不变，
  `Gateway` 暴露 `start/stop/send/read/typing/events/states/cursor` 与现在
  `WsConnection` 的方法名对齐，页面不用改。
- `realtimeLifecycleProvider` 在原生模式下**只调 `setForeground`、不断连**；
  `WsConnection` 模式下保持现在的「进后台断开」。
- 单测：`NativeRealtimeGateway` 用 `TestDefaultBinaryMessengerBinding` 伪造两条通道，
  不需要真机；原生侧没有 JVM 单测（工程里本来也没有 `androidTest`），靠 CI 编译 +
  真机日志（`adb logcat -s FLS_MSG`，日志 TAG 沿用旧版）。

---

## 4. 保活的现实边界

### 4.1 已经证实过的 ROM 行为（来自旧代码注释里的真机结论）

- ColorOS：把 App 在最近任务里**锁定**后划掉 → 3 秒内服务重建、通知正常；
  **未锁定**时 ROM 直接拒绝服务重启
  （`OplusAppStartupManager: prevent restart service, scenePriority=-1`），
  只剩 15 分钟 JobScheduler 兜底 —— 等于收不到消息。
  原话在 `KeepAliveReceiver.kt` 头部注释。
- 所以旧版做了三层补救：120s 自续期闹钟（doze 下约 9 分钟）+ 每次 tick 的 HTTP 补拉
  + JobScheduler 持久任务。**这套能做的上限就是「有延迟的通知」，不是「即时」**。
- `SCHEDULE_EXACT_ALARM` 旧版**故意不申请**，`setExactAndAllowWhileIdle` 失败就退化成
  不精确 `set()`。M4 建议保持一致（申请了也要用户去系统设置点一次，收益不抵打扰）。

### 4.2 targetSdk 34 → 37 带来的新限制（**本轮最重要的新发现**）

| 项目 | 旧版 | Flutter 版 |
|---|---|---|
| `targetSdk` | 34 | **37** |
| `dataSync` 前台服务时长 | 无限制 | Android 15+（API 35+）**24 小时内累计 6 小时**，超时回调 `Service.onTimeout()`，不停就 ANR/崩溃 |
| 后台启动 FGS | Android 12+ 受限，旧版已有降级路径 | 同样受限，且 JobScheduler 回调**不在**豁免名单里 |

三个选项：

| 选项 | 做法 | 代价 |
|---|---|---|
| **1. 接受 6 小时（推荐起步）** | `onTimeout` 里主动 `stopSelf()`，同时依赖 120s 闹钟 + JobScheduler + 补拉继续收「延迟通知」；每次用户打开 App 再启动 FGS 重置窗口 | 每天有约 18 小时没有实时连接，只剩闹钟级延迟（doze 下 9 分钟）。**必须对用户明说** |
| 2. `specialUse` 类型 | `foregroundServiceType="specialUse"` + `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`，不受 6 小时限制 | Play 上架需要人工审核说明；本项目侧载所以可行，但属于「绕过限制」，系统未来版本可能收紧。需真机长测 |
| 3. `targetSdk` 降到 34 | 恢复旧版行为 | Flutter/AGP 生态与系统新特性（预测性返回、通知权限行为）会退化；长期不可持续 |

建议：Phase 1 用 1（合规则、可预期），Phase 3 做一次 2 的真机 A/B（同一账号挂 24h，
比对连接存活时长与耗电）。**在拿到真机数据前不要在文档或 UI 里承诺「永久在线」。**

### 4.3 不承诺清单（写进用户可见文案的边界）

- 不承诺「划掉也能秒收」：只在「锁定 + 自启动 + 忽略电池优化 + 未被 ROM 清理」时接近秒级；
- 不承诺「重启后立刻在线」：`BOOT_COMPLETED` 之后还有 FGS 启动限制与用户解锁时机；
- 不承诺「6 小时以外实时」：targetSdk 37 下由系统决定；
- 不承诺「一条不丢」：补拉是 at-least-once，UI 必须按消息 id 去重（M1b 已如此）；
- 不承诺「抽奖通知」：服务端没有 WS 信号源。

---

## 5. 分期实施建议

### Phase 1（必须，下一批做）

1. 把 `MessageService`、三个 receiver、`MessageJobService`、`MessageNotifier`、
   `MessageCatchUp`、`StreamCursor`、`Outbox`、`WsSocket` 迁到
   `flutter_app/android/app/src/main/kotlin/com/fengling/share/…`（路径与包名保持不变，
   代码可直接复制，只改 `R`/`MainActivity` 引用与包内 import）。
2. manifest 补齐：`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_DATA_SYNC`、
   `POST_NOTIFICATIONS`、`RECEIVE_BOOT_COMPLETED`、`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`、
   三个 receiver + 两个 service 声明（照抄旧 manifest 的注释与属性，
   尤其 `stopWithTask="false"`、`BIND_JOB_SERVICE`）。
3. 新增 `RealtimeBridge`（`EventChannel` + `MethodChannel`）+ `MainActivity` 注册；
   `Application` 里注册 Activity 生命周期计数（没有自定义 Application 就临时用
   `MainActivity` 注册，接受「首帧之后才算前台」的小误差）。
4. `targetSdk 37` 的 `onTimeout`：`stopSelf()` + 记一条标记（下次前台启动重新拉起）。
5. Dart：`NativeRealtimeGateway` + 工厂 + `auth_gate` 登录成功后 `start(token, userId)`、
   退出登录 `stop()`；`realtimeLifecycleProvider` 在原生模式下不断连。
6. 权限申请：首次登录后请求 `POST_NOTIFICATIONS`（Android 13+），拒绝则服务照跑、
   只是不弹；设置页给「去系统设置」入口。
7. 清理旧版残留：`JobScheduler.cancel(1002)` + 取消 1001/1004 两个 PendingIntent。

验收：CI 编译通过（这条 Flutter 工作流本来就会验证原生 Kotlin）；真机 `adb logcat -s FLS_MSG`
看到「服务创建 / WS 已连接 / 通知 id」；锁屏 + 划掉后 2 分钟内收到一条通知；充电与不充电各测一次。

### Phase 2（应该做，紧随 Phase 1）

1. Dart 版「消息通知」设置页（对应旧 `NotifySettingsScreen`）：总开关、群消息提醒范围、
   三项权限状态（轮询 `permissions`）、厂商自启动/电池优化跳转、「3 步」说明文案；
2. 通知点击导航：`notify_tap` → 私聊/群页；冷启动取初始点击；
3. 前台提示音：原生 `playForegroundSound` 或 Dart `SystemSound`（二选一，别两边都响）；
4. 常驻通知「未读 N」与 Dart 未读数对齐（Dart 主动 `setBadge` 或原生读事件计数）。

### Phase 3（可选，看真机数据）

1. `specialUse` 24h 长测对比（§4.2 选项 2）；
2. `connectivity_plus` 秒级网络恢复重连（现在靠心跳 45s 判死）；
3. 通知直达回复（RemoteInput）；
4. 抽奖/活动渠道接信号源（需要 Go 侧新增 `notice` 帧或客户端轮询未读通知）；
5. 多进程（`:keepalive`）隔离：Flutter engine 崩溃不连带 WS；代价是跨进程通道与
   `SharedPreferences` 并发写要重新处理。

### 不做

- `DownloadNotifier`（M3e 已用系统 `DownloadManager`）；
- 旧版 Compose 的 UI/导航（`PendingNav` 等）；
- 申请 `SCHEDULE_EXACT_ALARM`；
- 任何「保证永久后台在线」的承诺或营销文案。

---

## 6. 风险与未决

| 风险 | 影响 | 处理 |
|---|---|---|
| targetSdk 37 的 6h 限制 | 后台实时性大幅低于旧版 | Phase 1 接受并在 UI 说明；Phase 3 长测 specialUse |
| 同 applicationId 覆盖安装 | 旧 prefs 与新手写规则冲突（尤其 token） | 原生只用自己的新 SP 文件存会话；旧文件只读开关默认值 |
| 服务与 Flutter engine 同进程 | Flutter 崩溃/OOM 会连带断 WS | 可接受；真要隔离放 Phase 3 |
| 通知权限用户拒绝 | 后台无声、常驻通知也看不到 | 服务照跑，设置页常驻入口提示 |
| 「未读 N」两个来源 | Dart 与原生各算一份会打架 | 常驻通知只显示原生自算的「本次后台期间新增」，前台刷新时由 Dart 覆盖 |
| 旧文档结论过期 | 误导后续实现 | 见 §2.2，可在下次修改 M1 文档时顺手更正 |

---

## 附录 A：文件级搬迁清单

> 已按本清单在 M4-1 落地；路径以 `flutter_app/android/app/src/main/kotlin/` 下的当前代码为准。

| 旧文件（`app/src/main/kotlin/…`） | 目标（`flutter_app/android/app/src/main/kotlin/…`） | 改动 |
|---|---|---|
| `service/MessageService.kt` | 同路径 | 引用 `MainActivity` → 不变；加 `onTimeout`；`MessageBadge` 换成桥提供的未读计数 |
| `service/MessageNotifier.kt` | 同路径 | 新增 `msg_activity` / `msg_system` 渠道；点击 Intent 的 extra 保留 |
| `service/MessageCatchUp.kt` | 同路径 | 原样 |
| `service/MessageJobService.kt` | 同路径 | 原样 |
| `receiver/*.kt`（3 个） | 同路径 | 原样 |
| `data/WsSocket.kt` / `Outbox.kt` / `StreamCursor.kt` / `Models.kt`（仅 `StreamEvent`） | 同路径 | `Models.kt` 只挑 `StreamEvent` 与消息模型，不搬 Compose UI 模型 |
| `data/Settings.kt` / `UserStore.kt` | 不搬 | 换成原生自己的 `NativeSession`（token/userId）+ 读取 `msg_service_on` |
| `data/ApiClient.kt` | 不搬整份 | 只搬 `streamMessagesWs` 与 `pm_conversations` / `social_groups` 三个调用（或直接复用 Dart 侧 HTTP 结果——**不推荐**，会让后台依赖 Flutter 启动） |
| `utils/NotifySound.kt` | 可选 | 前台提示音统一入口 |
| `data/DownloadNotifier.kt` | **不搬** | M3e 已换系统 `DownloadManager` |

## 附录 B：任务 1 —— CI 修正（本批唯一代码改动）

**选方案 B**（明确范围 + 加 paths 过滤），不改方案 A。

理由：

1. 根工程**仍在活跃维护**：`feat/hotfix-1.1.26-new-server` 分支、`versionCode 164 /
   1.1.26`、2026-12-05 还有提交（服务器迁移）。删掉它（方案 C）会断掉旧客户端的出包路径。
2. 方案 A 想编 `flutter_app/android` 就必须装 Flutter SDK、`flutter pub get`、
   `build_runner`（freezed 产物不入库）、再跑 Gradle —— 等于把 `Flutter 构建` 整条工作流
   复制一遍，而那条工作流本来就在 `flutter_app/**` 变更时跑 `flutter build apk`，
   **原生 Kotlin 与 manifest 合并已经在 assembleDebug/Release 里被编译验证**。
   重复一遍只增加 CI 时间，不增加覆盖率。
3. 真正的问题是「它跑在所有 push 上」：文档、Flutter 页面改动也会触发 45 分钟的旧工程构建。
   修法是加 `paths` 过滤（`app/**`、`gradle/**`、根 gradle 文件、自身），
   并把范围写进 `name` 与头部注释。**这也顺带解决了「原生改动其实没人验证」的误解**——
   注释里明确指向 Flutter 工作流的 `assembleDebug`。

改动：`.github/workflows/android-build.yml`
- `name` → `Android 编译 (旧 Compose 根工程, 不含 flutter_app)`；
- 头部注释说明范围与「原生 Kotlin 由 Flutter 工作流验证」；
- `on.push.paths` / `on.pull_request.paths` 各 8 条。

副作用：只改 `flutter_app/**` 或文档的 push 不再跑旧工程构建（符合预期）；
同时改两边时两条工作流都会跑。

## 5. 后台补拉：冻结期间漏掉的消息（2026-12-11）

真机（SEA-AL00 / Android 10）实测：进后台约 10 秒后进程被 ROM 冻结
（PowerGenie `transition to: hibernation`），WS 一帧都收不到，`/ws` 也不重放历史，
于是「消息到了但没有任何提示」。守护心跳每约 120 秒把进程唤醒一次，但只重连不够——
断线窗口里的消息永远不会补。

修法：`service/MessageCatchUp.kt` 在每次唤醒时（守护心跳 tick、以及 hello 之后）
用 `pm_conversations` / `social_groups` 拉一次列表，和 `StreamCursor` 比大小，
把每个会话/群**最新的一条**补成通知（通知 id 与实时分支相同，天然合并）。
规则与实时分支一致：自己发的、免打扰、群系统消息、非成员都不弹；游标只增不减。
前台不跑——那时 WS 是活的，Dart 的 `HttpCatchUpSource` 负责，原生别抢游标。

纯决策在 `service/CatchUpRules.kt`，有 JVM 单测（CI 的 `:app:testDebugUnitTest` 会跑）。

## 6. 前台也弹、读完就撤（2026-12-11 真机复测）

上一轮只验了「冷启动」和「进后台几十秒」。这次在 SEA-AL00 上逐状态复测，
发现真正丢的是**前台**这一档：

- 以前 `MessageService.handleFrame` 里 `AppVisibility.isForeground` 为真就不弹通知，
  也不出声。用户在 App 里逛别的页面（首页、设置、浏览页）时收到私聊，状态栏什么都
  没有——正是「发消息还是状态栏还是没有消息，没有提示音」。
- 现在前台也弹（id / 渠道 / 合并规则都不变）。为了不「看着聊天还响」，
  `MessageNotifier.cancelConversation()` 会在 Dart 上报已读时撤掉那条会话的通知：
  私聊页/群聊页的 `onRead` 里补了 `connection.sendRead(...)`，
  `RealtimeBridge` 的 `read` 分支顺手 cancel 对应 id。
- 「N 条新消息」的折叠计数改成回前台时清零（`AppVisibility.onActivityStarted`），
  不再在每帧里清，否则前台永远数不到 2。

真机事实（dumpsys 取证，供以后排查）：

- 渠道：`msg_pm` / `msg_group` 都是 `mImportance=3`（IMPORTANCE_HIGH）、
  `mSound=content://settings/system/notification_sound`、`mVibrationEnabled=true`；
  `msg_keepalive` / `msg_activity` 是 `mImportance=2` + `mSound=null`（常驻不打扰）。
  所以「没声音」不是渠道被建成了低重要级。
- 提示音确认方式：`dumpsys audio` 的 `players:` 里能看到 SystemUI 起了一个
  `MediaPlayer ... state:started ... usage=USAGE_NOTIFICATION`，就在
  `NotificationService: enqueueNotificationInternal ... id=2003 ... importance=3` 之后。
- 后台冻结：按 Home 约 10 秒后 `PowerGenie` 把进程冻住（`transition to: hibernation`），
  **即使 `isForeground=true` 的前台服务也照冻**。冻结期间 WS 帧堆积，解冻后一次性投递；
  120 秒的守护闹钟确实会把进程叫醒（`守护心跳: 服务健康` → `补拉(守护心跳): 补弹=1`），
  所以后台/被划掉能收到，只是最多晚约 2 分钟。
- 想做到「立刻到」只能让系统不冻：设置 → 应用 → 应用启动管理 → 风铃分享 → 手动管理，
  打开「允许自启动 / 允许关联启动 / 允许后台活动」；再把电池优化设为「不允许限制」。
  App 内「设置 → 通知与保活」三个入口就是跳这几页。

## 7. EMUI 前台会吞掉自己的通知 → App 内横幅（2026-12-11）

SEA-AL00（EMUI 13 / Android 10）实测：**应用在前台时，系统把本应用的通知整条吞掉**。
`dumpsys notification` 里记录是齐的——

```
NotificationRecord(... id=2003 ... importance=3 channel=msg_pm)
  extras: android.title=浪颜  android.text=前台私聊B
          notification_should_ringtone=Boolean (true)
  stats=... requestedImportance=4, naturalImportance=3, isNoisy=true
  mVisibleSinceMs=0      ← 从没变成可见
  airtimeCount=0
```

但状态栏、下拉里都没有，`dumpsys audio` 的 `players:` 也没起过
`USAGE_NOTIFICATION` 的 MediaPlayer。同一条代码在后台（launcher 在前）就能正常显示、
`notification_should_ringtone=true` 并出声。也就是说这不是渠道、不是权限、不是代码，
是 EMUI 的「前台应用自己的通知不打扰」策略；`post_frequency` 里我们的
`muted=9/9, demoted=9` 就是它记的账。

所以前台这一档只能由 App 自己处理（iOS 也是这么做的）：
`pages/message_banner.dart` 在 Navigator 之上弹一条 prism `Surface` 横幅
（超椭圆圆角、4 秒自动收、点进对应会话），同时 `RealtimeBridge.playAlert` 播一次
系统通知音。只在 `AppLifecycleState.resumed` 时弹，后台交给原生通知，不会双重提示；
正在看的那个会话不弹（聊天页把 `activeChatProvider` 写成自己）。

原生通知照发不误：别的 ROM 上它就是前台通知，EMUI 上被吞掉也不影响后台那条路径。

## 8. 真机复测数据与 EMUI 的通知频次降级（2026-12-11）

三种状态实测（SEA-AL00，构建 = `feat/notify-real`）：

| 状态 | 结果 |
|---|---|
| 前台 | 系统通知被吞（见 §7）；App 内横幅 + `playAlert` 出声，截图 `fin/F2_banner.png`、`fin/F3_banner2.png` |
| 按 Home 5 分钟后发消息 | 进程约 10 秒被冻；守护闹钟到点唤醒 → 补拉 → 记录生成，实测 **56 秒**（08:54:12 发，08:55:08 有记录） |
| 从最近任务划掉 | `stopWithTask=false`，进程通常还活着（实测 pid 不变），消息照收；被 ROM 真杀掉时靠闹钟 / 15 分钟 JobService 拉起，最坏约 2 分钟 |

**EMUI 的通知频次降级（这次踩到的坑）**：`dumpsys notification` 里
`post_frequency{user_id=0,pkg=com.fengling.share,day=0,count=89,muted=25/25,demoted=25}`
——同一天里这个包发了 89 条通知（含我们反复测试），系统就把其中 25 条记成
muted/demoted，之后的新通知虽然记录齐全（`importance=3`、`isNoisy=true`），
但 `airtimeCount=0`、下拉里不显示。前一天 `day=1` 只有 15 条、`muted=0/0`，
所以正常使用量不会触发；**排查时如果看到「记录有、下拉没有」，先看这一行**，
别怀疑渠道或权限。

用户侧的两个开关（这两个才是「收不到 / 没声音」的真正开关）：

1. 设置 → 通知 → 更多通知设置 → 关掉「智能通知管理 / 通知降噪」（EMUI 会按频次
   和点击率把通知静音、降级）；
2. 设置 → 应用 → 应用启动管理 → 风铃分享 → 手动管理，三个开关全开
   （允许自启动 / 关联启动 / 后台活动），再把电池优化设为「不允许限制」。
   开了之后进程不被冻，消息即时到，不用等 120 秒的闹钟。

## 9. 同会话多条合并（2026-12-11 复测）

- **前台**：同一会话连发 3 条，App 内横幅只显示一条并刷新成最新那条
  （`mg/R3.png`），不会叠 3 条；通知记录也只有一条，`number` 累加
  （`mg/R_nd.txt` 里 `number=12`、正文 `12 条新消息 · 前台合并丑3`，
  因为进程内计数跨了前面的测试；干净的三条是 `mg/M_nd.txt` 的 `number=3`）。
- **后台**：同一会话连发 3 条（间隔 7 秒，服务端限流要求），进程被冻，
  闹钟唤醒后补拉只弹**一条**，正文是最新那条（`mg/I_nd.txt`：`android.text=后台合并戊3`），
  不会 3 条各弹一次。当天已经被 EMUI 频次降级（`muted=30/30`），所以下拉里看不到，
  见 §8；降级前的同类截图是 `bg1.png`。
- 服务端对私聊有频率限制（`发送太快了, 请稍后再试`），验证时消息间隔 ≥7 秒。
