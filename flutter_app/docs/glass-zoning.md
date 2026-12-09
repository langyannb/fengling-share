# 玻璃分区：只给「浮在内容之上的层」

> 方案文档，未改任何代码。目标是把「全站玻璃」改成「浮层玻璃 + 内容实心」，
> 全局设置只留画质档，要不要玻璃由每个组件自己声明。
>
> **实施前置：等 `page_bar.dart` / `press_scale.dart` / `predictive_back.dart` 那批
> 改动合入后再动。** 它们正被另一条会话改着，现在动 `app_card.dart` / `glass.dart`
> 会互相踩；本文已按「两档（solid / glass）」定稿，实施时直接照第五节做。

## 一、两档定义

对外只有两档，组件只在这两个名字里选：

| 档位 | 画法 | 代价 |
|---|---|---|
| **玻璃** | prism `LiquidGlass`：shader 折射 + 边缘 rim + 色散 | 每块玻璃一次背景捕获（`LiquidGlassHost` 的 atlas 复制），滚动中最贵 |
| **纯实心** | 主题 surface 色 + 圆角 + 可选阴影/边框（prism `Card` / `PressSurface`） | 无 |

**第三档不进区域表**：`GlassSurface` 内部保留一条 `fallback` 路径（`BackdropFilter`
真模糊 + 主题色半透明面 + 1px 边 + 阴影，就是现在 `glass.dart:206` 那段）。它只在
「组件要玻璃、设备给不了 shader」时自动顶上，组件既看不到也选不到它。这样区域表只
回答一个问题——**这块该不该浮**，而不是「浮得多透」。

判据（来自 FlClash 的做法，见第三节）：

1. **有内容从它下面经过吗？**（滚动列表、网页、照片、摄像头画面）→ 是则可玻璃。
2. **它是常驻工具还是内容本身？** 卡片、列表行、气泡、输入栏都是内容 → 实心。
3. **它高于内容一层吗？**（弹窗、菜单、浮动按钮、底栏）→ 是则可玻璃。

压在照片/网页上的东西按**身份**分，不按位置分：**工具和按钮算玻璃，照片自己的说明
条算实心**。所以头图的版本徽标、公告条这类「文字标签」留在实心，关闭键、跳转键这类
「可点的工具」才给玻璃。

例外只有一个：**返回键**。它不浮在内容上，但它是 FlClash 的标志动作，用户点名要
（「他那个返回键都是液体玻璃」）。在这种「背后是纯色页面」的位置，玻璃读起来就是
一枚半透圆片 + rim，看不见折射——这也是为什么它必须给 rim，否则和实心没差别。
这一处工作区里已经落地了（`page_bar.dart:65-109` `glassCircle`，未提交），本方案
沿用它的画法，不再另起一套。

> 说明：本文按**工作区当前内容**写，不是按 HEAD。这个分支有别的会话在改的未提交
> 文件（`page_bar.dart`、`tokens.dart`、`press_scale.dart`，以及删掉的
> `nav/predictive_back.dart`），与玻璃分区相关的部分已在下文对齐；实施前请先
> `git status` 确认没有新的冲突改动。

## 二、现状：为什么读起来「全是玻璃」

`AppCard` 的默认参数就是玻璃：

- `lib/src/design/components/app_card.dart:23` `this.glass = AppGlassLayer.card,`
- `:43` `glass == AppGlassLayer.flat || mode == GlassMode.off` 才走 `prism.Card`
- 其余全部 `GlassSurface(mode: shader)` → `prism.LiquidGlass(...)`（`lib/src/theme/glass.dart:178`）

`grep -rn "AppCard(" lib/src` = **36 处 / 17 个文件**，也就是说首页列表、详情页 6 张卡、
评论、下载卡、抽奖卡、设置分组、群成员、通知…… 每张内容卡都在跑 shader 捕获。
只有 3 处显式声明了不要玻璃（`home_page.dart:278`、`home_page.dart:526`、
`explore_page.dart:707`，都是 `AppGlassLayer.flat`）。

