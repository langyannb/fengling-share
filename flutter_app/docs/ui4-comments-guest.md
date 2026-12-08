# UI-4：游客模式与软件评论

> 分支 `feat/ui4`（基于 `feat/m3-pages`）。后端评论 action 与契约在
> `fengling-server`（`comments` / `comment_add` / `comment_delete` /
> `comment_admin_list`，契约 140/140，见 `openapi/paths/content.yaml`）。
> 本轮只改客户端，没动后端。

## 一、游客模式

### 入口

`AuthGate` 不再「无 token 就显示登录页」：`checking` 仍然是启动 splash，
`signedOut` 直接进 `ShellPage`（游客身份），`signedIn` 多包一层
`NotificationTapHost`。登录页变成普通页面，只在需要身份时 push。

登录成功时**不清导航栈**：登录页自己 `maybePop()` 回到原页面，详情页的
`ScrollController` 与列表位置都保留。只有退出/401 过期才
`popUntil(isFirst)`，把旧账号的页面清掉。

### 拦截点清单

统一的入口是 `lib/src/auth/require_auth.dart`：

- `requireSignIn(context, ref, action: ...)`：弹「登录后才能…」对话框，
  同意后 push `LoginPage`，返回「现在是否已登录」。
- `SignInHint`：页面内联提示（一句话 + 「去登录」按钮），用于评论区与私聊列表。

| 位置 | 游客行为 |
|---|---|
| 首页 / 分类 / 搜索 / 详情 / 网盘链接 | 直接可用（公开接口） |
| 评论列表 | 直接可用（`comments` 公开，`my_comment` 为 null） |
| 发表/编辑评论 | 发表区换成 `SignInHint`；控制器里 `signedIn == false` 时 `submit` 直接返回「登录后才能发表评论」，不发请求 |
| 删除评论 | 只对自己的评论显示长按入口；未登录时控制器直接返回提示 |
| 「我的」tab | `_GuestProfile`：游客卡片 + 登录 / 注册 + 设置 + 「登录后可以」清单 |
| 通知中心、抽奖 | 只在登录后的「我的」页面出现，游客没有入口 |
| 群列表 | 直接可用（`social_groups` 公开，游客未读为 0） |
| 加入群聊 | `GroupsPage._join` → 需要登录 |
| 进群 / 看群消息 / 发言 | `GroupsPage._open` → 需要登录（`social_messages` 契约要求登录） |
| 私聊分段 | 分段切换与 `PmConversationsList` 双重拦截，内联「私聊需要登录」 |
| 通知点击跳转 | 只在 `signedIn` 时挂 `NotificationTapHost` |
| 设置页 | 游客也能进（主题、存储、关于都是本机的；账号卡片按 `user == null` 隐藏） |

### 网络层

- `pmConversationsProvider` / `notificationsProvider` 在 `authSessionProvider`
  不是登录态时**不调用 `refresh()`**，控制器保持空列表、红点为 0；
  登录/退出时 provider 重建，登录后自动补拉。
- 其余在游客期会跑的接口都是公开的：`apps` / `categories` / `banners` /
  `app_detail` / `link_click` / `harm_report` / `comments` / `social_groups`。
- 实时连接只在启动时已是登录态、或状态切到 `signedIn` 后 `start()`。

### 隐私政策

- `privacy_consent.dart` 受限页原文案「本客户端目前的所有内容都需要登录后查看，
  所以无法继续使用。」改为「同意后：不登录也能浏览公开的软件与评论；登录后才能
  发表评论、加入群聊、私聊。在同意之前，App 不加载任何内容。」
- `privacy_policy.dart` 引言补一句「浏览公开的软件与评论不需要账号；发表评论、
  群聊、私信等需要账号的功能，在注册或登录前请先阅读本政策。」
- 政策版本号不变（`privacyPolicyVersion = 1`）：正文只是澄清，没有新增收集项。

### 仍然会「强制登录」的地方（如实）

1. **群消息/群资料/发言**：契约 `social_messages` 要 Bearer token，服务端
   没有游客只读模式，所以点群一定先要求登录。
2. **私聊、通知、抽奖、加入群**：都只有登录后才有数据，入口在 `signedOut`
   时被上面的拦截点挡住；没有「游客只读」版本。
3. **token 过期**：`401` 仍会把会话切成 `signedOut`，此时回到游客外壳
   （不再停在登录页）；已压栈的页面会被清掉。登录页顶部的「登录已过期」
   提示现在只有在用户点「去登录」后才看得到。
4. **隐私政策未同意**：`PrivacyConsentGate` 依旧不构建主界面（这是政策门槛，
   不是登录门槛）；同意后即可游客浏览。

## 二、评论区

### 结构

| 文件 | 职责 |
|---|---|
| `lib/src/models/comment.dart` | `AppComment` / `AppCommentPage`（普通类，沿用 `auth.dart` 风格） |
| `lib/src/models/parsers.dart` | `parseAppComment` / `parseAppCommentPage`；`rating` 用 `asInt`，null≠0 |
| `lib/src/api/fengling_api.dart` | `comments(appId, page, pageSize)` / `commentAdd(...)` / `commentDelete(id)` |
| `lib/src/comments/comment_format.dart` | 纯格式化：平均分一位小数、相对时间、按钮文案、可提交判断 |
| `lib/src/comments/comment_store.dart` | 纯合并逻辑：id 去重、id DESC、总数/平均分、编辑原地/新评论置顶、删除 |
| `lib/src/comments/comment_controller.dart` | 分页状态、发表/编辑、删除；游客写操作直接返回提示，不发请求 |
| `lib/src/comments/comment_section.dart` | 详情页里的整块 UI：摘要卡、发表区、列表、空态/错误态/骨架 |
| `lib/src/pages/detail_page.dart` | 在「反馈和谐」之后加 `CommentSection(appId: app.id)` |

