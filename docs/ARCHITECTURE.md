# 架构说明

给第一次读代码的人：客户端怎么分层、一次请求和一条消息怎么走、哪些约束不能碰。
更细的模块记录在 `flutter_app/docs/`，协议字段以服务端 `openapi/CONTRACT-NOTES.md` 为准。

## 一张图

```
                    ┌──────────────── pages / shell ────────────────┐
                    │ 首页 分类 群组(私聊) 我的 设置 外观 关于 …     │
                    └───────┬───────────────┬───────────────────────┘
                            │               │
                 ┌──────────▼──────┐  ┌─────▼──────────────┐
                 │ design / theme  │  │ social             │
                 │ token 组件 动效 │  │ chat / pm / notif  │
                 │ prism_ui libmonet│ │ 状态机与 store     │
                 └─────────────────┘  └─────┬──────────────┘
                                           │
        ┌──────────────────────────────────┼───────────────────────────┐
        │ api (FenglingApi)   browse  download  update  auth  legal    │
        └───────────────┬──────────────────────────────────┬───────────┘
                        │                                  │
              ┌─────────▼─────────┐              ┌─────────▼──────────┐
              │ network (HTTP)    │              │ realtime (WS)      │
              │ 信封 / Bearer     │              │ 协议 / 网关 / outbox│
              └─────────┬─────────┘              └─────────┬──────────┘
                        │                                  │
              ┌─────────▼─────────┐              ┌─────────▼──────────┐
              │ PHP api.php       │              │ Go WebSocket hub   │
              │ captcha.php       │              │ /ws                │
              └───────────────────┘              └────────────────────┘
                 后端独立仓库 langyannb/fengling-server（不在本仓库）
```

## 客户端分层

| 层 | 位置 | 职责 |
|---|---|---|
| 页面 | `lib/src/pages/` | 取数、交互、导航。`shell_page.dart` 是四个 tab 的外壳 |
| 设计系统 | `lib/src/design/` | `tokens.dart`（间距/圆角/高程/动效）、通用组件、转场；不写业务 |
| 主题 | `lib/src/theme/` | 9 种 HCT 色板、明暗模式、种子色/动态取色、玻璃能力与降级 |
| 业务状态 | `lib/src/social/`、`browse/`、`download/`、`update/` | controller / store / 分页 / 状态机，页面只订阅 |
| API | `lib/src/api/fengling_api.dart` | 一个方法一个服务端 action，参数与模型在这里收口 |
| HTTP | `lib/src/network/` | `{code,msg,data}` 信封、`Authorization: Bearer`、超时、错误分类、401 清登录态 |
| 实时 | `lib/src/realtime/` | WS 帧协议、重连、游标、outbox、原生桥；Android 上连接由原生持有 |
| 本地状态 | `lib/src/storage/`、`config/` | `SharedPreferences`：token/账号、服务器配置、主题、游标、outbox、迁移标记 |
| 原生 | `flutter_app/android/app/src/main/kotlin/com/fengling/share/` | 前台服务、WS hub、通知、下载桥、旧数据读取 |

依赖方向只能自上而下：页面不直接 `import http`，业务层不 import 页面，设计层不 import 业务。

## 启动与一次 HTTP 请求

1. `bootstrap()`：读 `SharedPreferences` → `ServerConfig`（缓存 24h → 内置默认 → 后台拉 `/config.json`，失败不阻塞首帧）→ 旧登录态 / 游标 / 主题与下载记录的一次性迁移 → 系统取色与玻璃能力探测。
2. `PrivacyConsentGate` 先过隐私政策同意；`AuthGate` 再决定去登录页还是 `ShellPage`。
3. `ApiClient.call(action, params)`：无参数 GET、有参数 POST JSON；成功只看 `code == 0`。HTTP 401、`code 401` 或「登录已失效」文案都会清 token 并抛 `UnauthorizedException`，全局导航回登录页。
4. 浏览链路（首页/分类/搜索/详情）用 Riverpod provider 缓存列表与分页，详情页按 id 单独拉取。

## 实时消息与 outbox