这就是「全是液体玻璃」的来源：**层级判断被写成了全局默认值**。另外 `AppCard` 现在
不传 `fill`，卡片的底色 100% 来自 shader 的 tint（`LiquidGlassStyle.regular`：
浅色 `0x8AFDFDFD`、深色 `_darkGlassTint(surfaceContainer +7 tone) @0.62`），
所以「改成实心」不是删一个 if，而是每张卡要重新选一次 surface 档（见第七节）。

## 三、参照物 FlClash（本地 v0.9.5 + prism_ui ace24ee）

### 3.1 机制：全局只做闸门，每一处自己声明

- 全局开关：`prism.LiquidGlassScope{enabled, quality}`（`prism_ui/lib/liquid_glass.dart:64`），
  由 `PrismApp.liquidGlass:` 一个参数落下来（`flclash/lib/application.dart:182`），
  三档 `none / standard / ultra`。
- 每个组件自己问一句，然后**要么给 style，要么给颜色**：

```dart
// flclash/lib/ui/scaffold/scaffold.dart:353
final glass = LiquidGlassScope.of(context);
GooSurface(
  glass: glass ? LiquidGlassStyle.pill(colorScheme) : null,   // 玻璃或 null
  color: SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme), // 实心的颜色
  shadows: glass ? const [] : dockShadows(colorScheme),      // 实心才给阴影
  child: ...,
)
```

同一个 widget 两种画法，不是两套 widget。这一点值得我们照抄：现在我们的
`AppCard` / `_DockSurface` 也是这个结构，只是默认值选错了。

### 3.2 FlClash 里用玻璃的（逐处）

| 位置 | 证据 | 档位 |
|---|---|---|
| 底部导航栏 | `navigation_dock.dart` `_DockSurface(glass:, style: pill)` | 玻璃（pill 样式） |
| 底栏选中镜头 | 同上 `LiquidGlass(lens)` + `lensContent`，抬升时折射图标文字 | 玻璃（lens） |
| 顶栏按钮（含返回键） | `scaffold.dart:752` `TonalButtonTheme(glass: LiquidGlassScope.of(context))` | 玻璃（`regular`） |
| 顶栏搜索框 / 浮动搜索 | `scaffold.dart:713`、`:390` `GooSurface(glass: pill)` | 玻璃 + goo |
| 扫码页关闭/相册/手电 | `pages/scan.dart:253`、`:327`，浮在摄像头画面上 | 玻璃 |
| 弹窗 | `prism_ui/lib/dialog.dart:413/512` `_AlertGlass(alert)` | 玻璃 |
| 长按/右键菜单、编辑菜单 | `popup.dart:365`、`edit_menu.dart:334` | 玻璃（`menu`/`editMenu`） |
| 顶部通知条 | `banner.dart:624` `LiquidGlassStyle.banner` | 玻璃 |
| 状态胶囊按钮 | `live_status.dart:169`、`:263` `LiquidGlassStyle.tinted(fill)` | 玻璃（带色） |
| 开关的滑块 | `switch.dart:249` `lens` | 玻璃（lens） |
| 主开关大按钮 | `current_outbound.dart:819` `tinted` + 自绘 clipper | 玻璃（带色） |

### 3.3 FlClash 里**故意实心**的

| 位置 | 证据 |
|---|---|
| 仪表盘卡片、设置分组、列表 | `prism_ui/lib/card.dart:209` `context.raisedSurfaceLevel` → `PressSurface(fill: …)`，**整条路径没有 LiquidGlass** |
| 设置行 | 同 Card（`DecorationListItem`） |
| 文本输入框 | `prism_ui/lib/input.dart:266` `raisedSurfaceLevel` 实心底 |
| 分段控件 | `segmented_control.dart:101` 实心 |
| 页面底色 / 分区底色 | `surface.dart:10-33` 四级 `SurfaceLevel`，深色只往上走一级 |

结论很清楚：**FlClash 的「液体玻璃」只出现在 11 个地方，都是浮层或按钮；内容一律
是实心 surface。**

### 3.4 「QQ 弹弹」从哪来的（用户真正喜欢的那部分）

不是玻璃本身，是三样东西叠加：

1. `ElasticPress`（`prism_ui/lib/navigation_dock.dart:649`）：按下**膨胀**（不是缩小）、
   可拖拽拉伸、松手弹簧回位；只画不改布局。
