# M3-H：首页 / 分类页商店式重做

范围：`home_page.dart`、`explore_page.dart` 两个页面的视觉与交互重做，外加
`browse/catalog.dart`（纯选数函数）、`browse/search_history.dart`、
`browse/widgets/app_card.dart`（列表卡换成商店式）。不动外壳、设置、外观、群组，
不改 `design/tokens.dart`，不改后端，不伪造服务端没有的字段。

## 结构

### 首页（`HomePage`，仍是 `onOpenCategory: ValueChanged<int>`）

| 区块 | 做法 | 数据 |
|---|---|---|
| 标题区 | 应用图标 + 应用名（title2）+ 一行真实统计「已收录 N 个软件 · M 个分类」 | `apps` / `primary categories` |
| 搜索入口 | 整条可点的胶囊，点了切到「分类」tab（搜索栏在那里），首页不重复一套搜索 | — |
| 轮播 | 全宽卡片 190dp、18dp 圆角、四段渐变遮罩（顶部 20% 压暗、底部 70% 压暗）、细长条指示器压在卡片右下（18×3，当前条伸长），5s 自动播放，拖动/页面不在前台暂停 | `banners` |
| 分类快捷入口 | 横向滑动图标卡：48dp 图标（分类图 + 分类色 14% 底），下置两行名称；13 个分类滑动不挤 | `categories`（`color` / `icon`） |
| 精选 | 横向卡片栏，只取 `is_featured == 1`，最多 8 个 | `apps` |
| 全部软件 | 商店式列表卡（见下），首屏 `StaggerList` 渐进出现，客户端分页「加载更多」 | `apps` |
| 下拉刷新 | `CupertinoSliverRefreshControl` + `BouncingScrollPhysics` | — |

列表卡（`StoreAppRow`，首页与分类/搜索共用）：

```
[ 58dp 图标 18dp 圆角 + 轻阴影 ]  名称（15 semibold）
                                  v1.2.0 · 1.2万次下载（12 弱化）
                                  [分类色点 + 分类名] [新]
                                                         (32dp 圆形底 + 箭头)
```

卡片之间 12dp（`AppSpacing.card`），玻璃卡在滚动时经 `ScrollGlassWatcher` 退回纯色。

### 分类页（`ExplorePage`）

- 搜索框固定在顶部；结果区共用同一个 `ScrollController`。
- 层级 A（未选分类、无关键词）：2 列分类网格卡（图标 + 名称 + 「N 个软件」）。
  数量由已取回的全量列表按 `category_id` 汇总（父分类包含子分类），没有 count
  字段就不编，数据没回来时留空行不显示 0。
- 层级 B（选中顶级分类）：`全部分类` 返回按钮 + 分类图标/名称/数量 + 子分类胶囊
  （「全部」+ 子分类）+ 软件列表。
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

- `StaggerList`：首屏最多 10 条，每条 40ms 间隔、14dp 上浮 + 淡入。
- `FadeInImageBox`：图标 200ms 淡入，占位不模糊。
- `AnimatedSwitcher`（分类层级）+ `CrossFadeAsync`（异步列表）：淡入 + 2% 位移。
- 轮播指示器 `AnimatedContainer` 只改宽高与颜色（3dp 高，宽度动画），不触发布局重建。
- 滚动中玻璃降级，停手 160ms 恢复（`ScrollGlassWatcher`，未改）。

## 参照了哪些商店的什么

- **FlClash 参照图**（`docs/refs/flclash/`）：分组标题小而弱化、大圆角大内边距卡片、
  行内 44–56dp 缩略图、卡片之间 16–24dp 的留白节奏 → 首页的区块间距（24dp）、
  分类卡/列表卡的圆角与图标尺寸、标题字号层级。
- **Google Play**：列表行左侧图标 + 中间名称/元信息 + 右侧圆形容器箭头；
  横向「推荐」栏与主列表并存；分类页用网格入口而不是一排胶囊。
- **应用宝**：顶部搜索胶囊常驻、分类图标卡横排、卡片白底 + 图标阴影制造层次。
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

1. **标题区与外壳栏标题重复**：`shell_page.dart` 固定给首页传 `PageBar(title: '风铃分享')`，
   本轮不能改外壳，所以首页标题区又出现一次应用名（title2）。允许动外壳后，应该把
   首页栏标题置空，让内容承担大标题（iOS large title 的做法）。
2. 分类页的层级切换只是淡入：旧网格不参与淡出（`AnimatedSwitcher` 的 layoutBuilder
   只留新内容），因为两个层级高度差太大，交叉淡入会让滚动位置先被旧内容撑住。
   更理想是用共享元素把点中的分类图标飞到标题位置。
3. 精选栏与「全部」列表会出现同一批软件（商店常态），但分页只在「全部」里做，
   精选固定最多 8 个。
4. 首页搜索入口只是切 tab，不会自动聚焦搜索框；要聚焦得给外壳加回调。
5. 分类网格的「N 个软件」依赖首页/分类页各自已经拉的全量 `apps`；服务端加分页参数后
   这个汇总要么改成后端 count 字段，要么单独请求一次。
6. 横向精选栏固定 132dp 高，系统字体放到 2 倍以上时卡片文字会贴边。
