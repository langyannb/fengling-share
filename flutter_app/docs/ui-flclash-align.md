# UI 对齐 FlClash 实物（外观 / 底栏 / 设置）

范围：`appearance_page.dart`、`design/components/theme_preview.dart`（新）、
`design/components/app_dock.dart`、`design/components/settings_group.dart`、
`settings_page.dart`、`page_bar.dart`、`theme/color_scheme.dart`、
`theme/theme_state.dart`，以及四个 tab 页的底部留白。
业务行为未改：没有新增设置项，也没有改任何网络/存储/登录逻辑。

## 方法：对着实物改，不靠源码猜

参照物是 FlClash 0.9.5 在同一台机器（PHK110，1240×2772，560dpi）上的真机
截图，存在 `flutter_app/docs/refs/flclash/`：

| 文件 | 内容 |
|---|---|
| `flclash-theme-1.png` | 主题页顶部：整块手机预览 + 主题模式三行 |
| `flclash-theme-2.png` | 纯黑模式、主题色彩（圆形色板）、配色风格、底栏 |
| `flclash-theme-3.png` | 底栏选项、选项卡动画、液态玻璃三档 |
| `flclash-theme-4.png` | 液态玻璃、字体、文本缩放 |
| `flclash-settings.png` | 设置页全貌 + 液态玻璃底栏 |

截图未入库到发布物，只是 PNG 参照（不涉及 FlClash 源码）。

## 量出来的参照值（1240px ÷ 3.5 = dp）

| 项 | FlClash 实测 | 换算 |
|---|---|---|
| 页面左右边距 | 56px | 16dp |
| 卡片圆角 | 弧长拟合 ≈100px | 28dp |
| 卡片底色 | `#FFF8F5` | = 本版 `surfaceBright` |
| 页面底色 | `#F6ECE7` | = 本版 `surfaceContainer`（种子橙） |
| 主色（底栏选中/对勾） | `#DE7405` | 本版 accent 算出 `#DC7600` |
| 分组之间的留白 | 卡底→标题 37dp | 35（prism `listSectionGap`） |
| 分组标题→卡片 | ≈25dp | 22 |
| 主题模式行高 | 184px | 52.6dp |
| 行缩略图 | 153×105px | 44×30dp |
| 行标签字号 | 字高 56px | 17sp（`body`） |
| 分组标题 | 字高 56px，w600，`onSurfaceVariant` | `headline` 17sp |
| 色板圆点 | 直径 112px，6 列，左右 16dp，间距 ~19dp | 32dp / 6 列 |
| 设置行高（无副标题） | 52.6dp | 同 prism 的两行公式 22+2×15.5 |
| 行分隔线 | 从文字左缘起、右边距 16dp，颜色 `onSurface` 14% | 同 prism `Divider` |
| 底栏 | 高 63dp、左右浮边 13dp、选中块盖满整格 | 62dp / 13dp / 整格 |
| 底栏图标与底 | 选中项图标+文字同色（主色） | 同 |

## 差距表（改前 → 改后）

| 位置 | 改前 | 实物 | 改后 |
|---|---|---|---|
| 外观页首屏 | 236dp 渐变 + 玻璃卡里放按钮/开关 | 一整块白卡，里面是可辨认的迷你手机（顶栏、主卡、波形卡、分段控件、开关、迷你底栏） | `ThemeMockup`：322×364dp 卡 + 168×312dp 手机 + 7 个形状块 |
| 分组标题 | 纯文字，17sp `onSurface` | 图标 + 文字，`onSurfaceVariant` | `CupertinoIcons` 22dp + 10dp + `headline` |
| 主题模式 | 分段控件 | 三行，每行一张 44×30 缩略图 + 右侧对勾 | 三行 `_ModeRow` |
| 色板 | 44dp 格子 + `Wrap` 8dp，19 个连排 | 6 列圆形色点、32dp、选中橙环+勾 | 6 列 `spaceBetween`，18 个预设；自定义色单独一行 |
| 玻璃 | 开关 + 两档分段 | 三行带缩略图（无/标准/极致） | 三行，映射 `enableBlur` + `glassQuality` |
| 卡片颜色 | 分组内容直接铺在页面上，只有 14dp 圆角 | 28dp 圆角白卡 | `prism.Card(radius: 28)` |
| 底栏浮边 | 21dp | 13dp | 13dp |
| 底栏选中块 | 缩进 4dp 的圆角方块 | 盖满一格、主色薄雾（橙色气泡） | 整格、`primary` 22%（玻璃时 16%） |
| 列表最后一项 | 底部留白写死 120/128/96 | 留出底栏高度 | 统一 `AppDock.insetOf(context)` |
| 设置页标题 | 居中栏标题 20sp | 左侧大字 22sp | 圆形返回 + `title2` 左对齐大字 |
| 设置分组标题 | 黑 17sp、与卡片间距 12dp | 灰棕 17sp、上 35 下 6 | `prism.ListHeader` |
| 设置行图标 | 40dp 图标井（抬升一层底色） | 裸图标 22dp | 裸 `Icon` 22dp |
| 设置行字号 | 标题 15sp / 副标题 12sp | 标题 17sp | `body` / `footnote` |
| 中性色阶 | monet 原样，暖种子把 surface 染成橄榄 | 几乎不着色（米白） | surface/surfaceBright 色度 ≤1.5，容器 ≤3 |
| 主色 | M3 tone 40（#8A5023 发闷） | 种子本色（#DE7405） | 种子色重定调到 35~60（深色 50~75） |
| 默认种子 | 经典蓝 | 橙 | `PresetColor.orange`（0xFFFF8F1F） |


