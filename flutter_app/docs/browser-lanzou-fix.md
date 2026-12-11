# 内置浏览器 · 蓝奏云链路修复（feat/browser-lanzou）

- 构建：GitHub Actions run `48688798889`（`feat/browser-lanzou`）的
  `fengling-flutter-release`，本地包 sha256 `16de0838…b645e6`，
  装机后设备 `base.apk` 的 sha256 与之一致（测完再核对一次，未被商店/其它会话换包）。
- 设备：华为 SEA-AL00（Android 10，1080×2340@480），登录态 `test`。
- 复现入口：首页 → `Aevum_Plugin【公益卡密】` → 获取 → 详情页「下载链接」
  → `https://aevum.lanzoub.com/s/Aevum-SER`。

## 根因

1. **白屏**：`webview_flutter` 的 WebView 在 `initState` 里就开始 `loadRequest`，
   此时平台视图还没量出尺寸；插件又固定 `loadWithOverviewMode=true` +
   `useWideViewPort=false`。WebView 在 0 尺寸下布局，`html/body` 的百分比高度
   解析成 0 —— DOM 有内容（`innerHTML` 上万字节），画出来整页空白，刷新也还是
   同一套塌陷布局。旧 Kotlin 版 `WebViewScreen` 踩过同一个坑。
   修：首帧之后（平台视图已进树、有尺寸）再加载；原生侧补
   `loadWithOverviewMode=false` + `useWideViewPort=true`。
2. **返回一次没反应 / 两次才退**：入口 `…/s/Aevum-SER` 会 302 到别的域名，
   那条重定向留在 WebView 历史里；第一次返回退到它，它又立刻转回来。
   修：入口文档画完后原生 `clearHistory()`；返回只按 `canGoBack()` / `goBack()`，
   一次退一层，到底才关浏览器。
3. **再进白屏 / 抢加载**：上一页的 WebView 还在跑重定向，新页面又建一个。
   修：`dispose` 时原生 `stopLoading()`；每次进入仍是全新 WebView（不残留历史）。
4. **下载没反应**：蓝奏云的下载按钮是 JS 触发的（`window.open` / 隐藏 iframe），
   Flutter 的 `onNavigationRequest` 只看主文档导航，看不到。
   修：原生 `DownloadListener`（`WebViewBridge.kt`）接住，带 Cookie / Referer / UA
   入下载中心并直接打开下载中心。

## 本次改法（按用户要求「就用 webview_flutter 原生的，不要限制这限制那」）

- 删掉：25s 加载看门狗、空白页探针、`retrying/timedOut/loadFailed` 状态机、
  HEAD 探类型、URL 意图预判、滚动探测 JS。
- 保留：`NavigationDelegate` 的 `onPageStarted / onPageFinished / onProgress /
  onWebResourceError` 为准；http(s) 一律 `navigate`；只有非 http(s) 才拦下来问一句。
- `web_page.dart`：**1122 → 731 行**（`release/m3-all` 基线 920 行，净减 189 行）。

## 真机结果

| 场景 | 结果 | 截图 |
| --- | --- | --- |
| 修复前：点「下载链接」进蓝奏云 | 停在「努力加载中…」十几秒不动（旧包 167） | `/tmp/opencode/lz-06-lanzou-before.png`、`/tmp/opencode/lz-07-before-stuck.png` |
| 修复后：同一入口 | 文件夹页正常渲染（`Aevum_Plugin` + 一键转存） | `/tmp/opencode/k1-enter.png` |
| 连续进入 3 次 | 3 次都正常渲染 | `k1-enter.png`、`k2-enter.png`、`k3-enter.png` |
| 每次按一次返回 | 3 次都直接退回详情页（不是白屏、不是两次才退） | `k1-back.png`、`k2-back.png`、`k3-back.png` |
| 页内一层层退 | `/b00oe0epla` → `/b00oe0ep2b` → 入口 → 退出，一次一层 | `b1.png`、`b2.png`、`b3.png` |
| 点下载 | 「已加入下载中心」，下载中心出现条目（DownloadManager `SUCCESS`，10.9 KB） | `/tmp/opencode/k4-center.png` |

## 仍未解决（站点侧，非 App 可修）

蓝奏云**文件夹里的文件列表**是页面自己的 jQuery 1.2.6 XHR
（`POST /filemoreajax.php`）拉的。同一条请求：

- Chrome（同机同网）能拿到 `zt:1` 并渲染文件列表；
- 内置 WebView 里第一次请求**一直不返回**（页面停在站点自己的「努力加载中…」），
  手动重放同一条请求返回 `{"zt":4,"info":"请刷新，重试0"}`（token 已被消费/过期）。

用日志验证过：`attach id=1 ok`（原生设置已生效）、`dom=[157,621,607,11513]`
（DOM 有内容、视口高度正常，不是布局塌陷）。换 UA（去掉 `Build/`）与去掉所有
自定义 WebView 设置都不改变该行为，因此不是 App 的设置问题。
站点自己给了「请刷新，重试0」，但刷新重放仍拿不到 `zt:1`。

影响：能进蓝奏云的文件夹页、能一层层返回、能下载「下载此页」；
但**点进含文件的子文件夹时列表可能一直空着**，需要在 Chrome 里打开同一链接下载。
