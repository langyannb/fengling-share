# M3c-2：群管理与群扩展

范围：群成员/禁言/踢人、加入/退出、群公告、全体禁言、群相册、视频消息。
同时补 M3c-1 的两个真机缺口：失败气泡点重试、群列表下拉刷新。
不改 `fengling-server/`。

## 结构

| 文件 | 职责 |
|---|---|
| `lib/src/models/social.dart` | 新增 `SocialGroupMember` / 成员分页、`GroupImage` / 相册分页、`VideoConfig`、`UploadedVideo` |
| `lib/src/models/parsers.dart` | 上述模型的解析（成员 `role` 是群角色，全站角色在 `global_role`） |
| `lib/src/api/fengling_api.dart` | 加入/退出、成员分页、相册分页、公告/全群禁言/免打扰、禁言/解除/踢人、`video_config`、视频上传 |
| `lib/src/social/group_rules.dart` | 纯规则：角色文案、能否操作成员、禁言状态、公告空/长、视频大小/时长上限、相册空态 |
| `lib/src/pages/group_info_page.dart` | 群信息：公告编辑/查看、成员入口、相册入口、免打扰、全体禁言、加入/退出 |
| `lib/src/pages/group_members_page.dart` | 成员列表（角色/禁言状态/分页），全站管理员点人弹操作 |
| `lib/src/pages/group_album_page.dart` | 群相册网格、分页、点开全屏 |
| `lib/src/pages/video_player_page.dart` | `video_player` 全屏播放网络视频 |
| `lib/src/pages/group_chat_page.dart` | 群信息入口、公告条、视频按钮/气泡、全员禁言禁用输入、非成员加入入口 |
| `lib/src/pages/groups_page.dart` | 非成员行显示「加入」；下拉刷新改弹性 physics |
| `lib/src/social/chat_controller.dart` | `sendVideo`（开关/大小/时长预检 + 上传 + WS）、`updateGroup` |
| `lib/src/social/chat_store.dart` | pending 支持视频字段；`markSent` 保留视频类型 |
| `lib/src/browse/widgets/image_viewer.dart` | 聊天页与相册共用的全屏图片 |

## 权限规则（以服务端为准）

- 公告 `social_group_notice_set`、全体禁言 `social_group_allmute_set`、
  禁言 `admin_user_mute`/`admin_user_unmute`、踢人 `admin_group_member_remove`
  都走 PHP `require_admin()`：只有**全站** `role=admin` 能调。
  群角色 `owner/admin` 不够；因此 App 只在当前登录用户 `role == 'admin'` 时显示这些入口。
- 不能禁言/移除自己，也不能禁言另一个全站管理员（服务端 `不能禁言管理员`）；
  `canModerateMember()` 在点人前就挡住，避免请求后报错。
- `social_mute_set` 是当前用户自己的群免打扰，不是禁言。
- 建群只有后台 `admin_group_save`，App 侧没有建群接口：本批只做加入/退出。
  管理员加入时服务端会把群角色写成 `owner`（成员页可见「群主」）。

## 页面行为

- **成员列表**：头像/昵称、群角色标签（群主/管理员）、禁言状态（`禁言中 · 剩余…`，红色）；
  分页 30，滚到底加载下一页。全站管理员点成员弹出：禁言 10 分钟 / 1 小时 / 永久、
  取消禁言（已禁言时）、移出群聊（确认框）。
- **加入/退出**：群列表非成员行显示「加入」，点后 `social_group_join` 并重拉列表；
  群信息页可「加入群聊」/「退出群聊」，退出前确认，退出后聊天页自动关闭。
  非成员在聊天页底部看到加入按钮，不再只是说明文字。
- **群公告**：聊天页顶部公告条（单行，点开看全文）；群信息页公告卡，管理员点「编辑」
  弹 500 字输入框，普通成员点开只读全文。保存后返回聊天页会重拉群详情更新公告条。
- **全体禁言**：管理员开关；普通成员（`role != admin`）输入区替换成「全员禁言中」，
  管理员仍可发言并在输入区上方显示「全员禁言中（管理员仍可发言）」。
- **群相册**：3 列网格，`social_group_images` 分页 30，点图全屏缩放；空/错误态有提示。
- **视频消息**：相册旁新增视频按钮，`image_picker.pickVideo` 选片；发送前用
  `video_config` 检查开关、`max_mb` 大小和 60 分钟时长（用 `video_player` 读本地时长），
  超限直接标红并给出具体文案，不静默失败。上传后走 WS `msg_type=video`；
  气泡显示时长与播放按钮，点开 `video_player` 全屏播放。
- **失败重试**：沿用 M3c-1 的红色边框气泡 +「发送失败 · 点击重试」；点气泡用同一
  `client_msg_id` 重发，服务端幂等。断线时 outbox 会补发，但 UI 仍需点一次重试才变 sent。

## 测试

新增 `test/social/group_rules_test.dart`：角色文案、全站管理员权限、不能操作自己/管理员、
禁言状态（无/有剩余/永久）、公告空与长文本、视频大小/时长上限、相册空态。

`test/api/social_api_test.dart` 增补：加入/退出、成员分页（群角色、禁言、`global_role`）、
相册分页、公告/全体禁言/免打扰请求、禁言/解除/踢人请求、`video_config`、
视频 multipart 上传解析。

## CI