2. `GooSurface` + `GooPane`（`prism_ui/lib/goo.dart:22`/`:69`）：同一排的 pill 按下时
   融合成一滩（`gooOutline` 混合距离场），就是我们看到底栏/搜索框「像果冻」的原因。
3. 底栏镜头三层：托盘 → `lens` → `lensContent`，抬起时图标文字跟着折射。

我们已经抄了第 3 点（`app_dock.dart` 文件头注释写明照抄）。第 1、2 点没有直接用：
工作区里的按钮/卡片按压走的是自建的 `PressScale`（`press_scale.dart:21`，缩到
0.96~0.98 + `AppMotion.pressSpring` 回弹 + 按下 selectionClick），比 FlClash 的
ElasticPress 少「膨胀」和「goo 融合」，但在纯色/玻璃圆片上读起来已经够弹。
**结论**：玻璃档落地时按钮用 `PressScale` 就够，别为了动效引入 `ElasticPress`；
只有将来要做「一排按钮融成一滩」这种效果（FlClash 的搜索框、编辑器按钮条）时
才值得用 `GooSurface` + `ElasticPress`。

## 四、风铃区域归属表

### A. 玻璃（浮在内容之上的层）

| 元素 | 位置 | 理由 | 现状 |
|---|---|---|---|
| 底部导航栏 | `app_dock.dart` `_DockSurface` | 列表从它下面滚过；已照抄 lens + 弹簧 | 已玻璃 ✅ 保持 |
| 底栏选中镜头 / 托盘 | `app_dock.dart:806`、`:841`、`:900` | 用户点名要的那块 | 已玻璃 ✅ 保持 |
| 返回键 / 网页关闭键 | `page_bar.dart:65-109` `glassCircle`（`TonalButtonTheme(glass:)` + `PressScale(0.96)`，非玻璃时补 1px 圆边） | 用户点名；FlClash 用同一招 | 已玻璃 ✅（工作区未提交） |
| 弹窗 / 长按菜单 / 提示条 | 全部经 prism `showFloatingDialog`、`ContextMenuRegion` | 已在 `dialog.dart:413` 按 scope 上玻璃 | 已玻璃 ✅ 不动 |
| 聊天「N 条新消息」浮动按钮 | `group_chat_page.dart:928`（现为 `surfaceContainerHigh` + 阴影） | 可点的工具，浮在消息之上 | **改玻璃** |
| 全屏看图关闭键 / 页码 | `browse/widgets/image_viewer.dart:42`、`download/local_image_viewer.dart:87`、`:101` | 照片上方的工具，玻璃最该用的地方 | **改玻璃** |
| 截图画廊关闭键 / 页码 | `pages/screenshot_gallery.dart:333`、`:347` | 同上 | **改玻璃** |
| 浏览器底部工具栏 | `web_page.dart:774`（现为实心 `prism.Card` 压 WebView） | 浮在网页上的工具排 | **改玻璃**；网页配色不可控，真机上若折射读起来太花，这一处单独退回实心（改 1 行，不影响其它） |

### B. 纯实心（内容本身，含照片上的说明条）

