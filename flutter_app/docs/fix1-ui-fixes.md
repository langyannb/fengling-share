# UI 取证修复（feat/fix1）

真机：一加 PHK110（1240×2772，density 2.8125），release 包（同签名，可覆盖升级）。
APK sha256：`cb6ded902768080863c83cef698aa61d57c385cca8abeb856cdd5cb0338044b9`
CI：run `47986553716`（HEAD `e252ecd`；`flutter analyze` error=0 / warning=0，`flutter test` 407 通过，debug + release APK 均成功）。

截图放在 `flutter_app/docs/screenshots/fix1-*.png`，`-before` 是取证阶段的原始截图（缩放到 720 宽），`-after` 是本分支真机截图。

## P0 评论区「空态 + 错误态」同屏、空态重复两份

现象（`fix1-comments-before.png`）：小摘要卡写「还没有评论 / 来写第一条评论吧」，下面错误卡写「加载失败 未知操作: comments」；后端部署后又变成小卡 + 大插画两份空态。

修法（`lib/src/comments/comment_section.dart`、`comment_controller.dart`）：

- 摘要卡只在「加载成功且 total > 0」时渲染（`if (_controller.loadError == null && _controller.total > 0)`），空态只剩列表那一个大插画，错误态只剩错误卡，三条分支互斥。
- `_SummaryCard` 不再承担空态文案（`total == 0` 的分支删掉，只留「暂无评分」）。
- 新增 `commentsLoadErrorText()`：断网 → 「网络连不上，评论暂时加载不出来。」，其余（含「未知操作」这类后端技术文案）→ 「评论功能暂不可用，请稍后再试。」；列表加载错误统一走它。

验证（`fix1-comments-after.png`）：生产已部署 `comments`，游客态详情页只剩一份空态，错误卡不出现。

## P1 分类页「全部分类」标题下多出约 135dp 空白

修法（`lib/src/pages/explore_page.dart`）：`GridView.builder` 默认 `primary = true`，于是 `ScrollView` 把 body 的 MediaQuery 纵向 padding（`PrismScaffold` 写进去的 bar 高度 = 状态栏 + 72dp）当成自己的内边距，又是深色浅色都有、只在数据态出现（骨架是 Column，所以骨架不跳）。加 `primary: false` + `padding: EdgeInsets.zero`。

验证（`fix1-explore-gap-before.png` / `fix1-explore-gap-after.png`）：标题字形底到首卡上沿，按像素量 **157.9dp → 18.8dp**（少了 139dp）。

## P1 左滑拖动中内容发糊

现象（`fix1-swipe-before.png`）：左滑时卡片是玻璃层，位移中半透明 + 背景模糊，下层「免打扰 / 置顶」按钮的橙色透上来，文字看着糊。

修法（`lib/src/pages/groups_page.dart`）：`_SwipeRow` 给卡片包一层 `ScrollGlassScope(scrolling: _dx != 0)`。左滑是水平位移不是滚动，拖动/展开期间直接按纯色画，不再叠模糊层；松开归位后恢复玻璃。

验证（`fix1-swipe-after.png`，手指按住拖到一半时的截图）：卡片是不透明纯色，无透色、无糊斑，右侧按钮按正常位置露出。

## P2 发布包里的调试开关

修法（`lib/src/pages/profile_page.dart`）：`SectionTitle('调试') + _ForceErrorRow()` 包进 `if (kDebugMode) ...[ ]`，release 构建常量 false，整段被摇掉。

验证（`fix1-profile-release.png`）：release 包登录态「我的」页滚到底，账号卡片之后直接结束，没有调试区。
**无法验证**：debug 包里开关仍在（需要 debug 签名装包，会顶掉同 applicationId 的正式包，暂缺）。

## P2 键盘弹起时底栏遮内容

修法（`lib/src/pages/shell_page.dart`）：`PrismScaffold(footHidden: MediaQuery.viewInsetsOf(context).bottom > 0)`，键盘弹起时底栏直接让位，内容按 resize 后的视口排。

