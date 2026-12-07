# M3 第一阶段：浏览链路

> 首页与分类/搜索页已在 `feat/ui3` 做商店式重做，结构与验收见
> [`m3h-ui3-store.md`](m3h-ui3-store.md)。本文件描述的是 M3 第一版的样子。

范围：应用外壳、首页、分类/搜索、详情、内置浏览器。不碰社交、私聊、账号、
设置、下载中心；不改 `fengling-server/`。

## 结构

| 文件 | 职责 |
|---|---|
| `lib/src/app.dart` | 根节点：色板 + `LiquidGlassScope` + `GlassModeScope` 给整棵树，home 换成 `ShellPage` |
| `lib/src/pages/shell_page.dart` | 四个 tab 的外壳；`PrismScaffold` + `NavigationBar`；群组/我的已接真实页面 |
| `lib/src/pages/home_page.dart` | 轮播（banners，顶层数组）+ 分类横排 + 软件列表 + 下拉刷新 + 分页 |
| `lib/src/pages/explore_page.dart` | 分类树（顶级 → 子分类）+ `SearchField` 关键词搜索 + 空结果态 |
| `lib/src/pages/detail_page.dart` | 截图、整合包/子包、网盘链接（link_click）、和谐反馈 |
| `lib/src/pages/web_page.dart` | `webview_flutter` 内置浏览器 + 外链确认 + 下载意图 |
| `lib/src/pages/page_bar.dart` | prism `AppBar` 补 `PreferredSizeWidget`，给 `PrismScaffold.bar` 用 |
| `lib/src/pages/placeholder_page.dart` | 未做的 tab 的占位 |
| `lib/src/browse/browse_providers.dart` | service 的 riverpod 三态：homeFeed / categories / apps / appDetail / version |
| `lib/src/browse/paging.dart` | 客户端分页（接口无分页参数） |
| `lib/src/browse/pan_type.dart` | 网盘类型 → 展示名 / 配色 |
| `lib/src/browse/widgets/*` | 骨架屏、错误态、空态、软件卡、网络图片、确认框 |

## 数据层

- `FenglingApi` 新增 `appDetail` / `linkClick` / `harmReport`；`banners` / `categories`
  / `apps` / `version` 复用 M1a 的 `list` / `object`。
- **`data` 形状**：`banners` / `categories` / `apps` 是顶层数组（`ApiClient.list`），
  `app_detail` / `link_click` / `version` 是对象（`ApiClient.object`）。`data` 为 null 的
  成功响应只有 `harm_report`，走 `ApiClient.none`。
- 三态由 `AsyncValue` 提供，页面用 `when(loading/error/data)`。`homeFeedProvider` 一次
  串行拉 banners → categories → apps，任一失败整页进错误态（不用 `Future.wait`，
  否则错误会变成 `ParallelWaitError`，拿不到 `ApiException.message`）。
- **关掉了 riverpod 3 的默认重试**（`retry: noProviderRetry`）：失败后 riverpod 会指数
  退避重试，重试期间状态是带 error 的 `AsyncLoading`，`isLoading == true`，页面就一直
  停在骨架屏、看不到错误态和「重试」按钮。这是本轮单测暴露出来的真问题，不只是测试
  的写法问题。
- 登录态还没接：`link_click` / `harm_report` 本身匿名，其余接口带不带 token 都能读。

## 分页

`apps` 接口没有 page/limit 参数，一次返回全量（`fengling-server/api.php` 的 `apps`
分支）。所以分页是客户端分页：一次揭示 20 条，滚到底点「加载更多」再揭示一页。
`shortcut: 全量数据仍会一次性进内存；服务端加分页参数后改 offset。`

## 图片

新增 `cached_network_image`：图标和截图共用 `RemoteImage`（`browse/widgets/remote_image.dart`），
一处做占位/失败/磁盘缓存，避免每页各写一份 `Image.network`。

## 内置浏览器

- `webview_flutter` 打开 link_click 返回的地址；提取码在页面顶部单列，可复制。
- `http(s)` 正常在 WebView 里走。
- 其它 scheme（`mqqapi` / `weixin` / `alipay` / `bilibili` / `uclink` / `mailto` / `tel` …）
  先弹 prism `AlertDialog` 确认，确认后用 `url_launcher`（`LaunchMode.externalApplication`）
  交给系统；没有应用可处理时给文案提示。
- 下载意图：URL 后缀是 `apk/apks/xapk/zip/rar/7z/exe/ipa/dmg/torrent` 时提示，并交给
  系统浏览器，不接下载中心。
  `shortcut: 只认 URL 后缀，没接 DownloadListener；接下载中心时改成拦真实下载请求。`
  `intent://` 未做专门解析（旧 Kotlin 版用 `Intent.parseUri`），会落到「没有应用能打开」。

## 设计系统

- 全部页面只用 `prism_ui` 组件与 token：`PrismScaffold` / `AppBar` / `NavigationBar` /
  `Card` / `ListRow` / `Chip` / `SearchField` / `AlertDialog` / `SkeletonPill` 等；
  尺寸一律 `AppSpacing` / `AppRadii`，文字 `AppTextStyle`，色位 `prism.Theme.of(context).colorScheme`。
- 玻璃只经 `GlassSurface`（M2 的 `GlassModeScope`），页面不直接碰 shader。
- 加载态：首页/列表用 `SkeletonPill` + `SkeletonText` 骨架；详情用骨架；无裸
  `CircularProgressIndicator`。
- 转场：`prism.BaseNavigator.push` → 移动端 `CardPageRoute`（弹簧 + 左滑返回）。
- 图标：prism 自带的 `Glyph` 只有 20 个字形，没有首页/分类/个人这类导航图标，
  所以 tab 图标用已在依赖里的 `cupertino_icons`（字体，不是 Material 组件）。

