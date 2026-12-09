# 动效体系方案（anim-system）

状态：方案稿，页面还没接。本轮只落三样东西：

1. 「长按消息 → 操作面板」的参照参数，收进 `AppMotion`；
2. 预测返回的修复（2026-12-10 撤掉，见 §2）；
3. 这份分页方案。

页面转场下一轮再逐页换，先把方案给用户过。

---

## 0. 结论

- 页面动效按「页面关系」分 5 类，不是同一个动画套全站：
  容器变换、横向层级、自下而上、淡入微缩放、从控件长出。
- 设置只做 **1 个全局档位**（关 / 轻 / 标准 / 丰富），另给 5 类页面的覆盖；
  不做逐页开关（11 页 × 4 档 = 44 个组合，没人会调）。
- **预测返回已撤掉**（2026-12-10 用户要求）：返回一律普通 pop，没有系统
  预览；普通 push/pop 的左右方向不受影响（见 §2）。

---

## 1. 参照物：长按消息 → 操作面板

用户点名的动画。调用链：

- `group_chat_page.dart:558` → `prism.ContextMenuRegion(menuBuilder: ...)`
- `prism_ui/lib/context_menu.dart` → `AnchoredPopupRoute`（触点坐标）
- `prism_ui/lib/popup.dart` → `_RenderPopupMorph` + `PopupMenu`

实测参数（prism_ui，锁在 `ace24ee`）：

| 环节 | 数值 | 出处 |
|---|---|---|
| 触发 | 长按 500ms（`kLongPressTimeout`），`Feedback.forLongPress` 触觉 | `context_menu.dart:226` |
| 面板长出 | 从触点开始，450ms 弹簧：刚度 400、阻尼比 0.754、质量 1 | `popup.dart:71,104` |
| 内容出现 | 从面板宽度的 0.41 倍放大到 1，模糊 4 → 0 | `popup.dart:118,121,928` |
| 圆角 | 卡片圆角再叠一根刚度 324、阻尼比 0.75 的弹簧，延迟 70ms | `popup.dart:110,116` |
| 菜单卡展开 | 420ms、回弹 0.15；收回 340ms | `popup.dart:140,145` |
| 手指划过 | 行跟着变大；每换一行 `HapticFeedback.selectionClick` | `popup.dart:2308` |
| 定位 | 触点下方 8dp，避开被按住的那一行；屏幕左右 16dp 安全边 | `popup.dart:40,44` |
| 关闭 | 200ms 缩到 0.8 并淡出；有来源快照时改成 500ms 液滴回吸 | `popup.dart:73,79,203` |

为什么舒服：

- **空间连续**：面板从手指按下的地方长出来，不是从屏幕边缘飞进来。
- **先糊后清**：内容随面板展开从模糊变清楚，眼睛先看到「块」，再看到字。
- **回弹很小**：1% 量级的过冲，只用来「落地」，不表演。
- **触觉跟手**：长按一次、划过每行一次，动作和反馈同一帧。

收进 `AppMotion`（`lib/src/design/tokens.dart`）：

```dart
AppMotion.messageActionIn            // 450ms
AppMotion.messageActionOut           // 200ms
AppMotion.messageActionSpring        // 刚度 400 / 阻尼 0.754 / 0.45s
AppMotion.messageActionDismissScale  // 0.8
AppMotion.unfoldSpring               // 420ms / 回弹 0.15
AppMotion.releaseSpring              // 300ms / 回弹 0.15（拖拽/取消回弹）
```

**适用边界**：这套只给「从控件长出来的浮层」——菜单、快捷操作、评论输入条。
页面转场不能照搬：页面没有锚点，硬套会变成「从某个角落炸开」。

---

## 2. 预测返回（已撤掉）

2026-12-10 用户明确要求撤掉：部分页面从右往左的预览是反的，宁可不要预览。

- `AndroidManifest` 的 `android:enableOnBackInvokedCallback` 改为 `false`；
- 删除 `PredictiveBackScope`、`lib/src/nav/predictive_back.dart` 和全部
  `flutter/backgesture` 测试；
- 系统返回 / 手势返回一律走 `Navigator.maybePop`，动画仍是
  `AppPageRoute` 的弹簧；
- 普通 push/pop 的左右方向不变：横向层级仍是右进右出。

---

## 3. 全站动效方案

### 3.1 五类「打开方式」

#### A. 容器变换（shared bounds / hero）

