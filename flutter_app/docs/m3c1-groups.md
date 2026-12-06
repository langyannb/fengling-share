# M3c-1：群列表与群聊核心链路

范围：群组 tab 的群列表、群消息流、文本/图片发送（乐观发送）、WS 实时插入、
撤回自己消息、图片全屏预览。只做「能聊起来」的部分；群公告/成员/禁言/建群/退群
留给 M3c-2。不改 `fengling-server/`。

## 结构

| 文件 | 职责 |
|---|---|
| `lib/src/models/social.dart` | SocialGroup / SocialLastMessage / SocialMessage / 分页回执 / 上传回执；群列表时间格式 |
| `lib/src/models/parsers.dart` | `parseSocialGroup` / `parseSocialMessage` / `parseSocialMessagesPage` / `parseSentMessage` / `parseUploadedImage` |
| `lib/src/api/fengling_api.dart` | `socialGroups` / `socialGroup` / `socialMessages` / `socialRead` / `socialSend` / `socialRecall` / `socialImageUpload` |
| `lib/src/social/chat_store.dart` | 纯逻辑：按 id 去重 + 升序合并、pending 状态机、撤回占位 |
| `lib/src/social/chat_controller.dart` | 单群状态机：首屏分页、加载更早、发送/重试、WS 插入、已读上报 |
| `lib/src/social/social_providers.dart` | `socialGroupsProvider`（`retry: noProviderRetry`） |
| `lib/src/pages/groups_page.dart` | 群组 tab：最后一条摘要、时间、未读红点、下拉刷新、未加入标记 |
| `lib/src/pages/group_chat_page.dart` | 消息流：反向列表、上滑加载更早、输入区、图片预览、撤回、断线提示条 |
| `lib/src/pages/shell_page.dart` | 群组 tab 由占位换成 `GroupsPage` |
| `lib/src/auth/auth_gate.dart` | 登录后启动 WS、退出停止；根节点绑定前后台生命周期 |

## 数据层

- `social_groups`：`data = {list}`，无分页；带 token 时有 `unread/first_unread_id/at_me`。
- `social_messages`：`data = {list, has_more, has_more_before, unread, first_unread_id, my_id}`。
  首次 `limit=30` 拉最新；上滑 `before_id=<当前最早 id>`；WS 与分页结果都走同一个
  `ChatStore.merge`。
- `social_read`：进群首屏加载完后用当前最大 id 上报；聊天中收到新消息后 800ms
  合并上报一次。返回首页时 `invalidate(socialGroupsProvider)`，未读红点归零。
- `social_send` / `social_recall` / `social_image_upload` 均在 `FenglingApi` 实现，
  token 由 `ApiClient` 统一带；401 仍走 M3b 的回登录页链路。

## 发送为什么走 WS

服务端只有 WS 网关的发送路径会 `PublishByID` 触发实时 fanout；直接调用 HTTP
`social_send` 不会推给其他成员（`api.php` 没有 `/internal/publish` 调用）。
所以发送用 `WsConnection.send(OutgoingSend)`：拿到 `ack.id` 后用服务端消息替换本地
气泡；失败（未连接/写失败/ack 超时/服务端拒绝）标记 failed，点气泡重试，仍是同一个
`client_msg_id`，服务端幂等不会重复入库。

- 断线时发送会立刻失败并留在 M1b 的 outbox；连上后 outbox 自动补发，但 UI 不会
  自动把 failed 变成 sent，需要用户点一次重试（重试拿回同一个 id）。
- 图片：先本地 `Image.file` 直接进列表（pending），`social_image_upload` 成功后
  再发消息；上传失败也在气泡上标红重试。上传前用 `image_picker` 压到长边 ≤1600、
  质量 85，>10MB 直接标失败不发请求。

## 消息顺序与分页

- `ChatStore.entries`：服务端消息按 `id` 升序；pending 统一排末尾、按发送序号。
  同 id 覆盖（撤回/补拉后的字段更新）。WS 推送与 HTTP 补拉重叠时只保留一条。
- 加载更早只取 `before_id` 一页，合并进同一张 map，不重建列表；分页和 WS 新消息
  互不覆盖。服务端 `has_more_before=false` 或空页后不再请求。
- 撤回不删行：把内容清空、`is_recalled=1`，气泡显示「已撤回」，列表不跳动。

## WS 实时

- `AuthGate`：`signedIn` 时 `realtimeConnection.start()`，`signedOut` 时 `stop()`；
  build 里 watch `realtimeLifecycleProvider`（进后台断开、回前台重连 + 游标补拉）。
- `ChatController` 订阅 `connection.events`：只收本群、非自己、id>0 的 `group` 帧；
  按 id 去重插入。断线补拉（M1b `HttpCatchUpSource`）产生的事件也走同一入口。
- 断线/正在重连时消息流顶部显示一条细提示条（`errorContainer`），`connected` 后消失。
- 服务端 `social_recall` 不发布 WS 事件，所以**别人撤回**要等刷新/重连补拉才看得到；
  自己的撤回是本地立即生效。

## 页面细节

- 群列表用 `CupertinoSliverRefreshControl`；行内：群头像、名称、`未加入`/`@我` 标记、
  最后一条摘要（昵称：内容/[图片]/[视频]）、`formatGroupTime`（今天 HH:mm，否则 MM-DD）、
  未读红点（>99 显示 99+）。
- 聊天页 `ListView(reverse: true)`，首帧贴底；滚到 `maxScrollExtent - 240` 拉更早。
  `PageBody` 内布局，输入框随键盘上移；底部 `SafeArea(top:false)`。
