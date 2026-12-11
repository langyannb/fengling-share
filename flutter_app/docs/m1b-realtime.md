# M1b：WebSocket 实时通道

只做传输层，不接 UI、不接 prism_ui。所有验证都在 CI（本机无 Flutter SDK）：
`.github/workflows/flutter-build.yml`。

用户已决定**只用 WebSocket，不要 SSE**；1.1.22 及更早的客户端还在用 SSE，
所以这条通道不能指望 SSE 兜底，可靠性（重连 / 游标补拉 / outbox 补发）都在这里。

## 目录

```
lib/src/realtime/
├── ws_protocol.dart        # 帧信封 + hello/ack/pm/group/read/typing + 发出的帧
├── ws_errors.dart          # 错误分类（发送失败 / error 帧 / token 失效）
├── reconnect_policy.dart   # 1s→30s 指数退避 + 0-500ms 抖动
├── ws_cursor_store.dart    # ws_pm_id / ws_group_id（含旧 sse_last_* 一次性迁移）
├── outbox.dart             # client_msg_id 待确认队列
├── catchup.dart            # 断线窗口的 HTTP 补拉
├── ws_connection.dart      # 连接生命周期 / 心跳 / 收发
└── realtime_providers.dart # riverpod：状态流、事件流、错误流、前后台绑定
```

## 协议字段对照（客户端实现 vs `fengling-server/ws/`）

连接：`GET <ws>?pm_id=<游标>&group_id=<游标>`，`Authorization: Bearer <token>`
（`hub.go ServeWS` 先读 `bearer(r)`，再读 `?token=`；客户端只用 header，避免进访问日志）。
游标传 0 时服务端把它替换成该表的 `MAX(id)`，并在 `hello.cursor` 里回传。

| 方向 | 帧 | 客户端代码 | 服务端源码 |
| --- | --- | --- | --- |
| → | `send` | `OutgoingSend.toData()`（17 个 key） | `protocol.go SendData` 的 json tag |
| → | `read` | `encodeReadFrame` | `protocol.go ReadData` |
| → | `typing` | `encodeTypingFrame` | `protocol.go TypingData` |
| → | `ping` | `encodePingFrame` | `hub.go handleFrame` `case "ping"` → 回 `pong` |
| ← | `hello` | `HelloFrame.fromData` | `protocol.go HelloData`：`user_id,server_time,heartbeat_sec,cursor{pm_id,group_id},features` |
| ← | `ack` | `SendAck.fromData` | `protocol.go AckData`：`client_msg_id,id,conv_id?,group_id?,created_at` |
| ← | `read` | `ReadEvent.fromData` | `protocol.go ReadEvent` |
| ← | `typing` | `TypingEvent.fromData` | `protocol.go TypingEvent` |
| ← | `pm` | `PmMessageEvent.fromData` | `protocol.go PmMsg`（`to_user` 是 `json:"-"`，线上没有） |
| ← | `group` | `GroupMessageEvent.fromData` | `protocol.go GroupMsg`（`at_me/at_all/muted` 逐接收人计算） |
| ← | `pong` | 忽略（只刷新活动时间） | `hub.go` `case "ping"` |
| ← | `error` | `_handleErrorFrame` | `errorFrame()`：`code`/`msg` 在**顶层**，没有 `data` |
| ← | WS Ping 控制帧 | dart:io 自动回 pong | `writePump` 每 30s 发一次 |

`send` 的服务端校验（`SendData.validate`）：`client_msg_id` 非空且 ≤64 字符；
`group_id`/`to_user`/`conv_id` 至少一个 >0；`content`/`image`/`video` 至少一个非空。

## 可靠性

- **重连**：1s → 2s → 4s → 8s → 16s → 30s，另加 0-500ms 抖动，连上后归零
  （与旧 `MessageService` 的 `BASE_BACKOFF_MS shl exp` 一致）。
