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

## 有一处故意和实物不同

FlClash 的选中胶囊是橙底白字（对比度 3.2:1）。本版 `onPrimary` 按 WCAG 算：
4.5:1 够就用白，不够就用种子色 tone 10 的深棕。所以橙色主题下选中胶囊是
**橙底深棕字**。`test/theme/color_scheme_test.dart` 的 4.5:1 闸门保持不动。

## 没做（实物有、本项目没有对应开关）

- 纯黑模式、底栏「悬浮/固定」、选项卡动画「滑动/淡入」、字体、文本缩放：
  `ThemeState` 里没有这些字段，画出来就是假控件，宁可不画。
- 「配色风格」仍是 9 个胶囊 + 色彩规范分段，不是实物那种下拉行：没有现成的
  选择器组件，加一个底部菜单属于新交互，留给下一批。
- 关于页：本批没动（参照集里没有关于页的实物截图）。
