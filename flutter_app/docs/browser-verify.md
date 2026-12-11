# 内置浏览器重构 · 真机验证（主线 cdcc00d）

- 构建：GitHub Actions run `47991948724`（#168，`cdcc00d`）的
  `fengling-flutter-release`（release-only arm64）。
- 本地包 sha256 `3d708d917df03127cfafc933a359642d830bc555decf739342964c775d90674f`，
  安装后设备 `base.apk` 的 sha256 与之一致。
- 设备：一加 PHK110（ColorOS 16），1240×2772，游客态；`1.1.29` / 构建 167。

## 测试方式

- 下载/外链两项需要网页里可控的链接：起了一个本地页
  `127.0.0.1:8080`（短页、长页、`.apk` 直链、`mqqapi://` 链接），
  用临时 `iptables -t nat -I OUTPUT -p tcp --dport 80 -j REDIRECT --to-ports 8080`
  把首页 banner 的 `http://aceyun.cn/shop/Aevum` 指到本地页。测完已删除该规则。
- 断网项：按要求**没有**再动整机网络，改用
  `iptables -I OUTPUT -m owner --uid-owner 10629 -j REJECT`（只阻断 App），
  测完已删除；`iptables -S` 已确认没有残留。
- 更早（13:29–13:32）曾开启过一次飞行模式，13:32 已关闭并确认恢复
  （`airplane_mode_on=0`，默认网络已连、ping 通）。之后再未使用。
- 其余走真实入口：首页 banner、详情页网盘链接、关于页源码仓库。
- 未改动系统开关，未改代码。

## 七项结论

### 1. 返回语义 ✅

- 首页滚动到 banner 被截断的位置 → 点 banner 进浏览器 → 页内先点了 ① 到 `/a`
  （有 WebView 历史）→ **按系统返回键**：浏览器直接关闭，回到首页，滚动位置与进入前一致
  （`browser-verify-home-back.png`，可与测试前的同一位置对照）。
- 详情页（Aevum_Plugin）滚到「下载」区 → 点「下载链接」进浏览器 → 点左上角 **×**：
  回到详情页，滚动位置不变（`browser-verify-detail-back.png`）。
- 结论：返回键/× 都只关浏览器，不再先退网页；来源页不重建、不丢滚动。

### 2. 网页后退 ✅

- 在浏览器里先点 ①（到 `/a`），再点「返回主验证页」（第二次导航），
  然后按底部工具栏「后退」：回到 `/a`，**浏览器仍是打开状态**，底部工具栏的前进也变可用
  （`browser-verify-inpage-back.png`）。
- 结论：网页历史后退只由工具栏触发，返回键不会抢历史。

### 3. 底部工具栏 ✅

- 长页面：出现了工具栏，且 WebView 区域收缩让位，工具栏不压在内容上
  （`browser-verify-toolbar-long.png`；GitHub 仓库页同样表现）。
- 短页面（蓝奏分享文件夹页、UC 网盘文件页）：**没有**工具栏
  （`browser-verify-toolbar-short.png`）。
- 结论：按需出现，出现时不遮挡内容。

### 4. 地址栏 ✅

- `http://www.example.com/x` 页：地址栏只显示 `example.com`（去掉 `www.`，
  http 显示警示三角）（`browser-verify-address-www.png`）。
- 点开后面板显示完整 URL `http://www.example.com/x`，可选中；
  点「复制链接」变为「已复制」（`browser-verify-address-expanded.png`）。
- 说明：很长的域名（如 `aevum.lanzoub.com`）在胶囊里会以省略号截断，点开可看全，属设计。

### 5. 下载识别 ✅

- 页面里的真实直链
  `https://fengling.cn-nb2.rains3.com/apk/fengling_20261205_202051.apk`：
  弹出「下载安装包？」确认框，URL 完整显示（`browser-verify-download-confirm.png`）。
- 点「下载」→「已加入下载中心」→ 自动进入下载中心，文件 `已完成`，
  有「安装 / 删除」（`browser-verify-download-center.png`）。10.9 MB 实际下载完成。
- 说明：仍只按 URL 后缀识别（`docs/browser-rework.md` 已列的限制），
  看不到 `Content-Disposition`。

### 6. 断网错误页 + 重试 ✅

- 仅阻断 App 的 UID 后，从关于页点「源码仓库」：浏览器打开 `github.com`，
  显示 `ErrorState`「加载失败 · 打不开这个页面（-6）」+「重试」，
  地址栏与关闭/刷新仍在、工具栏隐藏（`browser-verify-offline-error.png`）。
- 恢复网络后点「重试」：GitHub 仓库页加载成功（`browser-verify-offline-retry.png`）。
- 小瑕疵：重试刚开始的一瞬间会先露出 WebView 自己的 `网页无法打开 net::ERR_CONNECTION_REFUSED`
  原生错误页，然后才加载/回到外壳状态（见问题 1）。

### 7. 外链 scheme ✅

- 页面里的 `mqqapi://card/show_pslcard?...`：弹出「打开 QQ？」确认框，
  显示完整链接，取消后停在原页（`browser-verify-scheme-confirm.png`）。
- 真实入口同样命中：UC 网盘页自动跳 `uclink://...`，内置浏览器弹出「打开 UC 浏览器？」
  确认框（`browser-verify-scheme-uclink.png`）。
- 结论：非 http(s) 链接不交给 WebView，按 `classifyLink` 确认后交系统。

## 问题清单

1. **重试瞬间露出 WebView 原生错误页**（低）：`_reload()` 里
   `BrowserChrome.restarted()` 清掉 `error` 后，WebView 会先画自己的错误页，
   直到 `onWebResourceError/onHttpError` 回来才换成 `ErrorState`。短暂白底英文错误页，观感突兀。
2. **长域名截断**（低，设计如此）：地址栏胶囊 `maxLines:1 + ellipsis`，
   `aevum.lanzoub.c…` 这类域名看不全；点开面板可看全，未见功能问题。
3. **UC 网盘页在内置浏览器里不可用**（站点行为，非本批问题）：页面加载后立刻自动跳
   `uclink://`，确认框正常，但取消后停在网盘页；这是 UC 站点强制唤起 App，旧版同样如此。
4. **未覆盖**：通知入口、关于页「项目主页」（link3.cc 在 WebView 里返回
   “Sorry, something is wrong”）、以及需要登录的页面；下载只验证了 APK，zip/其它后缀仅单测覆盖。