### 行为

- **摘要**：平均分（一位小数，如 `4.7`）+ 五颗星（按四舍五入点亮，prism 没有
  半星字形）+ `n 条评论`；`total == 0` 显示「还没有评论」，有评论但都没评分
  显示「暂无评分 / --」。
- **列表**：头像（无图用首字色块）、昵称（空/已注销回退「已注销用户」）、
  星级（未评分显示「未评分」）、相对时间（刚刚 / n 分钟前 / n 小时前 / n 天前 /
  `yyyy-MM-dd`）、正文；底部「加载更多评论」，整页重复时自动停止。
- **发表**：5 星可点可取消（空 = 不评分），多行输入 `maxLength: 1000`，
  `buildCounter` 实时显示 `已输入/1000`；提交按钮文案由 `myComment` 决定
  （`发表评论` / `更新评论`，服务端 UPSERT）。
- **提交后**：先按服务端返回的 id 本地置顶（游客/断网刷新失败也能看到），
  再拉第 1 页用服务端的 `created_at`、总数、平均分校正。
- **删除**：自己的评论长按 → 确认框 → `comment_delete` → 本地移除 + 刷新摘要。
  管理员能不能删由服务端判断；客户端只按 `user_id == me` 显示入口。
- **空态/错误态**：`EmptyState` / `ErrorState`（带重试）；首屏加载用骨架，
  分页失败用「加载更多失败，点此重试」。

### 契约假设

- `comments` 是公开读（`AuthOptional`），参数 `app_id/page/page_size`，
  返回 `{list,total,avg_rating,my_comment}`；`my_comment` 未登录固定 null。
- `comment_add` 登录 + JSON body `{app_id, content, rating?}`，返回 `{id}`；
  60 秒限频超限是 429（客户端按业务错误显示服务端 msg，不做本地倒计时）。
- `comment_delete` 登录 + `{id}`，软删除；本人或管理员。
- 后台审核列表 `comment_admin_list` 本轮没有做页面（客户端没有后台）。

## 三、测试

`flutter_app/test/comments/`

- `comment_format_test.dart`：平均分格式化、编辑态文案、游客/空内容不可提交、
  相对时间各档位。
- `comment_store_test.dart`：分页合并且去重、整页重复停止翻页、新评论置顶 /
  编辑原地替换、删除同步总数。
- `comment_controller_test.dart`：游客 `submit`/`delete` 返回提示且**零请求**；
  游客 `refresh` 走公开接口；登录提交的请求体（含不传 rating）与刷新后的列表
  顺序；空白内容不发请求。

## 四、截图（`docs/screenshots/`，release `e1d7126` / CI run 47976575031）

| 文件 | 证明了什么 |
|---|---|
| `ui4-guest-home.png` | 游客进 App 就是首页：公开数据照常，底栏「我的」无红点，没有登录墙 |
| `ui4-guest-gate.png` | 游客点群行：「登录后才能查看群消息和发言」+ 取消 / 去登录 |
| `ui4-comments-guest.png` | 游客评论区：列表空态 + 「登录后可以给这个软件评分、发表评论」+ 去登录 |
| `ui4-comments.png` | 登录态评论区：五星、评分可选提示、1000 字输入框、置灰的「发表评论」 |
| `ui4-comments-guest-after.png` | 评论后端部署后的游客评论区：列表请求成功、空态正常，没有「加载失败」 |

**后端状态（旧图为何带错误）**：`ui4-comments*.png` 截图时（2026-12-08 11:3x）生产
`9845` 还是旧 PHP 后端，`?action=comments` 回 `{"code":404,"msg":"未知操作: comments"}`，
所以那两张图里是「加载失败 未知操作: comments」。**同日 11:34–11:44 之间评论后端已部署到生产**
（11:34 复核仍是 404、11:44 复核通过；准确时间以部署者为准；`api.php` 137→141、
`app_comments` 表已建）。部署后复核：`comments` 公开接口回
`{"code":0,"data":{"list":[],"total":0,"avg_rating":0,"my_comment":null}}`；游客
`comment_add` / `comment_delete` 均 401；App 内游客评论区恢复正常空态
（`ui4-comments-guest-after.png`）。完整验收（评分、发表、删自己的评论）要等下次登录态补。

部署后新暴露的一个 UI 问题：空态出现两份——上方小卡「还没有评论 / 来写第一条评论吧」
和下方大插画「还没有评论 / 写第一条评论，说说它好不好用。」；之前一直被错误卡占着位置。

## 五、未做 / 注意

- 登录态评论（评分、发表、删除自己的评论）没截图：本轮为截游客态已退出登录，
  账号密码按约定不留存，等下次登录自然补。
- 管理员评论审核页、评论回复/点赞都不在本轮范围。
- 评论列表没有跟详情页滚动联动的自动翻页，用底部按钮（详情页是一个大
  `SliverList`，自动翻页要改详情页的 sliver 结构）。
