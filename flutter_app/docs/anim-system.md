# 动效体系方案（anim-system）

状态：方案稿，页面还没接。本轮只落三样东西：

1. 「长按消息 → 操作面板」的参照参数，收进 `AppMotion`；
2. 预测返回的第二轮修复 + 帧证；
3. 这份分页方案。

页面转场下一轮再逐页换，先把方案给用户过。

---

## 0. 结论

- 页面动效按「页面关系」分 5 类，不是同一个动画套全站：
  容器变换、横向层级、自下而上、淡入微缩放、从控件长出。
- 设置只做 **1 个全局档位**（关 / 轻 / 标准 / 丰富），另给 5 类页面的覆盖；
  不做逐页开关（11 页 × 4 档 = 44 个组合，没人会调）。
- 预测返回的真机预览在 SEA-AL00 上抓不到：Android 10 没有 33+ 的
  `OnBackInvokedCallback` / 手势进度通道。帧证用真路由 + 真
  `PredictiveBackScope` 在测试渲染里抓，见 §2.3。
- 右边沿的预测返回暂时不跟手：prism 的转场只有一个退出方向。等 §3 的
  `AppPageRoute` 有了认方向的转场再打开。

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

## 2. 预测返回

### 2.1 前两轮修了什么，为什么还不对

- `b90be3e`：接上 Android 13+ 手势，`progress` 翻成路由动画值。
- `7f2610d` / `60f0cef`：重复 `start` 不再把动画写回原位；`commit` 先
  `pop` 再交还框架，避免框架的匀速 `animateBack` 盖掉路由弹簧。

用户复测仍报「一坨屎」。复查手势路径，剩下两处不是手感问题，是方向 / 曲线
根本不对：

1. **右边沿预览是反的。** prism 的页面转场只有一个方向：
   `_dx = (1 - 动画值) * 宽度`（`page_transition.dart:770`），永远向阅读端
   退出。Android 的返回手势左右边沿都行；从右边沿往左划时，手指向左、页面
   向右，预览比没有还糟。
2. **取消是匀速急停。** 框架的 `handleCancelBackGesture` 走
   `controller.forward()`（`routes.dart:583`）：从当前值匀速走完、末帧直接
   停住。普通返回是弹簧，两者不是一种手感；取消又恰好是用户最常做的动作
   （划了一下又反悔）。

顺手修掉一个竞态：上一次手势没有收到 `cancel/commit` 时，`_active` 会留在
栈里；下一次手势的 `commit` 会在旧页面的 scope 上再 `pop()` 一次。

### 2.2 这轮改了什么

`lib/src/nav/predictive_back.dart`：

- **跟手**：左边沿仍然 `1 - progress` 直接写路由动画，1:1 跟手指，不做 ease。
- **右沿**：仍然接住手势（不接的话 `commit` 会和回弹抢同一个 controller），
  但页面停在原位，松手按普通返回退出。`predictiveBackEdgeSupported` 一处开关，
  等认方向的转场落地就能打开。
- **取消**：不再调框架的 `handleCancelBackGesture` 让它匀速走；用
  `AppMotion.releaseSpring`（300ms、回弹 0.15，和 prism 拖拽返回同一根）自己
  驱动 `handleUpdateBackGestureProgress`，走完再交还框架收尾。新手势会停掉
  旧回弹并作废旧的回调。
- **取消的映射**：`handleUpdateBackGestureProgress(progress:)` 要的是路由
  动画值（1 = 原位），不是系统的 progress。首版在回弹里传了 `1 - 值`，
  帧证里页面越弹越退，改正后才有 §2.3 的单调回位。
- **commit**：保持上一轮的「先 pop、再交还框架」；帧证确认松手后动画值单调
  下降，没有回跳。
- **陈旧 active**：`start` 时如果 `_active` 但本路由已不是栈顶，直接作废；
  本页是栈顶时任何新返回都先停回弹。
- `reduce motion`：取消直接回位，不做弹簧。

### 2.3 帧证

抓法（`test/nav/predictive_back_frames_test.dart`）：

- 真的 `prism.CardPageRoute` + 真的 `PredictiveBackScope`，页面内容是色块 +
  24 行列表；
- 走 `flutter/backgesture` 平台通道，和真机是同一组事件；
- 每个场景按 0/60/120/180/240/300ms 各抓 6 帧（`RepaintBoundary.toImage`）；
- CI 把 `build/frames/` 作为 `motion-frames-*` artifact 上传。