| 元素 | 位置 | 理由 |
|---|---|---|
| 列表软件卡（首页/分类/搜索） | `browse/widgets/app_card.dart:42`、`:347` | 内容；也是玻璃开销最大的一处（每次滚动全屏都是） |
| 详情页 6 张卡（介绍/截图/整合包/网盘/和谐反馈/推荐） | `detail_page.dart:273`、`:337`、`:360`、`:617`、`:734`、`:892` | 内容 |
| 评论区（摘要/单条评论/输入框卡/骨架卡） | `comment_section.dart:220`、`:369`、`:455`、`:556` | 内容 |
| 下载中心卡 | `download_center_page.dart:279` | 内容 + 有进度条，实心底更读得出 |
| 抽奖卡（主卡/说明/结果）与转盘窗口 | `lottery_page.dart:129`、`:409`、`:429`、`:317` | 内容；转盘靠 `surfaceContainerHigh` 与主卡分档，不靠透光 |
| 通知列表 / 群组列表 / 群成员 / 群相册 | `notifications_page.dart`、`groups_page.dart`、`group_members_page.dart`、`group_album_page.dart` | 内容行 |
| 私聊会话列表 | `pm_conversations_list.dart` | 内容行 |
| 我的页头/菜单卡 | `profile_page.dart:130`、`:149`、`:296` | 内容 |
| 设置分组 | `design/components/settings_group.dart:35` → prism `DecorationListItem`（本来就是实心） | 无需改，只是别被 `glass` 参数带偏 |
| 聊天气泡 | `social/chat_bubble.dart:208`（`primary` / `surfaceContainerHigh`） | 已经是实心 ✅ |
| 聊天输入栏 | `group_chat_page.dart:638`、`pm_chat_page.dart:224` | 固定底带，内容不从下方经过 → 实心；靠顶边 hairline 与气泡区分（见 R6） |
| 首页分段 tab / 搜索入口 / banner | `prism.SegmentedControl`、`home_page.dart:267`、`:515` | 内容；搜索入口现在已经是 `flat` |
| 分类网格卡 | `explore_page.dart` 网格卡 | 内容 |
| 错误态卡片 | `browse/widgets/browse_states.dart:96`（现 `GlassSurface`） | 内容；错误态不该浮，改 `AppCard`。`GlassSurface` 本身留下（浮动按钮和内部 fallback 还要用） |
| 全屏播放器控件 | `video_player_page.dart:132` | 黑底上，玻璃读不出边缘；实心更稳 |
| 详情页头图版本徽标 | `collapsing_header.dart:192` `_Badge` | 照片自己的说明条（用户定的边界）；现在是 `0x66000000` 深色 scrim + 白边，正是这种场景的写法，**不改** |
| 群公告条 / 全员禁言条 | `group_chat_page.dart:999` `_NoticeBar` | 同上：系统提示文字，不是可点的工具 |

> 按这张表执行后，玻璃停在 **底栏（含镜头）+ 返回键 + 5 个浮动按钮/页码 + 浏览器工具栏
> + 弹窗/菜单**，与 FlClash 的 11 处同一量级；36 处内容卡全部落地成实心。
> 区域表里没有第三档：需要「再轻一点」时只有一种做法——让它实心，靠 `SurfaceLevel`
> 分档，而不是调透明度。

## 五、实现方式

### 5.1 接口：全局质量 × 组件声明（两档）

`GlassMode` 保留（它表达设备能力和画质，`glass.dart:10`、`theme_controller.dart:44`
都不用动），只把「这一块要不要玻璃」从默认值改成显式声明：

```dart
// lib/src/design/tokens.dart:128，替换原来的 flat / card / overlay
enum AppGlassLayer {
  solid,  // 内容：纯实心
  glass,  // 浮层：shader 玻璃（设备给不了时由 GlassSurface 内部 fallback 顶上）
}
```

- `GlassSurface` 的入参从 `mode: GlassMode` 改成 `layer: AppGlassLayer`，判断收在
  它内部一处——`fallback` 只对「本来要玻璃」的块有意义，所以必须同时看 `layer` 和
  `mode`，不能只看画质：

```dart
// lib/src/theme/glass.dart:175（实装）
final mode = GlassModeScope.modeOf(context);
if (layer == AppGlassLayer.solid || mode == GlassMode.off) {
  return <实心：floatingOf + solidEdgeOf 的 1px 边 + level2 阴影>;
}
return switch (mode) {
  GlassMode.shader => prism.LiquidGlass(...),    // 原 shader 分支
  _ => _FrostedSurface(...),                     // 原 fallback 分支，现私有
};
```

  即**对外两档、对内三条渲染路径**：`_FrostedSurface` 是私有类，只有「要玻璃 +
  无 shader」会走到它；实心路径由 `off` 分支和 `solid` 档共用。
- 实心面的分界边只有一条规则，`solidEdgeOf(scheme)`（`glass.dart:217`）：浅色返回
  null（靠阴影），深色 `outlineVariant @10%`，纯黑模式 `@16%`。AppCard 与
  GlassSurface 共用，别在两处各写一遍。

