# M3fix：真机验收 4 项修复 + 抽奖补证

范围：只改 Flutter 侧的 4 个验收问题（首页下拉、聊天气泡时间、详情折叠头图、
抽奖空池文案），以及由此带出的详情页 bar 标题策略。不动原生代码、不动生产配置。
真机：OnePlus PHK110 / Android 16，1240×2772，density 560；设备已解锁、常亮。

## 修复清单

| # | 文件 | 改法 |
|---|---|---|
| 1 | `lib/src/pages/home_page.dart:95` | `AlwaysScrollableScrollPhysics()` → `AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics())`。Android 默认 Clamping，`CupertinoSliverRefreshControl` 拿不到 overscroll；与 `groups_page` / `notifications_page` / `pm_conversations_list` 一致。全仓只有首页是裸的。 |
| 2 | `lib/src/social/chat_bubble.dart:290` | 删除成功消息状态行里的时间：`showTime ? '' : time` → 成功时恒为 `''`。时间只保留组首上方的居中锚点（`build` 里原有那段，`chatNeedsTime` 判定 ≥5 分钟）。pending「发送中…」/ failed「发送失败 · 点击重试」的文案未动。群聊、私聊共用该组件，一处生效。 |
| 3 | `lib/src/pages/detail_page.dart`、`lib/src/design/components/collapsing_header.dart` | 返回键从浮在头图上的 overlay 移进 `PageBar.leading`（与抽奖页同款）。头图在 body 的裁剪区内滚动，bar 在 body 之上，结构上不可能再与图标重叠；图标仍随标题块一起淡出。短内容页补底部空白：`_DetailBody` 在首帧后读 `position.maxScrollExtent`，不足 `CollapsingHeader.defaultHeight`（240）时补 `240 - max + 1` 的 `SliverToBoxAdapter`，让头图一定能滚到完全收起。 |
| 4 | `lib/src/pages/lottery_page.dart` | 新增纯函数 `lotteryReelPool(labels, spinning:)`：空池 → `暂无可抽奖项`，只有 `phase == spinning` 才显示 `抽奖中`。`_LotteryReel` 增加 `spinning` 入参，由页面传 `controller.phase == LotteryPhase.spinning`。 |
| 5 | `lib/src/pages/detail_page.dart` | 选「bar 标题只在折叠后出现」：展开态 bar 只有返回键，大标题留在头图；滚动超过 180（头图标题在 0.74×240≈178 淡完）后 bar 接管标题。理由：更像系统 App Bar 行为，展开态保留大标题的视觉，折叠后仍有标题可读，且不会两个标题同屏。 |

第 3 项与建议的两种写法（淡出 icon / 把 icon 并入 PageBar）不同：把**返回键**
移进 bar 更省事，效果也直接——重叠的前提（浮层返回键 + 底部锚定图标）不存在了；
同时第 5 项本来就要 bar 常驻，两者共用一个 bar。

## 真机复验

| 项 | 结论 | 证据 |
|---|---|---|
| 首页下拉 | 通过：下拉过程中 refresh 指示器出现（截图时手指仍按住），松手后刷新完成 | `m3fix-refresh-before.png`（旧包，无指示器） / `m3fix-refresh-after.png` |
| 群聊时间锚点 | 通过：新群首条气泡上方一个 `18:51`，同一组第二条下方无时间 | `m3fix-chat-time-group-before.png`（每条气泡下都有 `17:30`） / `m3fix-chat-time-group-after.png` |
| 私聊时间锚点 | 通过：两条同分钟消息共用一个 `19:01` 锚点，下方不重复 | `m3fix-chat-time-before.png` / `m3fix-chat-time-after.png` |
| 详情折叠 | 通过：滚到底头图完全收起、bar 标题出现、返回键在 bar 里；短内容页也能收完（底部留白补足） | `m3fix-detail-collapse-before.png`（半收、图标压返回键） / `m3fix-detail-collapse-after.png` |
| bar 标题重复 | 通过：展开态 bar 无标题，只有头图大标题；折叠后 bar 才出现标题 | `m3fix-detail-title-before.png` / `m3fix-detail-title-after.png` |
| 抽奖空池文案 | **真机无法复现**（见下），单测覆盖 | `m3fix-lottery-empty-before.png` + `test/social/lottery_reel_test.dart` |

复验包：CI run **47801162425**（commit `245ce62`）的 release APK，
`app-release.apk` 58.6MB，版本仍是 `1.1.29+167`，同签名覆盖安装。

## 抽奖补证（用户授权：奖池 3×30 个码，真抽 1 次）

真机进入「我的 → 抽奖」，奖池为 Aevum 天卡/周卡/月卡各 30，剩余次数 1。
点「抽一次」后抽中 **Aevum月卡**，剩余次数归 0、已抽 7 次、今日次数用完。

- 动画中间帧：`m3d2-lottery-spin.png`（按钮已变「抽奖中…」，老虎机停在中途奖项上）
- 结果卡：`m3d2-lottery-result.png`（奖品名 + 卡密 + 「复制卡密」）
- 通知中心：`m3d2-lottery-notification.png`（「恭喜抽中 Aevum月卡」19:03，
  正文含同一卡密，带复制按钮；接口 `notifications` 也返回 id 2297、`unread` 计入抽奖类）

> **这些码不是 Aevum 那边的真实兑换码。** 三个奖项的码是平台按历史 154 个码的
> 同一格式随机生成的，只用于抽奖功能演示/验收；拿去 Aevum 兑换无效。要真码得
> 另做导入。

本次消耗的是管理员账号（user 1）自己的 1 次配额，没有碰其他账号、没有改奖项配置。

## 空池文案为什么没真机复验

复验前奖池已被补齐（`free=30/30/30`），真机不再存在「空奖项池」状态；再清空奖项
就是改生产配置，不做。修复改成了可单测的纯函数，`flutter test` 覆盖三种情况
（空池未转、空池转动、有奖项）。空池的旧观感由 `m3d2-lottery-out-of-stock.png`
留证（当时大框写「抽奖中」）。

## CI

`Flutter 构建` run **47801162425**（commit `245ce62`，success）：

- `flutter analyze`：`No issues found! (ran in 13.7s)`
- `flutter test --reporter expanded`：`+301: All tests passed!`
- `flutter build apk --debug`（含 `assembleDebug`）与 `flutter build apk --release` 均成功，
  两个 APK 都上传；release 单独 artifact 供真机用。

新增测试：

- `test/social/chat_bubble_test.dart`：组首只出现一次时间、组内不再出现。
- `test/social/lottery_reel_test.dart`：空池不显示「抽奖中」。

## 测试数据清理

- 临时群 `M3fix 验收（勿进）`（id 67）已用 `admin_group_delete` 删除，2 条复验消息随群删除。
- 私聊里新增的 2 条 `pm-anchor-check-1/2`（id 545/546）已 `pm_recall` 撤回。
- 没有向任何真实群/真实用户发消息；没有改生产配置。
- 设备侧：为输入 ASCII 临时装过 ADBKeyboard，已恢复默认输入法
  （`com.baidu.input_oppo/.ImeService`）并卸载；临时 APK 已从 `/data/local/tmp` 删除。
- 新包首次启动弹了系统通知权限（M4 通知功能），已在真机上点「允许」；
  这是设备本地权限，不影响服务端。

## 没验到的

- 抽奖空池文案的真机观感（原因见上）。
- 其他页面没动，但详情页的返回键从浮层改成 bar 内（所有详情页共用），
  嵌套详情（整合包子项）未逐页截图；代码路径相同。