元素从列表里的缩略图/图标长成整页，返回时缩回那个位置。

- 参数：320–360ms，`Curves` 用 prism 的 push 弹簧（300ms、临界阻尼）；
  内容延后 40ms 淡入；返回时反向。
- 适合：详情、截图全屏、视频封面、任何「点一个具体东西看它」的页面。
- 已有基础：`design/motion/app_hero.dart`、详情头图。

#### B. 横向层级（shared-axis X）

父页整体左移 0.3 屏并压暗，子页从右侧 1→0 推入；返回反过来。

- 参数：300ms、`AppMotion.settle` 的 push 弹簧；位移 0.3；不做缩放。
- 适合：设置 → 子设置、群资料 → 成员/相册、个人 → 通知。
- 理由：这是「同一叠纸往里翻一页」，用户对系统设置的心智就是这个。

#### C. 自下而上（vertical rise）

页面从底部 +8% 高度升起并淡入，下面的页面同时缩到 0.98 并压暗 0.15。

- 参数：320ms 弹簧（回弹 0.05）、背景 `_coveredDim`。
- 适合：群聊、私聊、浏览器、下载中心、抽奖这类「进入一个房间/拉出一个面板」
  的页面。
- 区别：群聊/私聊是内容主体，给全高；下载中心是任务面板，可以只占 0.9 屏，
  顶部露出底栏，暗示「拉出来还能推回去」。

#### D. 淡入 + 微缩放（fade & rise）

0.98 → 1 的缩放 + 180ms 淡入，无位移。

- 参数：160–180ms，`AppMotion.fade`；缩放 0.98；不做弹簧。
- 适合：搜索、关于、登录/注册、权限引导这类「短、工具、进来就干活」的页面。
- 理由：动效越少，键盘/输入框越早可用；这些页面不需要空间关系。

#### E. 从控件长出（anchored pop）

就是 §1 那套：锚点 + 450ms 弹簧 + 内容先糊后清。

- 适合：长按菜单、快捷操作、评论输入条、任何锚在某个按钮上的浮层。
- 不适合整页（没有锚点）。

#### A2. 镜头推近（作为 A 的变体）

全屏看图：缩略图位置不变，图片放大到铺满，背景 0.4s 内变黑。

- 参数：`AppMotion.enter` 240ms + `Hero`；返回用 `AppMotion.exit`。
- 已有实现：`screenshot_gallery.dart`；只补返回手势和 reduce motion。

### 3.2 页面映射

| 页面 | 原型 | 参数 | 理由 |
|---|---|---|---|
| 首页 | 根页面，无进出；tab 内容交叉淡入 + 列表 stagger | `enter` 240ms / `stagger` 40ms | 切 tab 是同一页换内容，不该有页面转场 |
| 分类 | B 横向层级（列表 → 分类/子分类） | 300ms，位移 0.3 | 父子层级在同一叠纸里 |
| 搜索 | D 淡入微缩放 | 160ms，0.98 | 进来就打字，快 |
| 详情 | A 容器变换（图标/头图 → 页面） | 320ms + Hero | 空间连续，已有头图 |
| 评论 | E 的上滑变体：从底部长出 0.35 屏的 sheet | 300ms 弹簧 + scrim | 评论是详情的附属，不该整页推入 |
| 群聊 | C 自下而上，全高 | 320ms，回弹 0.05 | 「进入一个房间」 |
| 私聊 | C（复用群聊的转场与气泡） | 同上 | 同一类会话 |
| 设置 | B 横向层级 | 300ms，位移 0.3 | 系统设置的层级感；用户点名 |
| 下载中心 | C 自下而上，0.9 屏 | 320ms，背景 0.98 | 从底栏拉出来的任务列表 |
| 外观 | B + 主题色 180ms 交叉淡入 | 300ms + 180ms 颜色 | 跟设置一致；换色不能闪 |
| 关于 | D 淡入微缩放 | 180ms，0.99 | 内容少，不表演 |
| 群资料/成员/相册 | B | 300ms | 设置的同类层级 |
| 通知 | B | 300ms | 从个人页进入 |
| 登录/注册 | D | 160ms，0.98 | 减少等待感 |
| 全屏图/视频 | A2 镜头推近 | 240ms + Hero | 已有，补手势 |
| 抽奖 | C + 内部老虎机（现有 `count`/`settle`） | 320ms | 活动页要有仪式感，但转场别抢老虎机 |

