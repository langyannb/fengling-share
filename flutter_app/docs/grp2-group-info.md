# GRP-2：群资料页与成员管理（第二批）

范围：群资料页改版、成员列表分组与搜索、公告展开/编辑、退出群、非成员加入。
不改后端，不建群，不动 `shell_page.dart` / `settings_page.dart` /
`appearance_page.dart` / `design/tokens.dart`。

## 一、实现清单

### A. 群资料页（`group_info_page.dart`）

| # | 要求 | 实现 |
|---|---|---|
| A1 | 大图/首字头像 + 群名 + 成员数 | 76dp 头像；有 `icon` 用图，没有就用群名散列色 + 首字（与群列表同一套 `groupAvatarColor`）；下方群名、成员数，非成员加一行红字「你还不是这个群的成员」 |
| A2 | 成员横排预览 | 取 `social_group_members` 第一页 8 人，横排最多 6 个头像；整张卡可点进成员列表，右上角显示总人数 + chevron |
| A3 | 公告卡可展开 | 超过 80 字（约三行）收起为 3 行 + 「展开全文 / 收起」，用 `AnimatedSize` + `AppMotion.enter/fade`；空公告显示「暂无公告」 |
| A4 | 操作区 | 按 `groupActionsFor()` 生成：消息免打扰、置顶群聊、查找聊天记录、群相册、全体禁言（全站管理员）、退出群聊（危险色）；行间用 `prism.Divider` |
| A5 | 进入方式 | 聊天页右上角群信息按钮，沿用 `PageBar` actions |

### B. 成员列表（`group_members_page.dart`）

| # | 要求 | 实现 |
|---|---|---|
| B1 | 分组 | `groupMemberSections()`：群主 → 管理员 → 成员，空组不显示；组内保持服务端顺序（`joined_at ASC, id ASC`） |
| B2 | 搜索 | 顶部 `prism.SearchField`；输入防抖 300ms，带 `keyword` 请求 `social_group_members`（服务端同时匹配 nickname/username）；搜索时重置分页 |
| B3 | 每行角色与禁言 | 群主/管理员用 `prism.Chip`；禁言中显示红字「禁言中 · 剩余…」 |
| B4 | 管理员操作 | 全站管理员对可操作成员点按或长按弹面板：禁言 10 分钟 / 1 小时 / 永久、取消禁言、移出群聊（二次确认）；不能操作自己和其他全站管理员 |
| B5 | 分页 | 保持 30/页，滚到底加载下一页；搜索和翻页用请求序号丢弃过期响应 |

### C. 公告

- 全站管理员（`role=admin`）可编辑，`social_group_notice_set`，500 字上限；
- 普通成员只读，长公告可展开；
- 保存成功后在资料页 `setState` 立即换成本地新公告，返回聊天页时聊天页重拉 `social_group` 更新顶部公告条。

### D. 退出群

- 操作区「退出群聊」→ 确认框（带群名）→ `social_group_leave`；
- 成功后 `pop(GroupInfoResult.left)`，聊天页收到后一起退出；群列表返回时 `invalidate(socialGroupsProvider)`，该群从列表消失；
- 失败留在资料页并提示服务端原文。

### E. 加入群

- 非成员资料页只显示查找/相册 + 底部「加入群聊」；
- `social_group_join` 返回最新成员数，本地立即切到成员态并重拉成员预览。

## 二、建群结论：由后台完成

- 用户端契约 `community.yaml` 只有 `social_group_join` / `social_group_leave`，
  没有 `social_group_create` / `group_save`；
- 建群只在后台 `admin-groups-messages.yaml` 的 `admin_group_save`（`require_admin()`）；
- 旧版 Kotlin：`grep -rn "建群\|创建群\|createGroup\|create_group" app/src/main` 无结果；
  `ApiClient.kt` 只有 `social_group_join` / `social_group_leave` / `social_group_notice_set`；
  `GroupInfoScreen.kt` 头注释也只有加入/退出。
- 因此本批**没有加建群接口，也没有做建群 UI**。建群由后台完成。

## 三、权限（以服务端为准）

| 操作 | 接口 | 条件 |
|---|---|---|
| 改公告 | `social_group_notice_set` | 全站 `role=admin` |
| 全体禁言 | `social_group_allmute_set` | 全站 `role=admin` |
| 禁言/解禁 | `admin_user_mute` / `admin_user_unmute` | 全站 `role=admin`，不能操作自己/其他管理员 |
| 踢人 | `admin_group_member_remove` | 全站 `role=admin` |
| 免打扰 | `social_mute_set` | 当前用户、已入群 |
| 退出 | `social_group_leave` | 已入群（契约允许群主/最后一人退出，群不会自动解散） |

群角色 `owner/admin` 不够调管理接口，所以页面只按全站 `isAdmin` 展示管理入口；
成员列表仍显示群角色标签。

## 四、限制（已知）

- **查找聊天记录只搜客户端已加载的消息**：`social_messages` 没有 keyword/搜索参数，
  后台 `admin_social_messages` 才有关键词检索。页面顶部明确写「只搜索已加载的 N 条消息」，
  选中结果回到聊天页定位并高亮；更早历史需要先在聊天页上滑加载。
- **置顶仅本机**：`SocialGroup` 没有置顶字段（群列表 GRP-1 的结论），
  沿用 `SharedPreferences` 键 `group_pins_<userId>`；本批在资料页改了置顶后，
  群列表返回时会重读本机 prefs。
- 公告是纯文本：链接不可点、没有富文本。
- 成员搜索走服务端 keyword；一次一页，按输入防抖重拉。

## 五、测试

`test/social/group_rules_test.dart` 新增：

- 操作集：成员（免打扰/置顶/查找/相册/退出）、非成员（查找/相册/加入）、
  全站管理员多「全体禁言」、退出后翻成非成员；
- 公告权限：只有全站管理员能改；
- 成员分组：群主/管理员/成员顺序、组内顺序、空组不出现、未知角色归成员；
- 公告空/长文本边界；
- 聊天记录搜索：正文匹配、忽略大小写、最新在前、空关键词与撤回消息不返回。

## 六、CI

Flutter run `47877322719`（commit `3730095`，分支 `feat/grp2`）：

- `flutter analyze`：error=0、warning=0、info=0，`issues=0 exit=0`；
- `flutter test`：`+376: All tests passed!`；
- `flutter build apk --debug` / `--release`：两个 APK 均构建成功（release 21.9MB）。

## 七、真机截图

（按安排等 UI 会话用完设备后再补；本批不装包。）

## 八、还缺的群功能（只列，不做）

1. 建群 / 改群名 / 群头像 / 群简介（只有后台 `admin_group_save`）；
2. 转让群主、设置/取消群管理员（契约没有改群角色的接口）；
3. 群邀请链接 / 二维码 / 入群审批（`social_group_join` 按 group_id 直接成功）；
4. 服务端历史消息搜索；
5. 群主退群后的归属（最后一人退出后群仍在，无自动解散/转让）；
6. 成员备注、按角色筛选、成员列表里的用户主页入口；
7. 公告历史、置顶公告、公告富文本/链接；
8. 禁言原因填写（接口支持 `reason`，UI 目前不填）、全员禁言定时；
9. 群文件 / 群视频（相册目前只有图片）；
10. 置顶服务端同步（现在仅本机）；
11. 群邀请/分享卡片、群二维码；
12. 退群/被踢后的本地聊天缓存与未读清理。
