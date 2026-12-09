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
  LiquidGlassScope.of(context))` + `BarItemPresence(child:
  ElasticPress(child: button))`；尺寸用 prism 默认，不自绘 44/48 圆片。
- 网页页左上关闭键同一颗，只换 `Glyphs.close` 和动作。

## 动画开关

- 设置 → 外观 → 「动画效果」一个开关（开 / 关）。
- 关 = 根节点把 `MediaQuery.disableAnimations` 置 true，prism 的
  `context.motionDuration()`、页面转场、菜单、按压全部瞬时。
- 落盘 key：`motion_enabled`。旧 `motion_level` 迁移：非 `off` 都算开，
  未知/缺失也回落开。

## 长按与列表

- 长按菜单：prism `ContextMenuRegion`，保持原样。
- 卡片 / 列表行 / 聊天气泡的 `PressScale` 长按 0.97 + `mediumImpact` 保留。
- 列表不做错峰入场、不做整页淡入：`StaggerList`、`CountUpText`、
  详情 `_enter`、空/错态 `_Enter`、外观选中对勾动画都已删除；列表内容静态出现。

## 预测返回

- 已撤：`android:enableOnBackInvokedCallback="false"`；系统返回 / 手势返回
  一律 `Navigator.maybePop`，没有系统预览。