首页是 `HomeRoute` 级别（根），分类/搜索/详情等都在它上面 push，所以只有
「二级及以下」有转场；tab 切换只做内容淡入。

### 3.3 设置项设计：建议

**建议：只给 1 个全局档位 + 5 类页面覆盖，不做逐页开关。**

```
动效
  强度        [关] [轻] [标准] [丰富]     默认 标准
  按页面类型覆盖（默认跟随强度）
    浏览（首页/分类/搜索）     跟随 / 轻 / 标准 / 丰富
    详情与媒体                 跟随 / ...
    聊天                       跟随 / ...
    设置与工具                 跟随 / ...
```

- **关**：所有新转场 `Duration.zero`；返回仍 pop；保留系统/无障碍的
  即时反馈。
- **轻**：时长为标准的 0.7 倍，弹簧不做过冲（回弹参数归零）。
- **标准**：§3.2 的数值。
- **丰富**：时长 1.15 倍，容器变换加 1–2% 过冲，列表 stagger 从 40ms 到 60ms。

为什么不做逐页：

- 用户要的是「每页都舒服」，不是「每页都能调」；逐页开关会把「选哪种」的
  设计责任丢回给用户。
- 5 类已经能覆盖「这页适合什么」的差异；同一类里的页面（设置/外观/关于）
  本来就应该一样。
- 数据模型仍按 `PageMotionKind` 存，以后要放开逐页只是在 UI 上多一层列表，
  不用改路由。

与现有设置的关系：复用 `ThemeController` / `ThemeSettings` 的持久化与
`TabSwitchScope` 的注入方式；外观页现有「动画」开关只是 tab 动画，别混用，
新档位单独一项。

**reduce motion 永远最高优先级**：`MediaQuery.disableAnimations` 为 true 时
所有档位都按「关」执行，且设置页里置灰说明原因。

### 3.4 和现有动效的关系

- `AppMotion`（`design/tokens.dart`）仍是唯一的曲线/时长来源；本轮新增的
  `messageAction*`、`releaseSpring`、`unfoldSpring` 都在这里。
- 不引入 `Curves.ease`；需要弹簧就用 `prism.SpringCurve` /
  `SpringDescription`，需要淡入就用 `AppMotion.fade`。
- `prism.dropletSpring` 只通过 `AppMotion.settle` 使用；新转场不要各自
  new 一根弹簧。
- 不引新依赖；不碰 `prism_ui` 的锁 commit。页面转场写成 app 侧的
  `AppPageRoute`（`PageRoute` + 自己的 `buildTransitions`），只在导航层使用。

### 3.5 落地顺序

1. **导航层**（不碰页面内容）：`AppPageRoute` + `AppNavigator.push(context,
   page, kind)`，先把普通返回、`PopScope`、reduce motion 统一；
   页面里只把 `BaseNavigator.push` 换成 `AppNavigator.push`（一行）。
2. **B 横向层级**：设置、外观、关于、群资料、通知——同一套参数，先验证。
3. **C 自下而上**：群聊、私聊、浏览器、下载中心、抽奖。
4. **A/A2 容器变换**：详情、全屏图、视频封面（复用现有 Hero）。
5. **D 淡入微缩放**：搜索、登录、注册、权限引导。
6. **E**：只把现有 prism 菜单/评论输入条接上，不重写。
7. 设置项与逐类覆盖；帧测试按 kind 各 6 帧，和本轮同一套 harness。

---

## 4. 上一轮证据（已随功能撤掉）

预测返回的帧图与读数已删除，`docs/screenshots/anim-predictive-*` 不再存在。
本轮证据见 §5.4 / §5.5。

---

## 5. 本轮实施（导航层 + 设置 + 三页）

### 5.1 导航层

`lib/src/nav/`：

- `page_motion.dart`：`PageMotionLevel`（关/轻/标准/丰富）、`PageMotionKind`
  （容器/横向/自下而上/淡入/控件长出）、`PageMotionSpec`（时长、弹簧、
  起手缩放/位移）、`PageMotionSettings`（全局 + 覆盖）与 `PageMotionScope`。
