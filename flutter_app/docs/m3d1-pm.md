# M3d-1：私聊

范围：私聊会话列表、消息流、乐观发送（文字/图片）、撤回、WS 私聊事件、
底部「我的」tab 的私聊总未读红点。不改后端，不改群聊逻辑；不做通知中心与抽奖
（M3d-2）。

> **本批不装真机**：设备电量低、未充电且处于锁屏。本文不包含真机截图，
> 待设备可用时统一补（见文末）。

## 入口

私聊入口放在 **「群组」tab 顶部** 的「群组 / 私聊」分段控件，与旧 Kotlin 版
`SocialScreen` 的 `LiquidSegmentedBar` 一致（旧版也是从群组页切到私聊列表）；
没有塞进「我的」。底部导航的未读红点仍按要求挂在「我的」tab 上。

打开会话的链路：群组 tab → 私聊 → 会话行 → `PmChatPage`。

## 契约对照

`fengling-server/openapi/paths/profile-pm.yaml` 不在本仓库，字段按旧 Kotlin
`ApiClient`（2026-10-04 契约 A 节）与 `PmScreen.kt` / `PmChatScreen.kt` 对齐：

| action | 客户端 | 说明 |
|---|---|---|
| `pm_conversations` | `FenglingApi.pmConversations` | `{list,total_unread}`；第一页不带分页参数（与旧版同样的 GET），第 2 页起带 `page/page_size` |
| `pm_messages` | `FenglingApi.pmMessages` | `conv_id` 与 `user_id` 二选一；`before_id` 取更早一页；返回 `{conv_id, other, list, has_more_before, unread, first_unread_id, my_id}` |
| `pm_read` | `FenglingApi.pmRead` | 进会话首屏加载完成后调一次，带当前最大消息 id |
| `pm_recall` | `FenglingApi.pmRecall` | 长按自己的消息 → 确认框 → 撤回 |
| `pm_send` | **未使用** | 发送走 WS `send` 帧（与群聊同一套 `OutgoingSend`/ack/outbox），HTTP `pm_send` 不会 fanout，因此不保留第二套发送路径 |
| 图片上传 | `social_image_upload` | 契约要求私聊图片先走群聊图片上传，拿 `chat/` 前缀直链，复用 `socialImageUpload` |

`pm_conversations` 的 `page/page_size` 是防御性写法：服务端若忽略分页参数会整页
重复，`PmConversationStore` 按 `conv_id` 去重后把 `hasMore` 置 false，不会无限翻页。

## 结构

新增：

```
lib/src/models/pm.dart                     # PmPeer / PmMessage / PmConversation / 两页
lib/src/social/pm_conversations_store.dart # 会话分页合并/去重、总未读、本地已读
lib/src/social/pm_conversations_controller.dart
lib/src/social/pm_chat_controller.dart     # 私聊版状态机，复用 ChatStore
lib/src/social/chat_bubble.dart            # 群聊+私聊共用气泡/离线条/更早加载条
lib/src/pages/pm_chat_page.dart
lib/src/pages/pm_conversations_list.dart
lib/src/design/components/unread_badge.dart
test/api/pm_api_test.dart
test/social/pm_conversations_test.dart
test/social/pm_chat_controller_test.dart
```

修改：

- `models/parsers.dart`：新增 pm 解析。
- `api/fengling_api.dart`：新增 4 个接口。
- `social/chat_store.dart`：`newClientMsgId` 增加可选前缀（p/g），逻辑不变。
- `social/social_providers.dart`：新增 `pmConversationsProvider`（外壳红点与会话列表共用）。
- `pages/group_chat_page.dart`：把私有 `_MessageRow`/`_OfflineBanner`/`_olderLoader`
  原样移到 `social/chat_bubble.dart`，群聊行为不变，只换引用名。
- `pages/groups_page.dart`：顶部加「群组 / 私聊」分段；未读红点改用共享 `UnreadBadge`。
- `pages/shell_page.dart`：改 `ConsumerStatefulWidget`，在「我的」tab 图标上叠未读红点。

## 共用聊天 UI（2026-12-11）

私聊与群聊共用同一套聊天组件，页面只留回调：

