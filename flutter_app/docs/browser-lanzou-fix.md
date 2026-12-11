# 内置浏览器 · 蓝奏云链路修复（feat/browser-lanzou）

- 构建：GitHub Actions run `48693853703`（`feat/browser-lanzou`）的
  `fengling-flutter-release`，本地包 sha256 `4dd03a90…a7b5dbed`，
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
| 顶栏「用系统浏览器打开」 | 图标在顶栏第三个；点开是确认框（域名 + 复制链接 / 打开 / 取消） | `/tmp/opencode/n1-entry.png`、`/tmp/opencode/n2-extdialog.png` |

## 这一轮按顺序试过的（每步只改一处）

| # | 尝试 | 结果 |
| --- | --- | --- |
| 1 | UA 去掉 WebView 独有的 `Build/…`（`browserUserAgentOf`），对齐手机 Chrome | ❌ 文件列表仍不出来 |
| 2 | 原生 `CookieManager.setAcceptCookie(true)` + `setAcceptThirdPartyCookies(webView, true)` | ❌ 无变化 |
| 3 | `X-Requested-With` / 同源 `Referer` | 不需要补：jQuery 1.2.6 的 `$.ajax` 本来就会带 `X-Requested-With`，Referer 由 WebView 自动带；没有加通用劫持 |
| 4 | `window.open` / `target=_blank`：原生 `setSupportMultipleWindows(false)`，新窗口落回当前 WebView | ❌ 无变化（页面本身也没走 window.open） |
| 5 | 顶栏加「用系统浏览器打开」出口 | ✅ 保留（见下） |

另外排除了两个猜测：

- **定时器**：注入 `setTimeout(...,120)` 后 2 秒读回 `window.__flT=1`，WebView 的定时器是正常跑的，
  不是「jQuery 的 `setTimeout(13)` 回调被冻住」。
- **布局/渲染**：`dom=[157,621,607,11513]`（正文 157 字、文档高度 = 视口高度、HTML 1.1 万字节），
  页面是画出来了的，只是文件列表那一段始终是站点自己的「努力加载中…」。

## 仍未解决（站点在 WebView 内拒绝）

蓝奏云**文件夹里的文件列表**是页面自己的 jQuery 1.2.6 XHR
（`POST /filemoreajax.php`）拉的。同一条请求：

- Chrome（同机同网）能拿到 `zt:1` 并渲染文件列表；
- 内置 WebView 里第一次请求**一直不返回**，手动重放同一条请求返回
  `{"zt":4,"info":"请刷新，重试0"}`（token 已被消费/过期），
  重放时的 `success` 回调也没有被执行（加载条一直是「努力加载中」）。

上面的 1–4 全部无效，且定时器正常，说明不是 UA / cookie / 请求头 / window.open / 定时器，
而是站点对 WebView 客户端的响应行为。App 侧能做的都做了，所以保留第 5 步的出口。

## 出口：用系统浏览器打开

顶栏第三个图标（方块 + 箭头）就是「用系统浏览器打开」：弹出确认框（显示域名，
可「复制链接」），点「打开」交给系统浏览器，同一链接在 Chrome 里文件列表正常。

- 按钮：`/tmp/opencode/n1-entry.png`
- 确认框：`/tmp/opencode/n2-extdialog.png`
- Chrome 里同一页的文件列表：`/tmp/opencode/w01-chrome.png`

影响：能进蓝奏云的文件夹页、能一层层返回、能下载「下载此页」；
但**点进含文件的子文件夹时列表可能一直空着**，这时用顶栏的「用系统浏览器打开」
或地址栏面板里的「系统浏览器」。