> **与初稿的差异**：初稿里的 `resolveGlassLayer` / `allowsGlass` 两个纯函数没有落地。
> 实施时确认它们没有第二个调用方（判断只在 `GlassSurface` 内部需要一次，返回键用的是
> 已有的 `LiquidGlassScope.of`），加上去就是死代码，与「净代码量应为负」冲突。
> 等价判断现在是 `GlassSurface` 里的一行 `if`。

### 5.2 各组件怎么改

| 组件 | 改法 |
|---|---|
| `AppCard` | **删掉 `glass` 参数**，永远 `prism.Card`；保留 `fill`。调用处 3 个 `glass:` 实参一起删 |
| `GlassSurface` | 入参 `mode` → `layer`；内部按 5.1 拆成 `_Frosted`（私有）+ `_Solid`（私有）。调用点换血：`BrowseErrorView` 离开（改 `AppCard`），换来 5 个浮动按钮/页码 + 浏览器工具栏 |
| `AppDock._DockSurface` | **不动**。它已经按 `mode` 三分支，且 blur 18/8、tint `.72/.88`、rim 都是真机调过的值，合并进 `GlassSurface` 只会把数丢一半。枚举改名与它无关（它用的是 `GlassMode`） |
| `PageBar.back` / `circleBack` / `glassCircle` | **已在工作区实现**（`TonalButtonTheme(glass:)` + `PressScale` + 非玻璃时 1px 圆边），本方案沿用，不改 |
| 浮动按钮（新消息 / 看图 / 画廊关闭键） | 关闭键直接复用 `PageBar.glassCircle`（玻璃 + `PressScale` + 非玻璃时的 1px 圆边，一套画法一处维护）；新消息与页码用 `GlassSurface(layer: AppGlassLayer.glass, radius: pill)` |
| `web_page.dart` 工具栏 | `prism.Card`（实心）→ `GlassSurface(layer: AppGlassLayer.glass, radius: AppRadii.card)` |
| `BrowseErrorView` | `GlassSurface` → `AppCard` |
| 弹窗/菜单 | 不动（prism 自己按 scope 决定） |

### 5.3 要改的文件清单

| 文件 | 改动 | 规模 |
|---|---|---|
| `lib/src/design/tokens.dart` | 枚举改名（3 值 → 2 值）+ 注释改写（`:126-134`） | 10 行 |
| `lib/src/theme/glass.dart` | 加 `resolveGlassLayer`、`allowsGlass`；`GlassSurface` 吃 `layer`，拆 `_Frosted`/`_Solid` | ~35 行 |
| `lib/src/design/components/app_card.dart` | 删 `glass` 参数与分支 | -20 行 |
| `lib/src/design/components/app_dock.dart` | 不动（三分支与调过的数值保留） | 0 行 |
| `lib/src/pages/page_bar.dart` | 返回键已玻璃（工作区），本方案不动 | 0 行 |
| `lib/src/pages/home_page.dart`、`explore_page.dart` | 删 3 处 `glass:` 实参 | 3 行 |
| `lib/src/browse/widgets/browse_states.dart` | 错误态换 `AppCard` | -10 行 |
| `lib/src/pages/web_page.dart` | 工具栏换 `GlassSurface(layer: glass)` | 3 行 |
| `lib/src/pages/group_chat_page.dart`、`screenshot_gallery.dart`、`image_viewer.dart`、`local_image_viewer.dart` | 浮动按钮换 `GlassSurface(layer: glass)` | 各 ~10 行 |
| `lib/src/pages/appearance_page.dart` | 三档文案（`:405`）：说明玻璃只作用于浮层 | 3 行 |
| 其余 33 处 `AppCard` 调用点 | **不动**（参数默认值变了就自动落地） | 0 行 |
| `test/design/tokens_test.dart`、`test/theme/glass_test.dart` | 枚举断言改成两档；补「内容卡在 shader 可用时也不出现玻璃」「画质关闭时浮层不画模糊」两条 | ~+60 行 |

净效果是删除 > 新增：`AppGlassLayer` 从 3 个语义模糊的名字变成 2 个明确的名字，
`AppCard` 少一个参数与一个分支，`GlassSurface` 的 third-state 判断
（`glass == flat || mode == off`）从调用方收回到一个纯函数里。
底栏与 prism 的组件都不动——它们本来就是对的。

