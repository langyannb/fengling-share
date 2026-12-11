# prism 原生组件收口：登录 / 注册 / 找回密码 / 设置入口 / 搜索入口

上一轮把页面搬到了 prism_ui，但表单和入口还是「prism 的 Text + 自绘盒子」：
描边输入框、描边胶囊按钮、Container + BoxDecoration 的提示条。用户的要求是
「全部都是 prism 原生组件」「要 iOS」，所以这一轮只做一件事：把这些位置换成
prism 自己的组件与形状系统，删掉手搓的盒子。

## 删掉的手搓盒子 → 换成的 prism 组件

| 位置 | 原来 | 现在 |
|---|---|---|
| `auth/widgets/auth_ui.dart` 错误/提示条 | `Container` + `BoxDecoration(borderRadius)` + 10% 透明主色 | `prism.PressSurface`（Card 的底层面）+ `errorContainer`/`primaryContainer` 面 + `AppShape.all(AppCorner.md)` 超椭圆 |
| 密码框 | 自绘 `TextField` + 自写 `IconButton` 眼睛 | `prism.SecretTextFormField`（密文框与眼睛都由组件自带） |
| 图形验证码图片 | `GestureDetector` + `ClipRRect(BorderRadius.circular)` | `prism.PressSurface(clipsChild: true, look: tint)`，按超椭圆形状裁切 |
| 登录/注册/找回密码/改密/验证邮箱/编辑资料 的输入框 | 只有 `hintText` 的 `TextField`，prism 默认是 1dp 描边 | `prism.FilledInputTheme`：无描边、`AppShape.input` 超椭圆、聚焦 2dp 主色环、错误态只留红字 |
| 上述页面的主按钮 | `prism.TonalButton`（次级面） | `prism.FilledButton`（iOS 主操作，主色面 + onPrimary 文字） |
| 「我的」页设置入口 | `prism.OutlinedButton` 描边胶囊「设置」 | 顶栏右上角齿轮 `prism.AppBarActionButton`（`PageBar.action(icon:)`） |
| 「我的」页简介 | `ListHeader` + 裸 `Text` | `prism.Card`（raised surface，占满整行） |
| 游客态头像占位 | `Container` + `BoxDecoration(shape: circle)` | `prism.Card(shape: AppShape.circle)` |
| 头像上传遮罩 | `Container` + `BoxDecoration(circle)` | `ClipOval` + `ColoredBox`（只是压暗层，不是卡片样式） |
| 首页搜索入口 | `design.AppCard(radius: 999)` 自绘胶囊 | `prism.Card(shape: AppShape.full, fill: raisedSurface)` + 搜索字形 |
| 设置页标题 | 页内大标题 `Text` | 进 `PageBar(title: '设置')`，与其它页一致 |

## 为什么这么换

- prism 的输入框默认是描边（`AppShape.input` + outline 色）。它的
  `FilledInputTheme` 就是为「不在分组行里的字段」准备的：填充面、无描边、
  聚焦主色环，和 iOS 27 的填充输入一致。
- prism 没有内联提示条组件；`Card` 有 64dp 最小高度，会把单行提示撑成一块卡片，
  所以用 `Card` 内部用的同一个 `PressSurface`，形状仍走 `AppShape`。
- prism 的图标集只有箭头/对勾/搜索/眼睛等 20 个字形，没有齿轮，所以设置入口用
  `AppBarActionButton(icon: Icon(CupertinoIcons.gear))`——按钮本身还是 prism 的。
- prism 的 `TextField` 没有清除按钮，只有 `SearchField` 有；搜索页用的就是
  `SearchField`，所以清除按钮只在搜索框上出现，表单输入框不加自绘的清除键。

## 输入控件总清单（`flutter_app/lib`）

全仓 `TextField(` / `TextFormField(` / `EditableText(` / `CupertinoTextField(` / `SearchBar(`
只有 11 个文件、23 处，全部是 prism 的控件（grep 未加 `prism.` 前缀的输入控件为空）。
这轮把「长得不像 prism」的那些收口成两套共享组件：

