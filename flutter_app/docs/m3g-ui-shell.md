# M3g：底栏 / 设置 / 外观 / 关于重做（对齐 FlClash）

范围：`shell_page.dart`、`design/components/app_dock.dart`、
`settings_page.dart`、`settings_sections.dart`、`notification_section.dart` +
`notification_settings_page.dart`、`theme_demo_page.dart`（升级为
`appearance_page.dart`）、`about_page.dart`。只改呈现，登录、下载、更新、
通知、迁移、退出等业务逻辑未改。

最终实现以 `feat/m3-pages` 上的版本为准；`feat/ui-shell` 的独立实现已废弃，
只把其中确认更好的部分合进来（见最后一节）。

## 从 FlClash 源码搬了什么

对照仓库 `concord-net/FlClash`（`git clone --depth 1`）与 `plugins/prism_ui`
（与项目锁定的 `ace24ee` 同源）：

| 位置 | FlClash 源 | 搬了什么 |
|---|---|---|
| 底栏 | `plugins/prism_ui/lib/navigation_dock.dart`（`NavigationDock`）、`lib/pages/home.dart` 的浮动分支 | 62dp 胶囊、左右 21dp 悬浮、选中镜头跨格滑动、图标 24dp、标签一行；玻璃可用时整条栏走 Liquid Glass，否则用抬升的纯色 + 阴影 |
| 底栏动效 | 同上 | 镜头位置用 `TweenAnimationBuilder<double>` 走 `AppMotion.settle`（450ms）；图标/标签颜色、角标缩放用 `AppMotion.enter` 过渡；角标从 0 缩放到 1 |
| 页面切换 | `lib/pages/home.dart` 的 `_HomePageView` / `_FadeTabPage` | 采用 fade 思路：四页常驻，`AnimatedOpacity` 交叉淡入；`AnimatedOpacity` 必须在 `TickerMode` 外层（`TickerMode` 只包页面内容），否则切走页的淡出会冻住（本次踩过并修复） |
| 分组列表 | `lib/views/config/general.dart` 的 `generateSection`、`lib/ui/list_item.dart` 的 `DecorationListItem` + `ItemPositionProvider` | 设置/关于页改成「标题 + 一张 group 卡片」；首尾圆角、行间发丝线、按压墨迹全部由 prism 生成，不手画 |
| 设置行 | `lib/ui/list_item.dart` 的 `_buildRow`、`lib/views/config/general.dart` 的 `_appSettingToggle` | 40dp 图标井、标题 + 副标题、右侧当前值/开关/箭头；危险项 `error` 色；整行可点 |
| 设置分区 | `lib/ui/scaffold/scaffold.dart` 的分区节奏、`lib/views/config/general.dart` | 账号摘要卡 + 账号与安全 / 外观 / 通知与保活 / 存储与下载 / 关于 / 危险操作；脚注说明放分区下方 |
| 外观页 | `lib/views/theme.dart` 的 `_ColorSwatches` / `_ColorSwatch` / `_ThemeModeItem` / `_LiquidGlassItem`、`lib/views/theme_preview.dart` 的 `ThemeLivePreview` | 44dp 色板格 + 32dp 色点、选中 2.5dp 外环与对勾；主题模式/玻璃档位分段控件；顶部 236dp 实时预览（玻璃卡里放头像、开关、按钮与迷你底栏） |
| 关于页 | `lib/views/about.dart` 的 `_AboutHero` / `_Pill` / `_buildLinkItem` / `generateSection` | 96dp 图标（14 内缩）、名称、版本/构建/许可三枚胶囊、链接行 = 标题 + URL 副标题 + 打开箭头；更新 / 链接 / 社区 / 许可 / 贡献者 / 迁移 / 公告分区 |
| 危险项 | FlClash 删除类行的 error 用法 | 「危险操作」独立分区，清空缓存与退出登录都用红色图标/标题/箭头 |

## 底栏切换动画（具体做法）

1. **镜头滑动**：`_DockBar` 用 `LayoutBuilder` 算格子宽，`TweenAnimationBuilder`
   把镜头从上一格插值到新格，450ms `AppMotion.settle`
   （`SpringCurve(dropletSpring, 0.45s)`）；镜头本身是胶囊。
2. **材质分层**：`LiquidGlassScope` 开启时整条栏 `prism.LiquidGlass`
   （`LiquidGlassStyle.regular`，`AppRadii.pill` + `AppElevation.level2`）；
   关闭时是 `SurfaceLevel.floating` 的纯色胶囊 + 阴影。
3. **颜色**：图标与标签用 `ColorTween` 在 `primary` / `onSurfaceVariant`
   之间过渡（240ms）；选中标签 `caption2` emphasized。
4. **页面**：四页常驻 `Stack`；切换时 `AnimatedOpacity` 240ms 交叉淡入，
   离屏页 `IgnorePointer` + `ExcludeFocus` + `ExcludeSemantics` + `TickerMode`。