四组：

| 组 | 动作 | 期望 |
|---|---|---|
| `follow-*` | 左边沿跟手 0→5/6 屏 | 动画值 = 1 - 手指进度，逐帧线性 |
| `normal-*` | 普通返回 | 单调下降，300ms 基本退完 |
| `commit-*` | 拖到 50% 松手 | 从 0.5 接着弹簧走，单调下降，不回跳 |
| `cancel-*` | 拖到 50% 取消 | 单调回位，第一段位移明显大于最后一段（减速） |

实测读数（每格 60ms，第一帧在 pump 后约一帧）：

| 组 | 0 | 60 | 120 | 180 | 240 | 300ms |
|---|---|---|---|---|---|---|
| follow | 1.000 | 0.833 | 0.667 | 0.500 | 0.333 | 0.167 |
| normal | 0.846 | 0.385 | 0.150 | 0.054 | 0.019 | 0.006 |
| commit | 0.423 | 0.192 | 0.075 | 0.027 | 0.009 | 0.003 |
| cancel | 0.500 | 0.694 | 0.893 | 0.978 | 1.000 | 1.000 |

`commit` 从 0.5 起手，到 300ms 只剩 0.003，没有回跳；`cancel` 单调回到 1，
前 60ms 走了 0.194、最后 60ms 只走 0.022，是弹簧不是匀速。

帧图（每张 6 帧横排，左→右 0/60/…/300ms）：

- `docs/screenshots/anim-predictive-follow.png`
- `docs/screenshots/anim-predictive-normal.png`
- `docs/screenshots/anim-predictive-commit.png`
- `docs/screenshots/anim-predictive-cancel.png`

帧证直接抓出了这轮的一个实现 bug：取消回弹把**系统方向**的 `1 - 值` 传给了
`handleUpdateBackGestureProgress`（它要的是路由值，1 = 原位），页面越弹越退。
第一版帧里 `cancel` 从 0.5 一路掉到 0；改正后才出现上表的单调回位。

**真机限制（必须说清）**：预测返回要 Android 13+（API 33），SEA-AL00 是
Android 10（API 29，`ro.build.version.sdk=29`），系统不会发
`startBackGesture`。这台机器也没有 `screenrecord`，普通返回的 60ms 连拍同样
抓不了，所以四组帧全部来自测试渲染。测试渲染和真机共用同一套 Dart 转场与
同一组手势事件，差的是 Skia/Impeller 的合成；位置、曲线、有没有回跳都对得上。

### 2.4 还没解决的

- **右沿仍然没有预览**。要真正修，需要转场知道 `swipeEdge`：右沿时页面向左退、
  上一页从右侧进。§3 的 `AppPageRoute` 第一版就带上这个。
- **没有接手指速度**。`PredictiveBackEvent` 只有 `progress` 与 `touchOffset`；
  下一轮可以用 `touchOffset` 的差分估算速度，松手时喂给弹簧。
- **视频/全屏图**：`VideoPlayerPage` 和 `ScreenshotGallery` 没有 `PageBody`，
  也就没有 `PredictiveBackScope`，手势进来会退回普通返回。它们本来就是
  全屏媒体页，等 §3 的导航层统一挂 scope 再处理。
- 真机验收（有 Android 13+ 设备时）：系统里开预测返回，从左右边沿各划一次，
  看页面是否跟手、松手是否只有一段弹簧、取消是否减速；再和
  `docs/screenshots/anim-predictive-normal.png` 对比。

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

- **关**：所有新转场 `Duration.zero`；预测返回仍 pop，但不做预览；保留
  系统/无障碍的即时反馈。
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
- 不引新依赖；不碰 `prism_ui` 的锁 commit。认方向的转场写成 app 侧的
  `AppPageRoute`（`PageRoute` + 自己的 `buildTransitions`），只在导航层使用。

### 3.5 落地顺序

1. **导航层**（不碰页面内容）：`AppPageRoute` + `AppNavigator.push(context,
   page, kind)`，先把预测返回的方向、`PopScope`、reduce motion 统一；
   页面里只把 `BaseNavigator.push` 换成 `AppNavigator.push`（一行）。