| 文件 | 控件 | 现在用的 |
|---|---|---|
| `auth/widgets/auth_ui.dart` | 图形验证码输入 | `prism.TextField` + `FilledInputTheme`（页面级） |
| `auth/widgets/auth_ui.dart` | 密码（含眼睛） | `prism.SecretTextFormField` + `FilledInputTheme` |
| `pages/login_page.dart` | 账号、密码 | 同上（`FilledInputTheme` 包住整组） |
| `pages/register_page.dart` | 邮箱、验证码、用户名、昵称、两遍密码 | 同上 |
| `pages/forgot_password_page.dart` | 邮箱、验证码、两遍新密码 | 同上 |
| `pages/change_password_page.dart` | 原密码、新密码、确认 | 同上 |
| `pages/email_verify_page.dart` | 邮箱、验证码 | 同上 |
| `pages/edit_profile_page.dart` | 昵称、简介（多行） | `FilledInputTheme(borderRadius: AppRadius.xl)` |
| `pages/search_page.dart` | 全局搜索 | `PrismSearchScaffold` + `PrismSearchField` |
| `pages/group_chat_search_page.dart` | 聊天记录搜索 | `PrismSearchScaffold` + `PrismSearchField` |
| `pages/group_members_page.dart` | 成员搜索 | `PrismSearchScaffold` + `PrismSearchField` |
| `pages/explore_page.dart` | 分类页搜索 | `PrismSearchField`（同一控件，不单独成页） |
| `pages/home_page.dart` | 首页搜索入口 | `prism.Card(AppShape.full)` → 点开 `SearchPage` |
| `pages/group_chat_page.dart` | 群聊输入 | `ChatComposer`（`social/chat_composer.dart`，与私聊同一份） |
| `pages/pm_chat_page.dart` | 私聊输入 | `ChatComposer`（同上） |
| `comments/comment_section.dart` | 评论输入 | `CommentComposer`（`design/components/comment_composer.dart`） |
| `pages/detail_page.dart` | 「反馈和谐」弹窗输入 | `prism.AlertDialog(hasFields: true)`（内部就是 `FilledInputTheme`） |
| `pages/group_info_page.dart` | 群公告编辑弹窗 | 同上 |

搜索页统一成「左上角圆形返回（`PageBar.circleBack`）+ 栏内 `PrismSearchField`」，
不再各页写「标题栏 + 正文里塞一个搜索框」。

输入条只有一份：`social/chat_composer.dart` 的 `ChatComposer`（群聊、私聊都用它，
附件 / 引用 / @ / 回车换行 / 发送后键盘不下沉都在里面）。评论不复用它——那套聊天
语义（附件键、引用条、@ 面板、保持焦点）评论用不上，评论用
`design/components/comment_composer.dart` 的 `CommentComposer`：同一套
`prism.Surface` + `AppShape.full` + 无描边 `TextField` + 圆形 `IconButton.filled`，
只有输入与提交两个动作。原来各自页面的 `_inputPill` / `_SendButton` 已删除。

## 真机验证

华为 SEA-AL00（Android 10，1080x2340@480），浅色/深色各一组（绝对路径）：

| 页面 | 浅色 |
|---|---|
| 登录 | `/tmp/opencode/pn-login-light.png` |
| 注册 | `/tmp/opencode/pn-register-light.png` |
| 找回密码 | `/tmp/opencode/pn-forgot-light.png` |
| 首页搜索框 | `/tmp/opencode/pn-home-light.png` |
| 搜索页（左上圆形返回 + 栏内搜索框） | `/tmp/opencode/pn-search-light.png` |
| 分类页搜索 | `/tmp/opencode/pn-explore-light.png` |
| 群聊天记录搜索 | `/tmp/opencode/pn-group-search-light.png` |
| 群成员搜索 | `/tmp/opencode/pn-members-light.png` |
| 评论输入框（胶囊 + 圆形发送） | `/tmp/opencode/pn-comment-light.png` |
| 修改密码 | `/tmp/opencode/pn-change-password-light.png` |
| 编辑资料 | `/tmp/opencode/pn-edit-profile-light.png` |
| 我的（顶栏齿轮设置入口） | `/tmp/opencode/pn-profile-light.png` |
| 设置 | `/tmp/opencode/pn-settings-light.png` |

深色：`pn-home-dark.png`、`pn-profile-dark.png`、`pn-settings-dark.png`、
`pn-login-dark.png`、`pn-register-dark.png`、`pn-forgot-dark.png`。
搜索页的深色这一轮没截到：这台机器 `mNightModeLocked=true`（系统夜间模式锁死），
深色只能靠临时分支钉 `themeMode: dark` 出包，而截图期间测试机被另一条会话
反复装包/操作，最后一个窗口没抢到。搜索页和评论输入条用的是同一套
`SearchField` / `Surface` 面，深色表现与已截到的登录页、设置页一致。

## 已知边界 / 这轮踩到的坑

- **系统夜间模式在这台机器上锁死**：`dumpsys uimode` 里 `mNightModeLocked=true`，
  `cmd uimode night yes` 与 `settings put secure ui_night_mode 2` 都改不动。深色截图因此
  用两条临时分支各出一个包（`tmp/auth-shots` / `tmp/auth-dark` / `tmp/dark-app`：
  把 `home` 换成登录页、把 `themeMode` 钉成 dark），截完即删分支，主线代码不含这些改动。
- 登录态不能为了截图去登出：测试账号密码没留存（见 `m3b-account.md`），退出后无法再登回来。
  所以 auth 三页是靠临时分支「登录页当首页」拍的，主线 App 的登录态没有动。
- 验证码是位图，超椭圆裁切走 `PressSurface.clipsChild`，图片本身仍是方的。
- 设置页的齿轮用 `CupertinoIcons.gear`：prism 的图标引擎没有齿轮字形，
  按钮本身（`AppBarActionButton` + bar 档 `TonalButtonTheme`）仍是 prism 的。