### 5.4 低端设备降级

两档 × 三画质。除底栏外，全部由 `resolveGlassLayer` 一个函数决定（底栏见下面第 2 条）：

| 想要的档 / 画质 | `off`（画质「无」/ 关） | `fallback`（无 shader 或加载失败） | `shader` |
|---|---|---|---|
| `glass` | 纯实心 | 半透实心（内部 fallback） | 玻璃 |
| `solid` | 纯实心 | 纯实心 | 纯实心 |

- 现有探测链路不动：`probeGlassCapability`（`glass.dart:47`）启动时一次，
  失败即整场 `fallback`；`--dart-define=GLASS_MODE=fallback` 仍可强制。
- 底栏的三级静态降级（`app_dock.dart:236`、`:246`）保留——它是最显眼的元素，
  无 shader 时 blur 18/8 两档肉眼可分，别退化成纯色。
- 不开新设置项。用户已有的「无 / 标准 / 极致」三档含义不变，只是作用范围从
  「全站」缩到「浮层」，这本身也降低了低端机负载：36 处滚动中的捕获 → 5~6 处。
- ultra 的额外开销（haze 第二张采样 + dispersion）继续由 `_tunedStyle`
  （`glass.dart:181`）只在玻璃分支生效。

## 六、迁移风险清单

| # | 风险 | 触发位置 | 处理 |
|---|---|---|---|
| R1 | **卡片底色变了**：实心后颜色来自 `prism.Card` 的 `raisedSurfaceLevel`（page→card），不再来自玻璃 tint。浅色下 surfaceBright 与 tint `0x8AFDFDFD` 接近，深色下差别明显 | 全部 36 处 | 先按第七节定档；`AppCard` 的 `fill` 保留给"要压在图片上"的例外 |
| R2 | **卡片不再带 rim/折射**，边界只剩色差，深色主题下相邻卡（12dp 间隔）会糊成一片 | 所有列表页、详情页 | 统一 `AppElevation.card`（level1 已有）+ 深色下 `outlineVariant` 8%~12% 的 1px 边；只在深色加边 |
| R3 | **层次塌陷**：现在"卡上套块"靠玻璃的透光分出层级（评论输入框 `prism.TextField` 的 `raisedSurfaceLevel` 底、下载卡的 `surfaceContainerHighest` 图标井、lottery 的 reel） | `comment_section.dart:497`、`download_center_page.dart:349`、`lottery_page.dart:347` | 实心卡 + 内嵌块仍靠 `SurfaceLevel.next` 分档（`prism_ui/lib/surface.dart:19`），但要逐页目视确认对比度；必要时内嵌块换成 `inset` 档 |
| R4 | **依赖玻璃当背景色的地方必须显式补色**：`AppCard` 目前不传 `fill`（底色全靠 tint），`_Lens` 的托盘色是手算的 `secondary tone 90/4 @0.85`，`theme_preview._MiniDock` 手算 `.62/.78` | `app_card.dart:33-35`、`app_dock.dart:801-810`、`theme_preview.dart:729-740` | 前两处不改（仍要玻璃可用）；`_MiniDock` 按 `GlassMode`（`off` / 非 `off`）画，不涉及枚举，也不改 |
| R5 | **头图接缝**：详情页头图底部是黑渐变 + 白字，第一张卡现在是玻璃（透出页面色），实心后与头图圆角的衔接会变硬 | `detail_page.dart:206`、`collapsing_header.dart:99` | 头图与首卡间距 16dp（`:232`）已够；如仍硬，在头图 `ClipRRect` 下补 1 层页面色渐变 |
| R6 | **聊天输入栏**：按判据该实心；实心后与气泡区（`surfaceContainerHigh`）同色，分隔只剩一条线 | `group_chat_page.dart:638`、`pm_chat_page.dart:224` | 保留现状的 `surfaceContainerHigh` + 顶边 hairline；真机上若糊，把输入栏底改成 `surfaceContainer`（比气泡深/浅一档），**不要**为此加一档透明度 |
| R7 | **性能不应变差**：捕获从 36 处降到 5~6 处，滚动更顺；但玻璃卡片以前兜住了 `PressScale` 的空白命中（`press_scale.dart:14` 的注释），实心 `prism.Card` 的命中是实体 | `app_card.dart:41` | 保留外层 `PressScale`，别顺手删 |
| R8 | **回归基线**：外观页的 `ThemeThumbnail` / `ThemeMockup` 画的是"玻璃底栏 + 实心卡"，本来就和目标一致；`docs/screenshots/` 里约 190 张会有一部分过期 | `design/components/theme_preview.dart`、`docs/screenshots/` | 本次已重拍四组：`cmp-glass-detail-light/dark/black.png`、`cmp-glass-home-light.png`；纯动效（`anim-*`）不受影响，别整目录重拍 |
| R9 | **prism 的 `LiquidGlassScope` 是整棵树一个**：想让"某个页面全部实心"只能再包一层 `LiquidGlassScope(enabled: false)`，不要改根节点，否则底栏也跟着没了 | `app.dart:46` | 需要时在页面级包；本次方案用不到 |
| R10 | **浏览器工具栏**是这次唯一「玻璃压在不受控画面上」的位置（网页），折射可能读起来花 | `web_page.dart:774` | 先按表给玻璃；真机不好就单改这一处回实心，别为它加档 |