## 错误态 / 空态验证

两个入口，效果一样：所有浏览接口直接抛
`ApiException('调试开关 DEBUG_FORCE_ERROR 已开启：这是强制错误态')`，页面统一走错误态。

1. 「我的」→ 打开「调试：强制错误态」开关（运行期生效，改完回首页/分类即可看到）；
2. 构建时加 `--dart-define=DEBUG_FORCE_ERROR=true`，开关默认就是开的。

空态来自真实数据：搜索一个不存在的关键词；或选一个没有软件的分类。

## 测试

- `test/browse/browse_api_test.dart`：顶层数组、`app_detail` 对象（含 pan_links /
  pack_items / parent_pack，null 与空数组）、`link_click`、`apps` 的 null data、`harm_report`。
- `test/browse/browse_providers_test.dart`：`homeFeedProvider` loading → data / error、
  `appsProvider` 参数转发与同值 key 复用、`AppsQuery.toParams`、分类树分组。
- `test/browse/paging_test.dart`：逐页追加不重不漏、最后一页夹到总数、shown 越界。

## 真机验证（PHK110 / Android 16，SDK 36）

最终 CI：run `47682856559`（commit `06c2a13`）——`flutter analyze` **No issues found**，
`flutter test` **100 tests passed**（原 84 + 本批 16），debug 与 release APK 均构建成功。
release 包（`versionName 1.1.26` / `versionCode 164`）用同一套签名覆盖安装，
`pm install -r` 成功。

| 场景 | 证据 |
|---|---|
| 首页：轮播 + 分类横排 + 软件列表 + 底部四 tab | `docs/screenshots/m3-home.png` |
| 分类页：分类树一行 chips + 全部软件 | `docs/screenshots/m3-explore.png` |
| 关键词搜索 `apps?keyword=Aevum`（2 条） | `docs/screenshots/m3-search.png` |
| 搜索空结果态（`zzzz`，插画 + 文案 + 说明都可见） | `docs/screenshots/m3-empty.png` |
| 详情页：截图横滑、介绍、网盘链接（pan_type 图标） | `docs/screenshots/m3-detail.png` |
| 网盘链接 → `link_click` → 内置浏览器（lanzou 页面已加载） | `docs/screenshots/m3-webview.png` |
| 分页：`加载更多 · 还有 66 个` 点完追加下一页 | `docs/screenshots/m3-loadmore.png` |
| 强制错误态（我的 → 调试开关 → 首页） | `docs/screenshots/m3-error.png` |

操作过程还验证了：下拉刷新确实重新请求并回到顶部（刷圈本身没截到）；点网盘链接后
`apps.download_count` 从 1385 涨到 1387（`link_click` 生效）；切 tab 后列表状态保留；
详情页用系统返回键返回，转场正常（`CardPageRoute` 的左滑返回手势本批没有单独测）。

### 真机上才暴露、已修的问题

1. **prism_ui 的 `UiLocalizations` 没注册**：`SearchField` 构建时 `UiLocalizations.of`
   `!` 空指针 → 分类页整页构建失败，首页首帧也只画出两行。补 `AppUiLocalizations`
   并在 `PrismApp` 注册 `locale: zh_CN`。
2. **页面内容钻到 AppBar 下面**：在页面自己的 `build` 里读 `MediaQuery` 时还在
   `PrismScaffold` 外面，拿不到它写进 body 的 bar 高度；详情页标题和内容重叠。
   新增 `PageBody`，在 body 里读。
3. **底部导航被 SafeArea 撑高**：`PrismScaffold` 的 foot 位于 body 的 MediaQuery 内
   （top padding = bar 高度），`NavigationBar` 自带的 `SafeArea(top: true)` 又让了一次，
   导航栏变成 ~200dp 并盖住列表（截图底部大片"空白"其实是导航栏表面）。用
   `MediaQuery.removePadding(removeTop: true)` 去掉。
4. **分类页在 `_top == 0` 时子分类行把顶级分类又列一遍**。
5. **riverpod 3 默认重试**：失败后指数退避，期间状态是带 error 的 `AsyncLoading`，
   `isLoading` 仍为 true，页面永远停在骨架屏、看不到错误态。所有浏览 provider 传
   `retry: noProviderRetry`。
6. **搜索提交后键盘不收**：`onSubmitted` 里 `unfocus()`（中文输入法第一次回车只提交
   候选词，需要再按一次才触发 search action）。

## 未实现 / 未验证

- 群组已由 M3c-1 实现（群列表 + 群聊），见 `docs/m3c1-groups.md`；我的（账号、设置、关于）见 `docs/m3b-account.md`。下载中心仍未做。
- 截图不提供全屏预览与保存（旧版有），本批只做横滑列表。
- 搜索没有历史记录与联想；排序不做。
- `intent://` 链接没有解析成 Intent；非 http(s) 的确认框与下载意图拦截的代码路径
  **没有在真机上触发过**（线上链接都是 http(s)，没有 apk/zip 下载链接）。
- 提取码复制按钮：线上 `pan_links` 都没有 `password`，真机上只看到「点击打开网盘链接」，
  复制分支未验证。
- 整合包 / 子包（`pack_items` / `parent_pack`）与「反馈和谐」提交：线上没有这类数据，
  未真机验证；代码路径与解析单测覆盖。
- 下拉刷新的转圈、骨架屏都没截到图（请求太快），只有数据刷新的间接证据。
- 轮播图片比例按填充裁切，没有按原图比例适配。
