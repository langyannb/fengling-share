# M3-H：首页 / 分类页商店式重做

范围：`home_page.dart`、`explore_page.dart` 两个页面的视觉与交互重做，外加
`browse/catalog.dart`（纯选数函数）、`browse/search_history.dart`、
`browse/widgets/app_card.dart`（列表卡换成商店式）。不动外壳、设置、外观、群组，
不改 `design/tokens.dart`，不改后端，不伪造服务端没有的字段。

## 结构

### 首页（`HomePage`）

只留三块：分段 tab、banner、列表。分类不在首页出现（底栏已有「分类」tab，
首页再摆一排图标既重复又占掉一屏最贵的位置）；精选/新游不单开横排栏，改成
tab 的另外两个视图。

| 区块 | 做法 | 数据 |
|---|---|---|
| 分段 tab | `prism.SegmentedControl`（全部 / 精选 / 新游，整宽、36dp）。切换只换下方列表：`AnimatedSwitcher` 淡入 + 2% 上浮（`AppMotion.enter` / `AppMotion.fade`），换 tab 重置分页 | — |
| 搜索入口 | 整条可点的胶囊，点了**进独立搜索页**（`SearchPage`），不再借道「分类」tab | — |
| 轮播 | 全宽卡片 190dp、18dp 圆角、四段渐变遮罩（顶部 20% 压暗、底部 70% 压暗）、细长条指示器压在卡片右下（18×3，当前条伸长），5s 自动播放，拖动/页面不在前台暂停 | `banners` |
| 列表 | 商店式列表卡（见下），标题随 tab（全部软件 / 精选 / 新上架）+ 客户端分页「加载更多」 | `apps` |
| 下拉刷新 | `CupertinoSliverRefreshControl` + `BouncingScrollPhysics` | — |

留白节奏：区块之间 24/32（`AppSpacing.section` = 24、`AppSpacing.xl` = 32），
标题与内容 12（`SectionTitle` 自带）。首屏入场走一次 `StaggerList`（tab → 搜索 →
轮播 → 列表，间隔 40ms），换 tab 与下拉刷新都不重播。

### 搜索页（`SearchPage`，从首页胶囊进入）

- 自己的输入框（`autofocus`，进来就聚焦）、返回、清除按钮在 bar 上。
- 没有关键词：最近搜索（本机 10 条、可清空）+ 引导空态。
- 有关键词：`apps?keyword=` 全局搜索（`category_id` 0），`CrossFadeAsync` 骨架 →
  结果列表，行点进详情（`heroScope: 'search'`）；空结果显示 `NullStatus` + 分类建议词。
- 分类页自己的搜索保留（它按分类过滤，是另一种进入方式）。

列表卡（`StoreAppRow`，首页与分类/搜索共用）：

```
[ 58dp 图标 18dp 圆角 + 轻阴影 ]  名称（15 semibold）      [ 获取 ]
                                  v1.2.0 · 1.2万次下载（12 弱化）
                                  [分类色点 + 分类名] [新]
```

卡片之间 12dp（`AppSpacing.card`），玻璃卡在滚动时经 `ScrollGlassWatcher` 退回纯色。

行尾按钮看列表数据里有没有 `apk_url`（`download/app_download_action.dart` 的
`directApkUrl`）：没有就是「获取」（主色实心，整行唯一的色彩落点），点一下等同于点
整卡 → 进详情页，由详情页的网盘/下载链接处理；有 `.apk` 直链才显示「安装」并直接
`DownloadController.enqueue`，入队后原位显示两秒灰色的「已加入」。
服务端现在不返回 `apk_url`（95 个 app 全是网盘分享），所以线上看到的是「获取」；
后端补字段后自动变回「安装」。
按钮有自己的手势识别器，点它不会顺带打开详情页。整卡点击（外层 `PressScale`）不变。
行内不做下载进度与「已装」：`DownloadTask` 没有 appId/packageName，映射不可靠。

### 分类页（`ExplorePage`）

- 左右分栏：左栏是常驻的顶级分类竖排（`ListView`，可滚动；「全部」钉在最下面，
  不跟内容滚走），右栏是选中分类的内容。搜索框横跨顶部。
- 右栏「全部」（`_top == 0`）：标题「全部软件 · N 个」+ 全部软件列表。
- 右栏某个分类：分类图标/名称/数量 + 子分类胶囊（「全部」+ 子分类）+ 软件列表。
  左栏常驻，所以不再需要「全部分类」返回按钮；外壳的返回键仍按 `_top != 0`
  退到「全部」（`hasCategoryLevel` / `backToTopCategories`，行为没变）。
- 点左栏分类会清掉搜索词：否则右栏还是旧关键词的结果。
- 关键词：全局搜索（`category_id` 置 0），结果列表带「「kw」的结果 · N 个」。
- 层级/搜索切换：`AnimatedSwitcher`（只保留新内容的 layoutBuilder）+ 淡入/2% 上浮，
  列表本身走 `CrossFadeAsync`（骨架 → 数据），没有整页重建，也没有硬切。
- 搜索历史：`browse_search_history`（本机 `SharedPreferences`），最近 10 条、新的在
  前、忽略大小写去重、可一键清空；只在搜索框聚焦且没有关键词时出现。
- 空结果：`NullStatus` + 「按分类找找」建议词（真实顶级分类名，点了直接搜）+
  「清空搜索」。