| 组件 | 位置 | 负责 |
|---|---|---|
| `ChatMessageList` | `social/chat_message_list.dart` | 反向列表、日期/未读分隔、上滑补更早、引用跳转高亮、回到底部、空态 |
| `ChatComposer` | `social/chat_composer.dart` | 附件（图片/视频）、胶囊输入框、圆形发送、引用条 |
| `ChatMessageRow` | `social/chat_bubble.dart` | 气泡（prism `Surface` + `AppShape` 连续圆角）、时间、已读分隔、长按菜单、右滑引用 |

群聊页因此从 1137 行降到 661 行；私聊页拿到与群聊一致的引用、长按菜单
（复制/引用/撤回）、视频、回车换行、发送后保持键盘。撤回后整条从列表消失
（`ChatStore.entries` 过滤 `isRecalled`），不留占位。

## 复用的群聊实现

| 复用 | 位置 |
|---|---|
| 消息模型（气泡渲染） | `SocialMessage` + `ChatMessageRow`（原群聊 `_MessageRow` 提取） |
| 排序/去重/分页合并/乐观状态机 | `ChatStore`（`merge` / `markRecalled` / `addPending` / `markSent` / `markFailed` / `retry`） |
| 发送通道与幂等 | `WsConnection.send` + `OutgoingSend` + `Outbox`（同一 `client_msg_id` 重试） |
| WS 解析 | `PmMessageEvent` / `RecallEvent`（M1b/M3f-2 已解析，本次只按 `conv_id` 过滤） |
| 未读徽标 | `UnreadBadge`（从群列表提取） |
| 时间摘要 | `formatGroupTime` / `SocialLastMessage.summary` 同款文案 |

没有第二份 ChatStore，也没有第二份 `RecallEvent.fromData`。

## 行为细节

- **会话列表**：头像、昵称、最后一条摘要（撤回 → 「已撤回」，图/视频 → `[图片]`/`[视频]`）、
  时间、未读数；下拉刷新；滚动接近底部自动翻页。
- **消息流**：`ListView(reverse: true)`，上滑到顶补更早一页；首屏加载后 `pm_read`；
  进会话后列表/红点的未读立即扣减，返回时再刷新一次。
- **乐观发送**：文字/图片先出现 pending 气泡；图片先上传再发；失败红框 + 「点击重试」，
  重试沿用同一 `client_msg_id`。首次私聊用 `to_user`，ack 带回 `conv_id` 后改用它。
- **撤回**：长按自己的消息 → 确认 → `pm_recall`；WS `recall`（`conv_id`）把当前
  会话里的这条直接移出列表（不留「已撤回」占位），未知 id / 别的会话 /
  群聊形态（`group_id`）都不崩。
- **未读红点**：`pm_conversations.total_unread`，显示在「我的」tab 图标右上角，
  超过 99 显示 `99+`。

## 测试

- `pm_api_test`：会话/消息解析、`conv_id`/`user_id`/`before_id`、第一页 GET 与
  第二页分页参数、`pm_read`/`pm_recall` 参数。
- `pm_conversations_test`：分页合并去重、整页重复停止翻页、刷新整表替换、
  已读清零与总未读扣减（不为负）、未知 conv_id、空列表。
- `pm_chat_controller_test`：首屏加载 + 已读上报、上翻历史、首次发送 `to_user`→
  `conv_id` 切换、失败→重试同一 client_msg_id、WS 私聊消息过滤/去重、私聊 recall
  更新/忽略、撤回占位不删行、空会话。

## CI

Flutter run **47752000266**（commit `c3368dd`）：

- `flutter test`：`+221: All tests passed!`（私聊 5+6+8 条覆盖上面的用例）
- debug / release APK 均构建并上传
- `flutter analyze` 报 1 条 info（`use_null_aware_elements`，
  `pm_conversations_store.dart`），已改成 `?map[key]` 写法并随下一次 push 复跑。

## 真机验收（未执行）

设备当时电量低、未充电、锁屏，按本批约定不装包、不截图。待设备可用时补：

- 群组 tab 顶部「群组 / 私聊」分段与旧版观感一致性；
- 会话列表未读/时间/摘要；
- 私聊气泡、图片、失败重试、长按撤回；
- 「我的」tab 红点在进会话后的消失时机；
- 深色模式。

`pm_conversations` 分页参数与 WS `recall` 的线上行为也需真机/服务端确认
（当前 nginx 是否已把 recall 交给 Go）。