验证（`fix1-search-keyboard-before.png` / `fix1-search-keyboard-after.png`）：之前底栏浮在键盘上方、网格只剩三分之一；现在键盘上方没有底栏，网格一直铺到键盘边。

## P2 返回键一次就退 App

修法（`lib/src/pages/shell_page.dart`）：根页面 `PopScope(canPop: false)` 分三级处理，`ExplorePage` 暴露 `searchFocused` / `clearSearchFocus()`：

1. 键盘弹着 → 只发 `TextInput.hide` 收键盘，焦点留着，页面不退；
2. 键盘没了但搜索框仍聚焦 → 只失焦（收起「最近搜索」），页面不退；
3. 都没东西可收 → `SystemNavigator.pop()` 退出。

二级页面在 Navigator 里，本来就是先 pop，不受这层影响。

验证（`fix1-back-1-keyboard.png`、`fix1-back-2-blur.png`，焦点态前后各一张）：
搜索框聚焦按 Back → 键盘收起、页面与「最近搜索」都在；再按 → 面板收起、页面还在；再按 → 回桌面（`dumpsys window` 焦点变成 launcher）。

## P3 细节

- **子分类胶囊右缘硬切**（`explore_page.dart` `_chipRow`）：横向 ListView 外面套 `ShaderMask`，最后 20dp 渐隐。修前 `fix1-chips-before.png`（第 4 个胶囊被切成直边），修后 `fix1-chips-after.png`（渐隐）。
- **详情页 hero 把图标放大成巨幅文字**（`detail_page.dart` `_HeaderBackdrop`）：原来是把 200dp 图标贴在右上角，图标里的字被放大成半透明巨字还带硬边（`fix1-detail-hero-before.png`）。改成铺满整个头图的大幅模糊图标（`ImageFiltered` sigma 34，55% 不透明）压在渐变上，只剩同色系色光（`fix1-detail-hero-after.png`）。
- **左滑行左侧圆角被裁成直角**：**未复现**。取证图 `grp1-swipe.png` 与本分支修后同一行都量过左上角曲率（白边起点：修前 x=56→y=1068、x=110→y=1016；修后 x=60→y=761、x=110→y=721），半径约 50px = 18dp，圆角一直在。修后卡面从玻璃换成纯色，之前那圈「直角」应该是玻璃层自身矩形边缘叠出来的，现在不再有该层。如果还能复现，需要给一张具体状态的截图（拖动中／完全展开／深色）。

## 看了但不修（数据/后端）

- **Fury 群 5 人都标「群主」**：后端数据问题，客户端只是照 `role` 字段显示。实测 `GET /api.php?action=social_group_members&group_id=8`（管理员 token）返回 13 人，其中 `role=owner` 的正好 5 个：浪颜、骨刺、例外yyds、览夜、桃悠，且这 5 个 `global_role=admin`，其余 8 人 `role=member`。要不要只留一个群主得改后端/数据。
- **版本字段出现 `v免费版` / `v公益版`**：管理员填的 `version` 字符串，属数据，客户端原样加 `v` 前缀显示。
- **评论接口 404 /「未知操作: comments」**：后端已部署（`api.php` 141 个 case，`app_comments` 表在），列表现在返回 `{code:0,data:{list:[],total:0,avg_rating:0,my_comment:null}}`；客户端只做了错误态文案兜底。

## 其他

- `flutter analyze`：error=0、warning=0、info=2（均为基线遗留：`fengling_api.dart:91` use_null_aware_elements、`groups_page.dart:8` unnecessary_import，未在本分支引入）。
- 真机验证用了测试账号 `zjyzjy`（群里才有已加入的行可左滑），验完已在「设置 → 退出登录」登出，恢复游客态；ADBKeyboard 用完已禁用、输入法换回讯飞；`lock_settings set-disabled` 改回 false、`screen_off_timeout` 恢复 30000。
- **待补**：登录态「发表评论 / 评分」一整条链路（任务里说暂时跳过）。
