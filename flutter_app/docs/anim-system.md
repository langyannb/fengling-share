# 动效现状（anim-system）

2026-12-10 定稿：**不自造转场、不自造返回键**，全部用 prism 原生，照 FlClash。

## 页面转场

- 普通页面：`prism.CardPageRoute`（和 FlClash `quick_edit.dart` 直接用的
  `CardPageRoute(builder: ...)` 一致）。
- 搜索、群内搜索这类轻量页：`prism.FadePageRoute`。
- 群聊 / 私聊：也是 `CardPageRoute`，没有自写的「升起」。
- 不使用任何自定义 `AppPageRoute`、整页模糊、缩放、左右镜像或自造缓动。

## 返回键

- `PageBar.back`：`prism.AppBarActionButton(data: IconButtonData(glyph:
  Glyphs.backFor(platform), ...))`，外面 `TonalButtonTheme(glass:
  LiquidGlassScope.of(context), size: TonalButtonSize.bar)` + `BarItemPresence`
  + `ElasticPress`；**leading 必须再包一层 `Center`**——prism 的 leading 槽宽
  是 `44 + inset*2 = 76dp`，不包的话按钮被 tight 放宽成 76dp 的圆（真机实测
  75.7dp），包上才是 FlClash 那颗 44dp（实测 43.7dp，左边距 16dp）。
- 网页页左上关闭键同一颗，只换 `Glyphs.close` 和动作。

## 动画开关

- **设置里没有开关了**（用户要求删：「一点用都没有」）。只尊重系统
  「移除动画 / reduce motion」。
- 数据层留兼容：`ThemeState.animationsEnabled` + 落盘 key `motion_enabled`；
  旧 `motion_level` 迁移（非 `off` 都算开，缺失/未知回落开）。老用户存的
  `false` 仍生效，但界面没有控件可改。
- 关 = 根节点把 `MediaQuery.disableAnimations` 置 true 并把 `timeDilation`
  拉到 20，prism 的 `context.motionDuration()`、`CardPageRoute` 弹簧、菜单、
  按压全部瞬时。

## 长按与列表

- 长按菜单：prism `ContextMenuRegion`，保持原样。
- 卡片 / 列表行 / 聊天气泡的 `PressScale` 长按 0.97 + `mediumImpact` 保留。
- 列表不做错峰入场、不做整页淡入：`StaggerList`、`CountUpText`、
  详情 `_enter`、空/错态 `_Enter`、外观选中对勾动画都已删除；列表内容静态出现。

## 预测返回

- 已撤：`android:enableOnBackInvokedCallback="false"`；系统返回 / 手势返回
  一律 `Navigator.maybePop`，没有系统预览。

## 真机帧（2026-12-10）

真机 SEA-AL00，release 包 commit `b9ff4f9`（CI run 299），scrcpy 录制后逐帧导出：

- `docs/screenshots/native-settings-in.png` / `native-settings-out.png`
- `docs/screenshots/native-detail-in.png` / `native-detail-out.png`
- `docs/screenshots/native-chat-in.png` / `native-chat-out.png`
- `docs/screenshots/native-back-button.png`

观察：

- 设置 / 详情 / 群聊的进出都是 prism `CardPageRoute` 原生横滑，没有暗一瞬间（设置首帧亮度
  226 → 222，不是 0→1 的整页 opacity）；没有整页模糊/缩放。
- 返回键是 prism 原生 `AppBarActionButton`，尺寸默认；没有自绘 44/48 圆片。
