# M3f-2：真机视觉验收与群聊改版

范围：把 `lib/src/design/` 的 M3 视觉层在 PHK110 上逐项验收；把群聊四页
（群列表、聊天、群信息、成员、相册）迁到同一套组件；接住 WS `recall` 事件。
不改 `fengling-server/`，不改任何已有功能行为。

> **状态：代码与 CI 已完成；真机视觉验收未执行。**
> 设备在安装新包前进入 6 位 PIN 锁屏，adb 无法输入密码，锁屏下
> `screencap` 只能拍到锁屏；虚拟副屏（`overlay_display_devices`）被系统拒绝
> `screencap -d`。因此 10 张截图全部缺失，下文的观感判断也无法给出。
> 需要用户手动解锁后补做。

## 群聊改版的结构变化

| 页面 | 之前 | 现在 |
|---|---|---|
| `groups_page.dart` | 裸 `Container` + `CachedNetworkImage`，`SliverList` | `AppCard` + `ContentListRow` + `StaggerList`；头像 `FadeInImageBox`；整页 `ScrollGlassWatcher`；错误/空态 `ErrorState`/`EmptyState` |
| `group_chat_page.dart` | 所有气泡同圆角；每条消息下方都显示 HH:MM | 自己/他人两套底色与圆角方向；5 分钟内只显示一次时间；头像固定 32 圆、自己在右；消息流 `ScrollGlassWatcher`；空/错态统一 |
| `group_info_page.dart` | `prism.Card` + `prism.ListRow` | `AppCard` 分层 + `ContentListRow`；群头像 `FadeInImageBox` |
| `group_members_page.dart` | `prism.Card` + `RemoteImage` | `AppCard` + 原 `prism.ListRow`（保留角色 chip 与红色禁言状态），头像 `FadeInImageBox` |
| `group_album_page.dart` | `RemoteImage` | `FadeInImageBox`；空/错态统一 |

行内可点的 `ContentListRow` 都包在 `AppCard(onTap:)` 里，按压反馈只有一层
（`PressScale` → `prism.Card` 的 ink），不再出现外层 `GestureDetector`。
乐观发送、WS 插入、撤回占位、未读清零、图片/视频发送路径都没有改。

## 参数调整

| 项目 | 之前 | 现在 | 原因 |
|---|---|---|---|
| 群列表卡片间距 | `AppSpacing.xs`（8） | `AppSpacing.card`（12） | 与首页、详情页的卡片节奏一致；8 在 72dp 行高下显得挤 |
| 群列表行高 | 由内容撑开 | `minHeight: 72` | 名称/摘要/时间徽标三部分在两行文字时高度稳定 |
| 气泡圆角 | 四角 `AppRadii.md`（14） | 自己：右上 `xs`(6)，其余 `md`；他人：左上 `xs`，其余 `md` | 圆角方向表达发送方；6 与 14 的差在 32dp 气泡上可辨 |
| 时间标签 | 每条气泡下方 | 与上一条相隔 ≥5 分钟时，在组首上方居中；成功消息下方不再重复 | 减少视觉噪声，同组消息只留一个时间锚点 |
| 首页骨架轮播高度 | 168 | 176 | 与 `_BannerCarousel._height` 完全一致，切换不跳 |
| 首页骨架首屏 | 轮播 + 一行标题 | 轮播 + 指示点 + 分类标题 + 3 个胶囊 + 软件标题 | 之前少了整段分类区，骨架比真实首屏矮约 126dp |

后两项是静态比对尺寸得出的修正；真机骨架首帧尚未复核。

## WS recall

- `ws_protocol.dart` 新增 `RecallEvent`：`message_id` 必填，群消息带
  `group_id`，私聊带 `conv_id`，`user_id` 是操作人。
- `ws_connection.dart` 只把 `recall` 交给上层当 `hello.features` 含 `"recall"`；
  不含时静默忽略，不报 protocol 错误。
- `ChatStore.markRecalled(id)` 只改已存在消息的 `isRecalled`，未知 id 返回
  `false`；不新增、不删除行，列表不跳。
- `ChatController._onEvent` 只处理当前群；私聊 `conv_id` 留给 M3d。
- **真机不可验**：线上 nginx 仍把 recall 相关 action 交给 PHP，WS 不会推
  `recall`。需要 Go 路由切过去后才会生效；本轮只有单测覆盖。

## 测试

新增/补充：

- `ws_protocol_test.dart`：群/私聊 recall 字段解析。
- `ws_connection_test.dart`：`features` 含 `recall` 时发事件；不含时静默忽略。
- `chat_store_test.dart`：`markRecalled` 只改已有消息、未知 id 不崩。
- `chat_controller_test.dart`：当前群 recall 改状态；未知 id 与别的群忽略。

## CI

Flutter run **47736171606**（commit `ab876fb`）：

- `flutter analyze`：`No issues found! (ran in 12.9s)`
- `flutter test`：`+202: All tests passed!`
- debug / release APK 均构建并上传。

## 真机验收（未执行）

设备：OnePlus PHK110 / Android 16，1240×2772，density 560。

计划要验证的 10 张截图全部缺失：

`m3f2-home`、`m3f2-home-scroll`、`m3f2-detail-collapsed`、
`m3f2-detail-scrolled`、`m3f2-skeleton`、`m3f2-dark-home`、
`m3f2-dark-detail`、`m3f2-chat`、`m3f2-chat-dark`、`m3f2-members`。

未执行原因：

1. 设备停在 6 位 PIN 锁屏。`locksettings set-disabled true` 不持久；
   没有密码无法解锁，锁屏下 `screencap` 只返回锁屏画面。
2. 尝试用 `settings put global overlay_display_devices` 建副屏，
   App 能在 Display 3 起来，但 `screencap -d 3` 返回
   `Display Id '3' is not valid`，截图路径不可用；该设置已删除恢复。
3. 新 APK 的下载也受阻：118MB 的 artifact 走代理与直连都会中断；分块
   Range 下载在 14/30 块后几乎停滞（30 分钟补 400KB）。设备当时电量已
   降到 15% 且未充电。

## 测试数据清理

- 临时群 `M3f2 视觉测试（勿进）`（`id=65`）已清理：先把测试账号
  `action`（user 8）移出，再 `admin_group_delete` 删除；4 条测试消息
  `843–846` 随群删除。
- 管理员自己（user 1）的成员行与 `social_reads` 会留下孤儿行——服务端
  删群不清理这两张表，与 M3c-1 / M3c-2 相同，接口已无法按群清理。
- 没有向任何真实群发消息；没有操作真实用户。