## 底栏：照抄 navigation_dock.dart（GPL-3.0）

`lib/src/design/components/app_dock.dart` 现在以 FlClash 的
`plugins/prism_ui/lib/navigation_dock.dart` 为蓝本重写。前提先查过：
我们探测到的 prism_ui 提交 `ace24ee` 与 FlClash 0.9.5 的页脚提交 `cae9a43`
在 `navigation_dock.dart` 与 `liquid_glass.dart` 上 `git diff` 为空 ——
同一个实现，不存在「版本差」。

照抄的数值：

| 项 | 值 |
|---|---|
| 栏高 / 左右浮边 / 栏内 padding | 62dp / 21dp / 4dp |
| 每格 | 70dp（4 格、短标签时由 `_dockLayout` 算出） |
| 镜头宽 | 94dp（`_minFourLens`），相邻镜头重叠 24dp |
| 镜头旅行弹簧 | `SpringDescription.withDurationAndBounce(400ms, bounce 0.15)` |
| 图标 / 标签 / 间距 / 内容上抬 | 24dp / 10.5dp / 1dp / 1dp |
| 栏阴影 | `dockShadows`：0.08 shadow @24/8 + 0.04 @3/1 |
| 玻璃 | `LiquidGlassStyle.pill`：tint `#93F4F4F4`、haze 0.72、hazeBlur 15.6、saturation 2.1、hairline 0.35 |
| 镜头（玻璃上） | secondary 色阶托盘：浅色 tone 90、深色 tone 4，alpha 0.85 |
| 镜头（纯色档） | `secondaryContainer` |

三档玻璃：

| 设置 | 渲染 |
|---|---|
| 无 | 纯色浮层胶囊 + 栏阴影 |
| 标准 | `LiquidGlassQuality.standard`：prism 把 haze 换成普通 blur（无折射/色散） |
| 极致 | `LiquidGlassQuality.ultra`：haze + 折射 + 边缘高光/色散 |

shader 不可用时（`GlassMode.fallback`）走 `_FrostedSurface`：`BackdropFilter`
标准 8 / 极致 18 的 sigma + 描边强度，三档仍然肉眼可分。

与上游的三处差异（都写在文件头）：

1. 目的地用项目自己的图标 widget（Cupertino），不用 prism 的 `Glyph`；
2. 保留未读角标（上游 dest 只有 glyph+label）；
3. shader 缺失时的静态降级分级（上游只会退成纯色，三档在这里会分不清）。

底栏每次渲染会打一行日志，装机后用 logcat 验证：

```
[dock] glass shader/ultra/glass enabled=true capability=shader 可用
```

## 有一处故意和实物不同

FlClash 的选中胶囊是橙底白字（对比度 3.2:1）。本版 `onPrimary` 按 WCAG 算：
4.5:1 够就用白，不够就用种子色 tone 10 的深棕。所以橙色主题下选中胶囊是
**橙底深棕字**。`test/theme/color_scheme_test.dart` 的 4.5:1 闸门保持不动。

## 没做（实物有、本项目没有对应开关）

- 字体、文本缩放：`ThemeState` 里没有这两项，画出来就是假控件，宁可不画。
- 「配色风格」是 4 个胶囊（鲜明/氛围/柔和/单色），不是实物那种「标签 + 当前值 +
  ⌄」的下拉行：取色与档位已和实物一致，只是容器不同。
- 系统取色那个带吸管徽标的色点还没有（本项目的动态取色是独立开关）。
- 关于页：本批没动（参照集里没有关于页的实物截图）。

## 第二轮：纯黑模式 / 配色风格 / 选项卡动画（feat/appearance）

取色不再自己拼：`seededColorScheme()` 换成 prism_ui 里 FlClash 用的同一份
（`ColorStyle` = vivid/tinted/soft/monochrome），外面套 prism 的
`toPureBlack()`。旧的 9 种 `palette_style` 与 2021/2025 色彩规范一起去掉，
旧值按 TONAL_SPOT→鲜明、VIBRANT/FIDELITY→鲜明、EXPRESSIVE/CONTENT/RAINBOW/
FRUIT_SALAD→氛围、NEUTRAL→柔和、MONOCHROME→单色 迁移。