## 七、深色模式色阶建议

原则取自 prism 的 `SurfaceLevel`（`prism_ui/lib/surface.dart:10`）：**深色模式只往上
走一级，绝不往下**（深色页面 `surface` 几乎全黑，往下走等于看不见）。

| 用途 | 浅色 | 深色 | 纯黑模式（`toPureBlack`） |
|---|---|---|---|
| 页面底 | `surfaceContainer`（现状） | `surface` | `#000` |
| 内容卡（AppCard） | `surfaceBright` | **`surfaceContainer`** | `surfaceContainer` 减掉 `surface.tone` 后的那档（`color.dart:305` 已算好） |
| 内嵌块（卡内的小块、图标井） | `surfaceContainer` | `surfaceContainerHigh` | 同上，再上一档 |
| 最深内嵌（输入框、进度槽） | `surfaceContainerHighest` | `surfaceContainerHighest` | 同上 |
| 浮层卡（弹窗底、`floatingOf`） | `surfaceBright` | `surfaceContainerHigh` | — |
| 边框（要在深色补的那条） | 无（靠阴影） | `outlineVariant` @ 10% | `outlineVariant` @ 16% |

三条具体建议：

1. **不要用 `surfaceBright` 当深色卡底**。`glass.dart:208` 的注释已经踩过一次
   （"不再用 surfaceBright + 白边，那会发白"）。深色卡用 `surfaceContainer`。
2. **纯黑模式必须验**：`theme_state` 里 `pureBlack` 是用户可选档，开了以后
   `surface=#000`、`surfaceContainer` 掉到 tone 4 附近，卡片与页底的差只有 2~3 tone。
   这时**边框是唯一的分界**（不是阴影，阴影在黑上看不见），所以 R2 的边框要按
   `pureBlack ? 16% : 10%` 给。
3. **内部 fallback 的 alpha 沿用现有值**，别重调：深 0.66 / 浅 0.72（`glass.dart:222`），
   底栏 fallback 用 0.72 / 0.88（`app_dock.dart:239-240`）。这几个数是在真机上调过的。
   它们是 fallback 的实现细节，不是可调的档位。

对比度检查点（不达标就换档，不要靠加白边救）：卡片标题 `onSurface` vs 卡底 ≥ 7:1；
副标题 `onSurfaceVariant` ≥ 4.5:1；气泡（`primary` 底 + `onPrimary`）≥ 4.5:1 ——
这一条 `color_scheme.dart:49-60` 已经按 WCAG 算过，别在玻璃/实心切换时绕开它。

## 八、验收

**analyze 说明**：本机没有 Flutter/Dart SDK（`flutter: command not found`），
`flutter analyze` 跑不了。本次只新增本文档，没有 Dart 改动（工作区里别的改动属于
并行的会话，不在本文范围内），所以静态检查无新增风险；实施阶段请在装有 SDK 的机器上
先跑一次 `flutter analyze` 记下基线，再对比改动后的 issue 数，并对照
`docs/m3fix-acceptance.md` 的流程。