- **心跳**：按 `hello.heartbeat_sec`（服务端常量 15s）发应用层 `ping`；
  连续 3 个周期（45s）没有收到任何帧就判定死连接并重连。服务端自己的
  `pingPeriod=30s` / `pongWait=60s`，所以客户端会先于服务端发现半开连接。
- **游标**：`ws_pm_id`/`ws_group_id`，只增不减；0 = 从现在开始，不重放历史；
  换账号归零。首次上线时经 `native.legacyPrefs` 一次性读旧版的
  `sse_last_pm_id`/`sse_last_group_id`（prefs 文件 `fls_stream_cursor`）。
- **补拉**：`/ws` 只推「连接建立之后 fanout 的」消息，不会重放（旧 SSE 是在
  `sse_run()` 的服务端循环里按游标补的）。所以断线 / 进程被杀后的缺口由客户端走
  HTTP 补：`pm_conversations` + `pm_messages?after_id=`、
  `social_groups` + `social_messages?after_id=`，按会话/群分页。
- **幂等补发**：发送前先写 outbox，收到 `ack` 才删。断线/超时的条目在下次连接
  成功、补拉之后按顺序重发；服务端 `UNIQUE(user_id, client_msg_id)` +
  `LookupClientMsg` 保证重发只会得到同一个消息 id。
- **错误类型**：`RealtimeErrorKind` —— `notConnected/writeFailed/ackTimeout/
  server/unauthorized/handshake/heartbeatTimeout/protocol/catchUp`。
  `error` 帧不带 `client_msg_id`，所以按「本轮所有在途发送都被拒」处理。

## 前后台与网络变化

- `WsConnection.setAppActive(bool)`：进后台断开、回前台重连并补拉。
  `realtimeLifecycleProvider` 用 `AppLifecycleListener` 绑定，UI 根节点 watch 一次即可。
- 没有加 `connectivity_plus`：心跳 3 个周期已经能判死连接；若要做到秒级感知网络切换，
  在 `reconnectNow()` 外挂一个 connectivity 监听即可，传输层不用改。

## 测试（`test/realtime/`）

不依赖真实服务端：`fake_ws_server.dart` 用 `dart:io` 的 `HttpServer` +
`WebSocketTransformer` 起极简 WS；HTTP 补拉用 `package:http/testing.dart` 的 `MockClient`。

覆盖：重连退避序列、重连 URL 带游标、hello 基线（游标 0 时不重放）、游标补拉触发与
游标推进、outbox 补发与 ack 清除、ack 超时后同 id 补发、error 帧、心跳 3 周期判死、
token 失效（unauth 后不再重连）、前后台切换、stop 后不重连、read/typing 帧形状。

## 未验证项

- 本机没有 Flutter/Dart SDK，分析/测试/APK 结论以 CI 输出为准。
- 没有和真实服务端联调：`/internal/publish` 默认关闭，线上收不到真实推送；
  测试里的服务端行为是照 `ws/` 源码手写的替身。
- `native.legacyPrefs.readLegacyPrefs` 已由 `MainActivity` 实现；旧游标的一次性迁移在
  `RealtimeCursorStore.migrateLegacy`（`lib/src/realtime/ws_cursor_store.dart`）。
- WS 握手 401 拿不到状态码（`WebSocket.connect` 只抛无状态的异常），
  失效判定靠失败后补一次 `user_me` 探测；探测本身超时就按普通失败继续退避。
- 后台维持长连接由 M4-1 的原生前台服务负责（`android/app/src/main/kotlin/com/fengling/share/service/MessageService.kt`）；
  Android 上连接在原生，Dart 只收发；桌面 / 单测仍退回 Dart 直连，进后台直接断开。
- 单个会话/群最多补 5 页（250 条），更早的积压留给聊天页按需加载。
- 补拉是 at-least-once：中途失败时已发事件不撤回，UI 需要按消息 id 去重。