- **单一连接**。Android 且原生桥可用时，`MessageService`（前台服务）持有唯一的 WS；Dart 的 `NativeRealtimeGateway` 只通过 EventChannel 收帧、MethodChannel 发帧。其它环境（桌面/单测）退回 `WsConnection` 的 Dart 直连，两者不会并行。
- **协议**：`send / read / typing / ping` 上行，`hello / ack / read / typing / pm / group / pong / error` 下行；解析在 `ws_protocol.dart`，字段与服务端 `ws/protocol.go` 对应。
- **乐观发送**：消息先写入本地 `ChatStore` 并显示，再进 `Outbox` 落盘，然后发 `send`；收到 `ack` 用服务端 id 替换临时 id 并删除 outbox 条目。
- **失败与重发**：断线/超时条目留在 outbox，重连后按入队顺序重发。`client_msg_id` 由客户端生成，服务端按 `UNIQUE(user_id, client_msg_id)` 幂等，重复提交只会得到同一个消息 id。
- **断线补偿**：游标（`ws_pm_id` / `ws_group_id`）随账号保存；重连后先按游标用 HTTP 补拉断线窗口的消息，再把新的最大 id 交回原生，最后补发 outbox。重连退避 1s → 30s，带 0–500ms 抖动。
- **通知**：后台由原生服务弹通知；通知中心与未读数由 Dart 侧从服务端同步。点通知冷启动/热启动都落到 `notification_tap_host.dart`，再进对应私聊或群。

## 后端（独立仓库）

`fengling-server/` 的代码不在本仓库，位于 `github.com/langyannb/fengling-server`。

- **PHP `api.php`**：按 `action` 路由的业务接口（浏览、账号、群/私聊、通知、抽奖、版本），返回统一信封；`captcha.php` 复用同一套路由出图形验证码。
- **Go `/ws`**：常驻 WebSocket 服务，负责连接、心跳、游标 hello、消息 fanout 与 ack；`SendData.validate` 在服务端做字段校验。
- 客户端只从 `api_base` 推导 `api` / `ws` / `captcha` 三个端点，不散落地址。远程配置入口固定为 `/config.json`。

## 关键约束

- **明文传输**：当前生产端点是 `http://`，WS 是 `ws://`，Android 侧 `usesCleartextTraffic="true"`。这是已知风险，见 [SECURITY.md](../SECURITY.md)。改 HTTPS 需要同时改服务端、配置与证书，不要只改客户端。
- **原生保活**：`MessageService` 是 `dataSync` 前台服务，另有开机恢复、JobScheduler 与重启闹钟兜底。`targetSdk 37` 下 Android 15+ 对 `dataSync` 有「24 小时内累计 6 小时」限制，超时由系统回调；不能假设旧版「永久常驻」的行为可以原样复刻。
- **只发 arm64-v8a**：`android/app/build.gradle.kts` 的 `abiFilters` 只留 `arm64-v8a`。32 位设备与 x86 模拟器没有安装包。
- **minSdk 24**：API 24–28 没有真机验证，玻璃 shader 不可用时走半透明纯色降级，不是关闭效果。
- **主题与 UI**：`prism_ui` 锁 commit，不跟随分支；HCT 色板由 `libmonet` 计算。不引入动画库，间距/颜色/动效只从 `design/tokens.dart` 取。
- **数据归属**：消息以服务端为准；本地只保留登录态、设置、游标、outbox 与下载记录，聊天记录不落库。群置顶只在本机生效，免打扰有服务端字段。
- **许可证**：`prism_ui` 是 GPL-3.0，所以整个仓库与分发产物按 GPL-3.0 发布。

## 新贡献者从哪下手

| 想做的事 | 先看 | 别忘了 |
|---|---|---|
| 加一个页面 | `pages/shell_page.dart` + 相邻页面 | 用 `PageBody` / `PageBar`，从 `design/` 取组件 |
| 加一个接口 | `api/fengling_api.dart` + 服务端契约 | 错误走 `ApiException`，不要吞掉 401 |
| 改实时协议 | `realtime/ws_protocol.dart` | 同步 `flutter_app/android/.../transport/RealtimeHub.kt` 与 `docs/m1b-realtime.md` |
| 改 UI / 主题 | `design/tokens.dart`、`theme/` | 不写裸色值，不加动画库 |
| 改旧数据迁移 | `config/legacy_migration.dart` | 迁移只做一次，失败不写版本标记；补单测 |
| 改原生保活 | `android/.../service/`、`receiver/` | 先读 `docs/m4-keepalive-design.md` 的 targetSdk 限制 |