实施后的目视清单（每屏都要在浅色 / 深色 / 纯黑三档各看一次）：

1. 首页：tab、搜索入口、banner、列表卡 —— 卡应有清晰边界，滚动不掉帧
2. 详情页：头图 → 首卡接缝、6 张卡之间的间隔、网盘链接按钮
3. 群聊/私聊：气泡、输入栏、新消息浮动按钮、长按菜单（菜单必须是玻璃）
4. 下载中心：进度条在实心卡上的对比
5. 抽奖：转盘窗口与主卡都实心，层次只能靠 `SurfaceLevel`，落差是否还在
6. 外观页：三档缩略图与真实效果的对应关系仍然成立
7. 看图/画廊/浏览器：关闭键是否真的"浮"起来了（这是本次玻璃的正面收益）
8. 底栏：无 / 标准 / 极致三档 + shader 不可用时的 fallback，全部可辨

## 九、已定的取舍（记录）

- **两档，不设第三档**（用户 2026-12 决定）：`solid / glass`，`frosted` 只作为
  `GlassSurface` 的内部 fallback，不进区域表、组件选不到。少一档少一堆判断。
- **照片/网页上的元素按身份分**：可点的工具（关闭键、跳转键、工具栏）算 `glass`；
  说明文字（头图版本徽标、公告条）算 `solid`。
- 浏览器工具栏是唯一的灰区（见 R10），允许真机后单点退回实心，不因此恢复第三档。
- 待拍：无。实施按第五节执行，前置条件是 `page_bar` / `press_scale` 那批先合入。

## 十、落地记录（实施后回填）

- 已按本表实施：`AppCard` 去掉 `glass` 参数、`GlassSurface` 吃 `layer`、A 组 5 个浮层
  换玻璃、错误态改实心、外观页文案点明「只作用于浮层」。
- 底栏 `_DockSurface`、prism 组件、`_Lens` 的托盘色一行未动。
- 关闭键没有各写一份：三个看图页统一调 `PageBar.glassCircle`，避免三份 rim/按压逻辑。
- 页码做成玻璃胶囊（原先只是白字压在照片上，亮图上看不清）。
- 代码量：产品代码净增约 15 行（两处原本不存在的页码胶囊 + `_FrostedSurface` 从内联
  提成私有类），测试净增约 80 行；删除的是 `AppCard` 的玻璃分支、`BrowseErrorView` 的
  玻璃卡、三处 `glass:` 实参。

### 真机实测（SEA-AL00，Android 10）

包：`2a8f269`（实现）+ `023fc99`（测试修正）的 release APK，版本 1.1.29。

| 项 | 上一版（全玻璃） | 本版（内容实心） |
|---|---|---|
| 浅色 · 详情页 | 卡片白面 + 亮 rim | 白面，卡片/页面差几乎为零（`cmp-glass-detail-light.png`） |
| 深色 · 卡片底 vs 页面底 | 39,40,43 vs 19,19,21（玻璃 tint 更深） | 37,38,40 vs 19,19,21（`surfaceContainer`），差 18 tone |
| 深色 · 卡片边缘 | 玻璃 rim（81~95） | 1px 边 `outlineVariant @10%`（40），只把边收干净 |
| 纯黑 · 卡片底 vs 页面底 | 24,25,26 vs 0 | 25,26,28 vs 0，边 `@16%`（32） |
| 详情页滚动帧（60Hz 面板） | p50 16.7ms，jank 0.8~1.6%，最坏帧 116.7ms | p50 16.7ms，jank 0~2.4%，最坏帧 50ms |

60Hz 面板上两版都跑满 vsync，掉帧率差异在噪声内；能确定的是**没有变差**，
最坏帧从 116.7ms 降到 50ms。玻璃捕获从 36 处降到 6 处是结构性的，不靠这组数字证明。

降级：玻璃切「无」+ 纯黑，卡片仍是实心带 1px 边、详情页不白屏（`a-detail-black-glassoff-2.png`）。
底栏：`悬浮/固定` 两档、选中镜头、`off` 档的纯色托盘都正常，`_DockSurface` 一行未改，
首页底栏区域前后像素差 mean 1.79/255。