- Flutter run `47717967297`（commit `a892a46`）：`flutter analyze` 通过，`flutter test` 全过，
  debug 与 release APK 构建成功；Android run `47717967238` 同 commit 构建成功。
- 最终 commit `a1e26b1`（群列表 physics 改成弹性，Android 上才能看到刷新转圈）：
  Flutter run `47729523595`、Android run `47729523558`，均成功；
  release 包 `versionName 1.1.29` / `versionCode 167`，同签名覆盖安装成功。
- 除「下拉刷新」截图取自 `a1e26b1` 的包外，其余截图都来自 `a892a46` 的同一套代码。

## 真机验证（PHK110 / Android 16，1240x2772）

除刷新外截图均取自 `1.1.29+167`（`a892a46`）release 包。

| 场景 | 证据 |
|---|---|
| 成员列表：群主/管理员标签、加入时间、3 位成员 | `docs/screenshots/m3c2-members.png` |
| 禁言：对测试成员 `test` 禁言 10 分钟，列表显示「禁言中 · 剩余 10 分钟」 | `docs/screenshots/m3c2-mute.png` |
| 群公告：管理员编辑后，聊天页顶部出现公告条并可点开全文 | `docs/screenshots/m3c2-notice.png` |
| 全员禁言：普通成员（`m3c2tester`）输入区变成「全员禁言中」 | `docs/screenshots/m3c2-allmute.png` |
| 群相册：3 列网格，2 张测试图，点开全屏 | `docs/screenshots/m3c2-album.png` |
| 视频消息：视频气泡 0:10，点开 `video_player` 播放中 | `docs/screenshots/m3c2-video.png` |
| 失败重试：断 WS 后发 `retrytest`，红色边框 +「发送失败 · 点击重试」 | `docs/screenshots/m3c2-retry.png` |
| 下拉刷新：弹性 physics 下拖动，列表下移且转圈可见（最终 commit 新包） | `docs/screenshots/m3c2-refresh.png` |

另外验证：

- 恢复网络后点失败气泡，气泡变回蓝色 sent（服务端消息 id 839，时间 09:23:37）；
  重试同一 `client_msg_id` 没有重复入库。
- 公告编辑弹窗、成员操作弹窗、禁言成功提示、相册、视频播放均在真机点按。
- 视频上传路径：App 从系统视频选择器选片后确实发起了 `social_video_upload`，
  选中的非测试视频被服务端以「只支持 mp4 / mov / mkv / webm」拒绝（请求在 S3 写入前失败）；
  随后用同一接口上传已知可用的测试 mp4 并发出视频消息，播放成功。
  这次选片没有再冒用用户相册里的其它视频。

## 测试数据清理

- 测试群 `id=64`「M3c2 测试（勿进）」：先对 `action`/`m3c2tester` 调
  `admin_group_member_remove`，再 `admin_group_delete` 删除，`social_messages` 随群删除。
  服务端删除群不清理成员/已读行：管理员自己（user 1）的成员行与 3 个测试账号的
  `social_reads` 会留下孤儿行（群已不存在，接口无法再按群清理；与 M3c-1 相同）。
- 测试成员 `m3c2tester`（id=260）用 `admin_user_delete` 删除；`action`（id=8）
  只做加入/禁言测试，最后解除禁言并移出群，不删除账号。
- 未加入/操作任何真实群；只进入自建测试群。
- S3 上本轮产生的测试文件共 **3 个**：2 张 PNG（群相册）+ 1 个 mp4（视频消息）。
  没有 S3 删除接口，未做删除；被服务端拒绝的用户相册视频没有写入 S3。
- 手机相册里 push 进去的 `DCIM/Camera/m3c2_test.mp4` 已删除。

## 撤回推送的结论（只查不改）

- PHP `social_recall` 只 `UPDATE social_messages SET is_recalled=1...`，之后直接
  `json_out`；没有调用 WS 网关的 `/internal/publish`，也没有 SSE 发布。
  `pm_recall` 同样只改库。
- Go WS 网关没有 recall 事件类型；`PublishByID` 只读取 `is_recalled=0` 的消息并 fanout，
  而且只有新消息发送路径会调用。SSE 的 `stream` 轮询查询也过滤 `is_recalled=1`，
  不会把已有消息的撤回变化推给客户端。
- 结论：**Go WS 和 PHP 两边都缺**。App 里别人撤回仍需刷新/重连补拉，自己的撤回本地立即生效。

## 未实现 / 未验证

1. App 没有建群入口（只有后台 `admin_group_save`）；加入/退出已实现，但「加入」按钮
   未在真机点按（避免误加真实群），接口与列表状态已有单测。
2. 全群禁言开关的**管理员 UI 点按**未在真机成功（截图中的禁言状态由 API 设置）；
   普通成员输入禁用已真机验证。
3. 踢人/取消禁言的 UI 菜单已验证出现，但真机执行在清理阶段用 API 完成，未逐项截图。
4. 视频从 App 相册选择测试片未成功：系统选择器里没有扫到 push 的测试 mp4，
   第一次选到了用户相册里的非测试视频（被服务端拒绝，未写入 S3）；成功视频消息
   用同一上传接口的已知 mp4 验证。App 内选片→上传→发送的完整链路未取得成功截图。
5. 别人撤回不实时推送（见上）。
6. 相册只有图片，没有视频缩略图；视频气泡不显示首帧封面，只有时长和播放按钮。
7. `social_group_members` 的 `role` 是群角色，不能拿它判全站管理员；UI 用 `is_admin`。