| 项 | 改前 | 现在 | 证明 |
|---|---|---|---|
| 主题模式缩略图 | 三行都画**当前**色板，深色行是浅米色 | 每行传自己那一档的色板，深色真黑、「自动」左浅右深 | `appearance_page.dart` `_modes()` 传 `schemeFor(light/dark)` |
| 纯黑模式 | 没有 | 标准 / 纯黑两行，深色下 `surface` 变 `#000000`，容器按差值压暗 | `theme_state.pureBlack` → `toPureBlack()`；`test/theme/color_scheme_test.dart` 断言 tone 0 |
| 主题色彩 | 18 个预设 + 自定义（色相条） | 不变（自定义仍走 `customColor` + 色相条） | 持久化键 `custom_color` |
| 配色风格 | 9 种 monet Variant + 色彩规范分段 | 鲜明/氛围/柔和/单色 四档，色度与色相关系都不同 | 测试断言四档互不相同、鲜明色度 > 柔和 |
| 选项卡动画 | 只有交叉淡入，无开关 | 滑动 / 淡入两项：滑动整页平移、淡入原地交叉淡入，四个 tab 仍保活 | `design/components/tab_switch.dart` + `test/design/tab_switch_test.dart` |
| 液态玻璃 | 三档 | 不变（本轮只读设置传参，渲染未动） | `enable_blur` + `theme_glass_quality` |

新增持久化键：`theme_pure_black`（bool）、`theme_tab_animation`
（`slide`/`fade`，默认 `fade` = 原来的行为）。选项卡动画的设置由根节点的
`TabSwitchScope` 下发，外壳页的 tab 结构不用拿控制器。

## 真机实测（华为 SEA-AL00，Android 10 / SDK 29，1080×2340 @480）

这台是测试机（不是主力机 PHK110），装的是 CI 出的 release 包
（commit `0150486`，sha256 `2e072df7…dd4397`），安装后与设备上 `base.apk` 的
sha 一致。玻璃在这台也报 shader 可用（`当前为真实 shader 玻璃（极致）`），
但 Android 10 没有预测返回，观感不代表主力机。

| 项 | 截图 | 读到的值 |
|---|---|---|
| 主题模式缩略图 | `look-p1-light.png` / `look-p1-dark.png` / `look-p1-black.png` | 浅色下「深色」缩略图是黑底，「自动」左浅右深；深色下同样成立 |
| 纯黑模式 | `look-p1-dark.png` vs `look-p1-black.png`、`look-home-dark.png` vs `look-home-black.png` | 页面底 `#15130F` → `#000000`；卡片 `#211E1A` → `#1C1915`、底栏一并压暗；浅色下切纯黑**无变化** |
| 主题色彩 | `look-custom-pink.png` | 自定义 + 色相条拖到洋红：整页主色/对勾/缩略图跟着变，`custom_color` 落盘 |
| 配色风格 | `look-style-vivid.png` / `-tinted` / `-soft` / `-mono` | 鲜明=种子橙、氛围=暖陶土中性、柔和=发闷的 M3 tone40、单色=全灰黑 |
| 选项卡动画 | `look-anim-slide.png` / `look-anim-fade.png` | 滑动：中间帧两页横向并排；淡入：中间帧首页不动、分类透出来（同机同页连拍） |
| 液态玻璃 | `look-glass-off.png`、`look-home-glassoff.png` vs `look-home-dark.png` | 「无」= 底栏整块不透明纯色（底下列表完全看不见），状态文字「玻璃已关闭，浮层改用纯色。」 |

持久化：改完设置后 `am force-stop` 再冷启动，界面仍是原设置 ——
`look-p1-black.png`（纯黑 + 深色 + 洋红自定义）、`look-persist-slide.png`
（选项卡动画=滑动）、`look-custom-persist.png`（浅色 + 自定义色）。迁移也在这台
生效：旧的 `theme_color=amber` 保留，`palette_style=TONAL_SPOT` 变「鲜明」。

连拍方法（这台没有 `screenrecord`）：设备上 `screencap` 原始 RGBA 约 110ms
一张，切 tab 前后连拍 16 张、按 md5 找中间帧，再用截图里的像素差确认它既不是
起点也不是终点。淡入那次连拍里中间帧整页亮度 52.8（起点 55.9、终点 39.5），
且位置没动；滑动中间帧里两页各占半屏。

## 真机实测（PHK110，1240×2772 / 560dpi）

底栏每次渲染打一行日志，装的是 `6727ad3c` 这个包：