- 热门搜索：服务端没有接口，跳过（不编造）。
- 下拉刷新：Cupertino 同上，刷新分类与当前查询。

## 动的部分（只用 transform/opacity）

- `StaggerList`：首屏 4 块（tab → 搜索 → 轮播 → 列表）40ms 间隔、14dp 上浮 + 淡入；
  只在进页面时播一次，换 tab / 下拉刷新不重播。
- `AnimatedSwitcher`（首页 tab 内容、分类页层级）：淡入 + 2% 位移，旧内容立刻让位。
- `FadeInImageBox`：图标 200ms 淡入，占位不模糊。
- `CrossFadeAsync`（异步列表）：骨架 → 数据交叉淡入，没有整页重建。
- 轮播指示器 `AnimatedContainer` 只改宽高与颜色（3dp 高，宽度动画），不触发布局重建。
- 滚动中玻璃只降参数、不换面（`GlassModeScope`，未改）。

## 参照了哪些商店的什么

- **FlClash 参照图**（`docs/refs/flclash/`）：分组标题小而弱化、大圆角大内边距卡片、
  行内 44–56dp 缩略图、卡片之间 16–24dp 的留白节奏 → 首页的区块间距（24dp）、
  分类卡/列表卡的圆角与图标尺寸、标题字号层级。
- **Google Play**：列表行左侧图标 + 中间名称/元信息 + 右侧圆形容器箭头；
  横向「推荐」栏与主列表并存。
- **应用宝**：顶部搜索胶囊常驻 + 分段 tab；分类页是左侧竖排分类栏、右侧内容
  （「全部」钉在左栏底部）；首页 banner 下按区块排列表行。
- **酷安**：应用名 + 版本/下载数的两级信息密度，分类标签用中性底 + 色点。

## 数据映射（不伪造）

| 展示 | 来源 |
|---|---|
| 精选栏 | `is_featured == 1` |
| 「新」标 | `is_new == 1` |
| 分类图标/色 | `categories.icon` / `categories.color` |
| 分类软件数 | `apps` 里 `category_id` 按树汇总 |
| 版本/下载数 | `version` / `download_count` |

`is_top` 没有合适的展示位（置顶排序已由服务端 `sort_order` 决定），暂不使用；
没有热度字段，所以不做「热门」。

## 测试

```
flutter test test/browse
```

- `test/browse/catalog_test.dart`：精选筛选与上限、分类计数（含子分类/null/未知 id）、
  顶级/子级切换、查询分类优先级、建议词、下载数缩写、元信息行、分类色解析。
- `test/browse/search_history_test.dart`：空历史、写入顺序、忽略大小写去重、10 条上限、
  空白不写盘、清空。
- `test/browse/paging_test.dart`：逐页合并顺序一致、不重复、不遗漏（已有）。

## 还不够好的地方

1. **首页不再有自己的标题区**：应用名只由外壳的 `PageBar` 提供（之前首页标题区
   又写了一次「风铃分享」，两行重复）。主线曾反过来做（隐藏首页栏标题、保留标题区，
   `PageBar.height = 0`），已按「删 masthead、保留栏标题」定案，`PageBar.height`
   随之撤掉。
2. 分类页的层级切换不再有整页淡入：左栏常驻、右栏列表走 `CrossFadeAsync`，
   分类标题随右栏一起出现/消失。
3. 精选/新游的列表与「全部」会出现同一批软件（商店常态）；分页只按当前 tab 的
   过滤结果做，没有后端分组参数。
4. 首页搜索入口已经是独立搜索页（`SearchPage`，进来就聚焦）；分类页的搜索框不再
   承担首页入口。
5. 分类页左栏不显示每个分类的软件数（`categoryAppCounts` 目前只有测试在用）：
   汇总依赖已拉取的全量 `apps`，服务端加分页参数后这个汇总要么改成后端 count
   字段，要么单独请求一次。
6. 首页不再有横向精选栏（精选是 tab 视图），`StoreAppTile` 目前没有调用者。

## 真机截图（华为 SEA-AL00 / 1.1.29+167）

### 改版后（`570d286` 的 release 包，2026-12-09）

| 画面 | 文件 |
|---|---|
| 首页首屏（tab + 搜索 + banner + 列表，无分类墙；行尾「获取」） | `screenshots/store-home-v2-dark.png` |
| 独立搜索页（输入框 + 最近搜索 + 空态） | `screenshots/store-search-dark.png` |
| 精选 tab 视图（tab 切换后的另一屏） | `screenshots/store-featured-dark.png` |
| 浅色对比（同一首屏） | `screenshots/store-home-v2.png` |

### 改版前（2026-12-08，旧结构：tab + 分类墙 + 精选横排）

| | 浅色 | 深色 |
|---|---|---|
| 首页 | `screenshots/store-home.png` | `screenshots/store-home-dark.png` |
| 分类页 | `screenshots/store-explore.png` | `screenshots/store-explore-dark.png` |

- 分类页：左栏分类常驻（选中「公益免费」，「全部」钉在最底部），右栏是标题 + 子分类胶囊 + 列表。
- 列表行右侧按钮：这台站点的软件几乎都是网盘分享（抽查 14 个 app 的 `pan_links`，
  0 个是 `.apk` 直链），所以线上显示的是「获取」，点一下进详情页；后端补 `apk_url`
  后变回「安装」并直接入队。
