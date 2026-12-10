# M3d-2：通知中心 + 抽奖

范围：通知列表（分页/已读/删除/按类型跳转/卡密复制）、底部导航未读合并、
抽奖页（次数、揭晓动画、结果卡密、记录）。不改后端；不做用户主页、下载中心（M3e）。

> **本批不装真机**：设备电量约 10%、未充电、锁屏。只交付代码、单测、CI 与文档；
> 真机验收与截图待设备可用时补。所有测试使用 MockClient 假接口，**没有调用真实
> `lottery_draw`**，不会消耗真实账号的抽奖配额。

## 入口

- 「我的」tab →「消息」区块 →「通知中心」/「抽奖」；
- 通知列表里 `type=lottery` 的通知点开进入抽奖页；
- `link` 为 `msg:` / `notice:` / `group:` 的通知进入对应群聊，`pm:` 进入对应私聊。

## 契约对照

字段来自 `fengling-server/openapi/paths/lottery-notify.yaml`（本地忽略目录，未入库）。

| action | 客户端 | 说明 |
|---|---|---|
| `notifications` | `FenglingApi.notifications` | `{list,total,unread,unread_by_type,page,page_size}`，id DESC；`unread` 是全站未读总数 |
| `notification_read` | `FenglingApi.notificationRead` | `all=1` 全部已读，否则 `id`；返回剩余未读 |
| `notification_delete` | `FenglingApi.notificationDelete` | 只带 `id` |
| `lottery_info` | `FenglingApi.lotteryInfo` | 次数、开关、时段、奖项 |
| `lottery_draw` | `FenglingApi.lotteryDraw` | 无参数也必须 POST（`ApiClient.post`），禁止 GET |
| `lottery_records` | `FenglingApi.lotteryRecords` | `{list,total,page,page_size}` |

`lottery_draw` 在真实环境会消耗配额；单测全部 mock，禁止在自动化里打真实接口。

## 结构

新增：

```
lib/src/models/notification.dart            # 通知 + 卡密提取
lib/src/models/lottery.dart                 # 抽奖信息/结果/记录
lib/src/social/notification_store.dart      # 分页合并、去重、已读单向、删除
lib/src/social/notification_controller.dart
lib/src/social/lottery_controller.dart      # 抽奖状态机 + 揭晓闸门
lib/src/pages/notifications_page.dart
lib/src/pages/lottery_page.dart
test/api/notification_api_test.dart
test/social/notification_store_test.dart
test/social/lottery_controller_test.dart
```

修改：

- `models/parsers.dart`：通知/抽奖解析。
- `api/fengling_api.dart`：6 个接口。
- `network/api_client.dart`：`post()` 与 `object(forcePost: true)`，只用于无参数写操作。
- `social/social_providers.dart`：`notificationsProvider`、`lotteryProvider`、
  `combinedUnread()`。
- `pages/shell_page.dart`：底部「我的」红点改为私聊 + 通知合并总数。
- `pages/profile_page.dart`：加「通知中心 / 抽奖」入口。
- `design/components/content_list_row.dart`：副标题增加 `subtitleMaxLines`（默认 1，
  通知正文用 3 行），不影响原调用方。

## 抽奖动画方案

- 页面持有 `AnimationController`，时长 `AppMotion.count * 3`（1.8s），曲线
  `AppMotion.settle`（prism 的 dropletSpring），不引第三方动画库。
- 一列奖项文字（奖项名循环 6 遍 + 中奖结果）放在固定 72dp 窗口里，按
  `Transform.translate` 向上滚过；曲线夹到 `[0,1]`，结束时最后一格正对窗口。
- 揭晓闸门在 `LotteryController`：请求成功先进入 `spinning`，`result` 仍为 null；
  动画 `completed` 后才 `reveal()`，结果卡与卡密这时才出现。减少动效开启时跳过动画、
  直接 reveal。
- 关闭页面时若动画未完成，下一次进入会直接 reveal 暂存结果，不会永久卡在「抽奖中」。

## 状态与边界

- **未读**：通知 `unread` 与服务端返回的剩余未读对齐；本地标已读/删除立即扣减，
  下拉刷新以服务端为准。底部红点 = `pm_conversations.total_unread + notifications.unread`，
  夹到非负，只显示一个 `UnreadBadge`。
- **已读不可逆**：`NotificationStore.markRead` 对已读项返回 false，不重复扣未读。
- **分页**：按 id 去重、保持 id DESC；满页且有新增且未到 total 才继续翻，
  服务端忽略分页时不会无限重复。
- **删除**：先请求 `notification_delete`，成功才从列表移除；失败提示并回弹。
- **抽奖按钮**：本地预拦开关/时段/冷却/每日/每周/总次数；次数用完时禁用并给出
  获取方式文案，服务端仍会再判一次。
- **失败文案**：`lottery_draw` 的业务错误（次数用完、奖品发完等）与网络错误都显示在
  页面通知卡里，不会静默消失；返回 `code` 为空时页面显示「这次没有抽到奖品」。

## 限制 / 未实现

- `lottery_records` 契约没有卡密使用状态（`status`）。客户端会解析可选的
  `status`（used/unused）并在有值时显示「已使用/未使用」；当前线上不返回，所以记录行
  实际只显示时间、奖项与卡密类型。要完整显示状态需要后端补字段，本批不改后端。
- 通知深链只到群聊/私聊会话，不定位到具体消息 id（现有 `GroupChatPage` 没有
  `messageId` 定位参数，M3d-1 私聊页也没有）。
- 真机未验收：红点合流、抽奖动画观感、通知左滑手感、卡密复制。

## 测试

- `notification_store_test`：分页合并去重、整页重复停止、刷新替换、已读不可逆、
  服务端未读覆盖、删除扣未读、红点合并计算、卡密提取。
- `lottery_controller_test`：次数不足不发请求、成功进入 spinning 且 reveal 前
  `result == null`、业务失败、网络错误、`lottery_draw` 必须 POST。
- `notification_api_test`：通知/抽奖解析（含字符串数字、0/1 布尔）、已读/删除参数、
  POST 空请求体、记录可选状态。

## CI

见本批 push 后的 `gh run view <id>`；要求 analyze 0、test 全过、release APK。

## 通知中心去噪（2026-12-11）

列表只保留系统 / 审核 / 抽奖类；`pm` 与 `social`（群消息、@、群公告）在客户端过滤，
未读数用服务端的 `unread_by_type` 扣掉这两类，避免「列表空着但红点还在」。
`NotificationStore` 仍保留全部条目（分页、总数、翻页逻辑不变），过滤只发生在
页面渲染与未读汇总；深链打开私聊/群聊的能力不受影响。