- @我：消息 `at` 含我的 id 或 0 时整行淡色高亮并显示「@你」；只渲染不跳转。
- 图片消息按 `image_w/h` 等比缩放到最大 200×260，点击全屏 `InteractiveViewer` 查看，
  右上角关闭；未做保存。
- 长按自己未撤回的消息 → 确认框 → `social_recall`；失败弹人话。
- 非成员进群：消息可读，底部输入区换成「加入功能下一批」的说明。

## 测试

新增：

- `test/social/chat_store_test.dart`：id 去重/升序/同 id 覆盖、整页重复合并、
  分页与 WS 交错、pending 顺序、pending→sent、failed→retry→sent、撤回不删行、
  `client_msg_id` 长度、@我判断。
- `test/social/chat_controller_test.dart`：首屏加载与 `social_read` 上报最大 id、
  `before_id` 分页合并、乐观发送 pending→sent、失败标红→重试、WS 去重/乱序插入/
  其它群与自己消息忽略、重连提示条出现与消失、撤回占位。
- `test/api/social_api_test.dart`：群列表/群详情/消息分页/已读/发送/撤回/图片上传的
  请求形态与解析（含 `before_id`、图片尺寸、multipart `file`）。

## CI

- Flutter run `47714305000`（commit `34adbf9`）：`flutter analyze` **No issues found!**，
  `flutter test` **165 tests passed**，debug 与 release APK 均构建成功。
- Android run `47714304998`（同 commit）：`assembleRelease` / `assembleDebug` 成功。
- release 包 `versionName 1.1.28` / `versionCode 166`，同签名 `pm install -r` 覆盖升级成功。

## 真机验证（PHK110 / Android 16，1240x2772 / 560dpi）

截图取自 `1.1.28+166` 的 release 包（与 `34adbf9` 同一套 UI；之后只把临时调试截图
从提交里剔除，代码未改）。

| 场景 | 证据 |
|---|---|
| 群列表：测试群未读 1、`@我`、最后一条摘要与时间、非成员群「未加入」 | `docs/screenshots/m3c1-groups.png` |
| 消息流：反向列表贴底、系统消息、`@我` 整行高亮、自己消息右对齐 | `docs/screenshots/m3c1-chat.png` |
| 发送中（pending）：限速 1.5s 后发文字，气泡立即出现、半透明并显示「发送中…」 | `docs/screenshots/m3c1-pending.png` |
| 图片消息：1200x800 原图上传后按比例显示，点击可全屏 | `docs/screenshots/m3c1-image.png` |
| 撤回后：图片气泡变成「已撤回」占位，行仍在、id/时间不变 | `docs/screenshots/m3c1-recalled.png` |
| 断线提示条：关 Wi-Fi/数据后列表顶部细条「连接已断开，正在重连…」 | `docs/screenshots/m3c1-offline.png` |

另外验证了：

- **WS 实时**：用 Python `websockets` 以 `action` 账号连 `/ws` 向测试群发送，
  前台聊天页未刷新即出现新气泡（截图之外的操作验证）。
- **未读清零**：进群打开消息流后，服务端 `social_groups` 里该群 `unread` 从 1 变 0；
  返回群列表时 `invalidate(socialGroupsProvider)` 重拉。
- **图片发送**：从系统相册选 1200x800 图 → `image_picker` 压到长边 ≤1600/质量 85 →
  `social_image_upload` → WS `social_send`，气泡从本地文件变成服务端 URL。
- 键盘弹起时消息流与输入区一起上移，最后一条消息不被盖住。

### 测试数据清理

- 测试群 `id=63`「M3c 测试（勿进）」用 `admin_group_delete` 删除成功：
  群行与 `social_messages` 全部删除（再查 `social_messages?group_id=63` 返回
  `群组不存在或已停用`），`admin_groups` / `social_groups` 都不再包含它。
- 服务端 `admin_group_delete` **不清理** `social_group_members` / `social_reads` /
  `social_mutes`，这两个测试账号的成员/已读行会成为孤儿行。
- 上传到对象存储的两张图片（`/chat/...jpg`）没有删除接口，仍留在 S3。
- 未向任何真实群发消息，未做禁言/踢人等写操作。

## 未实现 / 未验证

1. 群公告、成员列表、禁言管理、踢人、建群、加群/退群：M3c-2。
2. 视频消息、引用回复 UI、@ 选择器、群相册：本批不做（服务端字段已解析）。
3. 别人撤回不会实时推送（服务端 `social_recall` 没有 publish）；需刷新/重连补拉。
4. 非成员只能看，不能发言；「加入群聊」按钮下一批。
5. 图片只预览+关闭，没有保存到相册。
6. 发送依赖 WS 在线；断线时自动补发在 outbox，但 UI 需要用户点重试才变 sent。
7. **失败气泡（红色 + 点重试）只由单测覆盖**，真机没有单独截图：需要先断网再发，
   当时手机由用户占用，没有继续制造断网发送。
8. 群列表**下拉刷新**接了 `CupertinoSliverRefreshControl`，但自动化
   `input swipe` 没能触发刷新（两次都没更新列表），未取得真机证据。
9. WS 的 `group` 帧不带 `avatar`，实时收到的新消息在下次 HTTP 加载前用首字占位；
   自己发的 pending 用本地用户头像。
10. 截图里测试群/消息已在验证后删除，图片仍留在 S3（见上）。