5. **未读**：`我的` 的 `UnreadBadge` 由 0→1 缩放出现；位置在图标右上角。

## 它没有、但我们需要

- **真实应用图标**：关于页头图用打包的 `assets/app_icon.webp`
  （FlClash 用自身 logo，本项目原来没有 Flutter 侧图标资源）。
- **账号摘要卡**：设置页顶部头像/昵称/邮箱，整卡点进资料编辑页。
- **动态取色 + 9 种色板 + 2021/2025 规范**：接 `libmonet` 与本项目已有的
  `ThemeState`，保留旧版键名迁移；FlClash 用自己的 `ColorStyle`。
- **玻璃降级说明**：直接显示 `glassMode` 与能力探测结果，明确低端机自动
  降级为半透明纯色。
- **更新链路**：FlClash 只提示更新；这里复用 `VersionSection`，仍走下载中心、
  ABI 选包与 sha256 校验；关于页把服务端版本作为初值，进页即可看到有没有新版。
- **迁移状态、GPL 声明、公告、社区配置、服务端贡献者**：FlClash 没有这些数据。

## 参数差异（有意）

| 项 | FlClash | 这里 | 原因 |
|---|---|---|---|
| 底栏实现 | 自带 `NavigationDock` + `AppGlyphs` | 仿其几何与交互（62/21/镜头弹簧），图标用 `CupertinoIcons` | 项目没有 FlClash 的 Glyph 图标集，不引第二套图标资源 |
| 镜头形变 | 有 jelly / 拉伸 / 磁吸 | 只做位置弹簧 + 胶囊 | 不引额外动画库；`AppMotion` 已够 |
| 图标选中 | `AnimatedGlyph` 描边→填充插值 | 单图标 + 颜色过渡 | Cupertino 字体没有可插值描边，避免伪造 |
| 页面切换 | PageView 滑动或快照淡入 | 常驻页面透明度交叉 | 不丢滚动位置与已加载状态 |
| 外观预览 | `MiniScreen`（真实首页缩略） | 玻璃卡 + 迷你控件 + 迷你底栏 | 不复制首页的 provider 依赖，预览仍覆盖主色/容器色/玻璃/底栏 |

## 最终合并说明

`feat/ui-shell` 从同一基线也做了一版。对比后保留 `feat/m3-pages` 的版本：

- `AppDock` 的「镜头跨格滑动 + 整条栏玻璃」比另一版的「每格胶囊各自展开」
  更接近 FlClash 的 `NavigationDock`，也是本次底栏要求的核心。
- 页面切换用常驻页 + `AnimatedOpacity`，同样保留 State，但没有额外
  `Offstage` 清理定时器；另一版在 `TickerMode` 与透明度顺序上踩过冻帧问题。
- 设置页用 `SectionTitle` / `SettingsGroup`，与本项目详情页、个人页的标题
  层级一致；通知保活单独一页，避免设置页里塞三个系统跳转按钮。
- 外观预览放在 `GlassSurface` 里，能同时预览玻璃档位与迷你底栏。

从另一版挑过来的优点：

- 关于页改用真实应用图标（`assets/app_icon.webp`）。
- 设置页账号卡点击进 `EditProfilePage`（原实现是 `maybePop`，会直接退出设置）。
- 自定义种子色用当前 `customColor` 填充，并加画笔徽标，和预设圆片区分。
- 关于页链接副标题限制一行，长 GitHub URL 不再撑高两行。
- 关于页的更新卡用服务端已取到的版本作初值。
- 外观页的交互测试 `test/theme/appearance_page_test.dart` 与本文件。

## 验证

- CI run **120**（commit `ca81c5f`）：`flutter analyze` 无 error/warning，
  `flutter test` 全部通过（含 `test/theme/appearance_page_test.dart`），
  arm64-only debug / release APK 均构建并上传。
- 真机：OnePlus PHK110 / Android 16，1240×2772，density 560；
  安装 run 120 的 release 包，覆盖升级后登录态由原 token 恢复。
- 截图（`docs/screenshots/`）：
  - `ui-navbar-light.png` / `ui-navbar-dark.png`：首页 + 悬浮底栏
  - `ui-settings-light.png` / `ui-settings-dark.png`：设置首屏
  - `ui-theme-light.png` / `ui-theme-dark.png`：外观页（预览、模式、种子色）
  - `ui-about-light.png` / `ui-about-dark.png`：关于页首屏（图标、版本、更新、
    项目链接）
  - `ui-theme-seed-teal.png`：外观页把种子色从琥珀改成海洋青后，预览与整页
    立即变青
  - `ui-settings-seed-teal.png`：同一时刻的设置页，证明不是只改了外观页
- 截图里的「深色」由外观页的分段控件切换；「海洋青」由种子色网格点选，
  都是真实交互，不是改代码后重新构建的摆拍。