2. **B 横向层级**：设置、外观、关于、群资料、通知——同一套参数，先验证。
3. **C 自下而上**：群聊、私聊、浏览器、下载中心、抽奖。
4. **A/A2 容器变换**：详情、全屏图、视频封面（复用现有 Hero）。
5. **D 淡入微缩放**：搜索、登录、注册、权限引导。
6. **E**：只把现有 prism 菜单/评论输入条接上，不重写。
7. 设置项与逐类覆盖；帧测试按 kind 各 6 帧，和本轮同一套 harness。

---

## 4. 本轮证据

- 修复 commit：`33414ea`（`fix(predictive-back): cancel 的进度传了系统方向…`；
  前一提交 `6bd2d7b` 是方向/取消/参照参数）
- CI：Flutter 构建 run `264`（run id `48277774281`，commit `33414ea`），
  静态检查 / 单元测试 / 转场帧都通过
- 帧 artifact：`motion-frames-264-33414eab6ab85e518dd36ceea8f24c52eed39bcf`
  （`build/frames/`，含 24 张单帧与两份 trace）
- 已拷入仓库的拼图：
  - `docs/screenshots/anim-predictive-follow.png`
  - `docs/screenshots/anim-predictive-normal.png`
  - `docs/screenshots/anim-predictive-commit.png`
  - `docs/screenshots/anim-predictive-cancel.png`
- 真机：SEA-AL00（Android 10 / API 29）没有预测返回通道，录制也不可用
  （系统没有 `screenrecord`），所以只能给测试渲染帧；普通返回的弹簧曲线与
  `normal-*` 一致（同一 `CardPageRoute`、同一 `didPop` 路径）。

## 5. 本轮实施（导航层 + 设置 + 三页）

### 5.1 导航层

`lib/src/nav/`：

- `page_motion.dart`：`PageMotionLevel`（关/轻/标准/丰富）、`PageMotionKind`
  （容器/横向/自下而上/淡入/控件长出）、`PageMotionSpec`（时长、弹簧、
  起手缩放/位移）、`PageMotionSettings`（全局 + 覆盖）与 `PageMotionScope`。
- `app_page_route.dart`：`AppPageRoute` 继承 prism `CardPageRoute`，保留
  `scopePageRoute`、`KeyboardInsetHold`、玻璃层级与拖拽返回，只换
  `buildTransitions`：
  - 横向：`dx = 方向 * ((1 - 本页动画) - 0.3 * 下一层动画) * 宽度`；
    右沿时整条栈镜像（上一页从右侧进）。
  - 容器：起手 0.94 缩放 + 淡入 + 圆角收拢。
  - 自下而上：0.10 屏升起 + 淡入 + 15% 压暗。
  - 淡入微缩放：0.98 → 1。
  - `off`：`didPush/didPop` 直接到端点，不做转场。
- 上一页仍是 prism 路由时，覆盖 `dragBackOverdrag` 让它也跟着镜像/
  停在原位，不改 prism 源码。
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
  新增 `app_page_route_frames_test.dart` 的上一页位置断言。
- 玻璃：`AppPageRoute` 不改 `scopePageRoute`/`SurfaceLevel`，只包一层
  transform；详情原本就是自绘转场，观感不变。
- 底栏/键盘：未动 `ShellPage`、`AppDock`、`KeyboardInsetHold`。
- 帧证：`test/nav/app_page_route_frames_test.dart`，横向/容器/自下而上
  各 5 帧（0–320ms）+ 右沿预测返回 4 帧（20/40/60/80%）；CI artifact
  `motion-frames-*`，仓库里的拼图：
  - `docs/screenshots/anim-motion-horizontal.png`
  - `docs/screenshots/anim-motion-container.png`
  - `docs/screenshots/anim-motion-rise.png`
  - `docs/screenshots/anim-motion-right.png`（右沿预测返回 20/40/60/80%，
    页面 dx = -72/-144/-216/-288，上一页 dx = +21.6）
- 设置：`docs/screenshots/anim-motion-settings-entry.png`（设置里的入口）、
  `anim-motion-settings.png`（动画页：全局强度 + 5 类覆盖）。
- 落盘/重启保持：`test/theme/motion_settings_test.dart` 用 mock prefs
  保存后重新建 store 读回；未知值回落标准/跟随。
- CI：Flutter 构建 run `280`（commit `ab9da2f`）全绿；帧 artifact
  `motion-frames-280-ab9da2fc1c9d1ad8f0d3894e8e93b801be0013bf`
  （`build/frames/`，含各单帧与 trace）。
- 关档位：`AppPageRoute` 的 didPush/didPop 直接到端点；帧测试断言推入
  一帧后位置为 0。