- `app_page_route.dart`：`AppPageRoute` 继承 prism `CardPageRoute`，保留
  `scopePageRoute`、`KeyboardInsetHold`、玻璃层级与拖拽返回，只换
  `buildTransitions`：
  - 横向：`dx = ((1 - 本页动画) - 0.3 * 下一层动画) * 宽度`；右进右出。
  - 容器：起手 0.94 缩放 + 淡入 + 圆角收拢。
  - 自下而上：0.10 屏升起 + 淡入 + 15% 压暗。
  - 淡入微缩放：0.98 → 1。
  - `off`：`didPush/didPop` 直接到端点，不做转场。
- 上一页仍是 prism 路由时，覆盖 `dragBackOverdrag` 让它在容器/自下而上/
  淡入时停在原位，不改 prism 源码。
- `appPush(context, page, kind:)` 在 push 这一刻从 `PageMotionScope` 解析
  档位与覆盖；`reduce motion` 按关执行。

### 5.2 设置

- `ThemeState.motion` + `ThemeSettingsStore` 的 `motion_level` /
  `motion_kind_<name>`；未知旧值全局回落标准、覆盖回落跟随。
- 设置 → 外观 → 「页面动画」→ `MotionSettingsPage`：全局 4 档 +
  5 类页面的「跟随/关/轻/标准/丰富」。页面自身走横向层级。

### 5.3 已接入（只这三类）

| 页面 | 入口 | 原型 |
|---|---|---|
| 设置 | `profile_page` → `SettingsPage` | 横向层级 |
| 详情 | `openAppDetail` 的所有入口 | 容器变换 |
| 群聊/私聊 | 群列表、通知页、通知点击、私聊列表 | 自下而上 |

其余 8 页仍然走 prism `CardPageRoute`，下一轮按 §3.2 铺开。

### 5.4 回归与证据

- 一次点击进详情、返回回原页且来源列表滚动位置不变：原有测试 +
  新增 `app_page_route_frames_test.dart` 的「返回一次、滚动位置不变」。
- 玻璃：`AppPageRoute` 不改 `scopePageRoute`/`SurfaceLevel`，只包一层
  transform；详情原本就是自绘转场，观感不变。
- 底栏/键盘：未动 `ShellPage`、`AppDock`、`KeyboardInsetHold`。
- 帧证：`test/nav/app_page_route_frames_test.dart`，横向/容器/自下而上
  各 5 帧（0–320ms，含进入模糊）；CI artifact `motion-frames-*`，仓库里的拼图：
  - `docs/screenshots/anim-motion-horizontal.png`
  - `docs/screenshots/anim-motion-container.png`
  - `docs/screenshots/anim-motion-rise.png`
- 设置：`docs/screenshots/anim-motion-settings-entry.png`（设置里的入口）、
  `anim-motion-settings.png`（动画页：全局强度 + 5 类覆盖）。
- 落盘/重启保持：`test/theme/motion_settings_test.dart` 用 mock prefs
  保存后重新建 store 读回；未知值回落标准/跟随。
- CI：Flutter 构建 run `290`（commit `45e4188`）全绿；帧 artifact
  `motion-frames-290-45e41882dec0ded69c0f4f88e2f40dbec4d1bbdd`
  （`build/frames/`，含各单帧与 trace；160ms 处能看到进入模糊）。
- 关档位：`AppPageRoute` 的 didPush/didPop 直接到端点；帧测试断言推入
  一帧后位置为 0。

### 5.5 2026-12-10 调整

- **撤掉预测返回**：见 §2。
- **返回键**：`PageBar.back` / `circleBack` 统一成 FlClash 同款圆形玻璃
  （`TonalButtonTheme(glass: ...)` + prism `IconButton` +
  `Glyphs.backFor(platform)`）；玻璃关掉时退化成带 1px 边的纯色圆片。
  按下 0.96 + `HapticFeedback.selectionClick`，松手 `AppMotion.pressSpring`。
  网页页的关闭键走 `PageBar.glassCircle`。
- **入场**：`AppPageRoute` 在 push 时给内容加 blur 12→0、opacity 0→1、
  scale 0.98→1，约 300ms，曲线用 `AppMotion.fade`；返回不做。
- **长按**：`PressScale` 增加 500ms 长按 0.97 + `mediumImpact` + 弹簧回弹；
  `AppCard`（含 `ContentListRow`）与聊天气泡接入。群聊长按菜单本身已有
  触觉，气泡不重复给；设置里的分组行不改，避免长按后的松手误触发行点击。
- **弹簧**：`AppMotion.pressSpring`（刚度 400、阻尼比 0.75）统一给按压、
  长按、返回键。