```
[dock] glass shader/ultra enabled=true capability=shader 可用
[dock] glass shader/standard enabled=true capability=shader 可用
[dock] glass off/ultra enabled=false capability=shader 可用
```

所以这台机器走的是 **shader**，不是 fallback；「标准」与「极致」分别落在
prism 的两个渲染分支上（standard 把 haze 换成普通 blur、去掉折射/色散）。

三档对比（同一页、同一内容、只切液态玻璃）：`docs/screenshots/cmp-glass-tiers.png`

| 档位 | 实测观感 | 依据 |
|---|---|---|
| 无 | 完全不透光，底下的列表被整条挡住 | `GlassMode.off` → 纯色浮层 |
| 标准 | 透光，背景轻度模糊，外圈一圈很亮的高光 | `quality=standard` |
| 极致 | 背景被明显扭曲/拖影，边缘有色散彩边 | `quality=ultra` |

与 FlClash 并排：`docs/screenshots/cmp-glass-vs-ref.png`。

按下态（按住首页）会抬升成一块折射玻璃，边缘出现彩色色散：
`docs/screenshots/cmp-dock-lift.png`（静止/按住两帧）。

### 动效参数（照抄，没有换）

| 动作 | 参数 |
|---|---|
| 镜头跨格滑动 | `SpringDescription.withDurationAndBounce(400ms, bounce: 0.15)` |
| 按下抬升镜头 | `withDurationAndBounce(250ms, bounce: 0)` |
| 图标/文字变色 | 不做独立时长：颜色按镜头覆盖度逐帧插值（上游 `_LensTint` 同一思路） |
| 摄像头宽度 | `lensAt(position)` 在相邻两格镜头宽度之间线性插值 |

实测截到的中间帧里，镜头正压在「分类」和「群组」之间，分类仍是主色、群组还是
次要色，说明颜色是跟着镜头走的，不是先变色再位移。

### 三处旧 bug 的回归

| 问题 | 结果 |
|---|---|
| 缩略图右半格 0.8px 溢出 | 无溢出条纹；`flutter test` 里的 widget 测试也跑过 |
| 切 tab 旧页淡出冻住 | 交叉淡入 240ms 后只剩单页，无残影 |
| 玻璃卡片透出下层按钮底色 | 预览改成整块迷你手机后不再有玻璃叠卡；底栏玻璃只压在列表上 |
| 列表最后一项被胶囊盖住 | 留白统一 `AppDock.insetOf`，「加载更多」整颗按钮露在底栏上方 |

### 仍然不像 / 没做到

1. **FlClash 实物截图里的选中块是「按下/抬起」状态的玻璃镜头**（带色散彩边），
   静止时上游也是 secondary 托盘。所以严格静止对照，我们的选中块是一块平托盘，
   而他们的参考图看起来是玻璃球；按下时我们才一致。
2. **没有搬按下拖拽换格**（上游按住左右滑动会实时挪镜头、松手吸附）。我们现在
   只在松手后跨格，按下时镜头不动。触摸语义、触觉反馈（`HapticFeedback.selectionClick`）
   也未搬。
3. **未搬 `_LensContent`**：上游抬升时会把镜头下方的图标/文字离屏重绘一层，做
   真正的透镜扭曲。我们只画了玻璃镜头本体，图标仍是普通绘制，按下的扭曲感弱一档。
4. **未搬 hover/光标高亮/果冻挤压**（iPadOS 那套），手机上基本看不到，但严格说缺。
5. **未读角标是自加**，位置按单元格右上角放，FlClash 没有这个元素。
6. 三档里的「标准」边缘高光比 FlClash 实物更亮：同一份 prism 代码，实物的截图是在
   白色卡片上拍的，我们叠在列表卡上，折射的底色不同。

## 第三轮：底栏「悬浮 / 固定」（feat/dockmode）

底栏布局收进 `ThemeState.dockMode`（`DockMode.floating` / `DockMode.docked`，
持久化键 `dock_mode`），由根节点的 `DockModeScope` 下发，`AppDock.insetOf`
据此算留白；页面不用拿控制器，外壳页也没改。

| 档 | 几何 |
|---|---|
| 悬浮（默认） | 左右 21dp 浮边、离底 `max(21, 安全区)`、胶囊圆角、带栏阴影 |
| 固定 | 左右 0 = 通栏、离底 0 = 贴底，栏身把底部安全区包进来（图标文字仍在 62dp 内容高度里），方角、不带阴影、顶上一条 1dp `outlineVariant` 分隔 |

两档共用同一套镜头、弹簧、拖拽与玻璃参数（`_DockSurface` 只换圆角、阴影和
一条描边），所以按住拖拽换格、抬升镜头的观感不变。`AppDock.insetOf` 在固定档
返回 `栏高 + 安全区 + 16`，列表滚到底不会被底栏压住；底栏下方也不会露一条背景
（栏身本身盖住安全区）。
