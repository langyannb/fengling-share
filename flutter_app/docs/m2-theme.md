# M2：prism_ui 设计系统接入

> M3g 起，`theme_demo_page.dart`（M2 演示页）已升级为正式外观设置页
> `lib/src/pages/appearance_page.dart`，令牌、色板与玻璃链路未改，见
> `docs/m3g-ui-shell.md`。

范围：只加主题演示页 `lib/src/theme_demo_page.dart`，不做业务页面；不改
`fengling-server/`；不引 Material 组件库或额外动画库。

## 结构

| 文件 | 职责 |
|---|---|
| `lib/src/theme/color_scheme.dart` | 9 种 `PaletteStyle`、2021/2025 `ColorSpecVersion`、HCT → `prism.ColorScheme` |
| `lib/src/theme/tokens.dart` | `AppSpacing` / `AppRadii` / `AppElevation`，4dp 网格 |
| `lib/src/theme/theme_state.dart` | 主题快照与旧版色值枚举 |
| `lib/src/theme/theme_settings.dart` | SharedPreferences 读写 + 旧 `fengling_settings` 迁移 |
| `lib/src/theme/theme_controller.dart` | 状态、落盘、系统取色、玻璃模式 |
| `lib/src/theme/system_color.dart` | `fengling/dynamicColor` 通道与降级逻辑 |
| `lib/src/theme/glass.dart` | 能力探测、`glassMode`、`GlassSurface` fallback |

色板计算用 `libmonet`（MIT），它提供 material-color-utilities 的 9 个 Variant
和 `SpecVersion.spec2021/spec2025`；prism_ui 只负责最终色位类型、组件、转场与玻璃。

## 色彩

- `PaletteStyle.storageName` 与旧版 `PaletteStyle` 枚举名完全一致。
- `ColorSpecVersion.storageName` 与旧版 `V2021` / `V2025` 一致。
- 2025 spec 与旧版 `materialkolor 5.0.1` 的 `maybeFallbackSpecVersion` 一致：
  只有 `TONAL_SPOT` / `VIBRANT` / `EXPRESSIVE` / `NEUTRAL` 走 2025，
  `FIDELITY` / `CONTENT` / `MONOCHROME` / `RAINBOW` / `FRUIT_SALAD` 固定 2021。
- 浅色 / 深色分别生成，`PrismApp.theme` / `darkTheme` 同时传入，`themeMode`
  直接使用 `prism.ThemeMode`。
- 自定义色用 HSL 色相滑杆生成 ARGB，写入旧 key `custom_color`。

## 动态取色

原生侧 `MainActivity.systemColors()` 只在 `SDK_INT >= 31` 时读
`system_accent1_500`（并附带 accent2/3、neutral1/2 供调试展示）；低版本返回
`supported = false`。Flutter 侧 `MethodChannelSystemColorSource` 对
`MissingPluginException` / `PlatformException` / 2s 超时一律返回 null，主题回退
到 App 内种子色。

`theme_use_dynamic` 是新增 key（默认 false，保持旧版“种子色优先”的行为）；演示页
可开关，开关只在系统取色可用时可点。

## 尺寸 token

旧版只有 `AdaptivePadding.kt` 的 16dp，其余 1169 处硬编码。新页面统一使用
`AppSpacing`（4/8/12/16/24/32/48）、`AppRadii`（6/10/14/20/28）、
`AppElevation`（level1/level2）。**没有迁移任何旧页面**。

## 动效

- 转场：`prism.CardPageRoute`（页面内“打开转场演示”按钮）。
- 弹簧：`prism.SpringCurve(prism.dropletSpring, seconds: 0.7)` 驱动演示球。
- 时长常量：`prism.commonDuration` / `prism.midDuration` 已在 prism_ui 内使用，
  本页不另建一套。

## 玻璃与降级

`GlassMode = off | fallback | shader`：

| 条件 | 结果 |
|---|---|---|
| `enable_blur == false` | `off` |
| 调试强制 / `isShaderFilterSupported == false` | `fallback` |
| shader 加载失败或 3s 超时 | `fallback` |
| 以上都不满足 | `shader` |

- 探测只在 `bootstrap()` 执行一次，结果交给 `ThemeController`；UI 不重试。
- `GlassModeScope` 把 mode + capability 暴露给页面；`prism.LiquidGlassScope`
  只在 shader 路径开启。
- fallback 是真 `BackdropFilter` 模糊 + 主题色半透明面（浅色 `surfaceContainer`、
  深色 `surfaceContainerHigh`）+ `outlineVariant` 细边 + 阴影，不是关掉效果，也不再
  用 `surfaceBright` + 白边那层发白的膜。
- `off`（画质「无」）是 `surfaceContainerHigh` 主题色面，仍然从主题取色，不是白色。
- 强制降级：页内“调试：强制 glassMode=fallback”，或构建时
  `--dart-define=GLASS_MODE=fallback`。

### 外观不能由手指动作决定

玻璃面只允许因为**画质档位 / 设备能力**换，不允许因为滚动、按压、回弹换。曾经的
`ScrollGlassWatcher` / `ScrollGlassScope`（滚动中退纯色、停手 160ms 恢复）已经整条删除：
它让卡片在滑动时闪一下、滑到顶/底停在纯色上，手指一动就换面，用户体感是“玻璃坏了”。
排查这类“闪一下”时：

- 只读 logcat 就能确认当前走的哪条路：`[dock] glass <shader|fallback|off>/<ultra|standard> enabled=…`；
- 外观页的「无」是**一键生效、无法撤销提示**的开关（`enable_blur=false`），误触会让整场
  玻璃直接关掉，卡片采样标准差塌到 0，很像“玻璃突然没了”。改外观页时要注意这里；
- `AppCard` / 群组左滑行都只看档位，不看滚动状态。

## 设置迁移

旧文件 `fengling_settings` 通过 M1a 的 `native.legacyPrefs` 通道读取，键：
`theme_mode`、`theme_color`、`custom_color`、`palette_style`、`color_spec`、
`enable_blur`。只在 Flutter 侧尚未有该 key 时写入；未知枚举值回退默认，不抛异常。

> M4-3 起改为**一次性迁移**：同在 `LegacyMigration.run` 里执行，成功后写
> `legacy_migration_version=1`，不再每次启动读旧文件；映射与理由见
> `docs/m4-3-migration.md`。旧文件保留，不删除、不写回。

## 真机验证（PHK110 / Android 16，SDK 36）

最终 CI run `47670545192`（commit `28a54b1`）：`flutter analyze` **No issues found**，
`flutter test` **84 tests passed**（原 64 + 本主题 20），debug/release APK 均构建成功。
release 包用正式签名覆盖安装，旧 `fengling_settings` 数据保留。

| 场景 | 证据 |
|---|---|
| 浅色（迁移旧色 `orange`） | `docs/screenshots/m2-light.png` |
| 深色 | `docs/screenshots/m2-dark.png` |
| 玻璃 shader（`glassMode=shader · shader 可用`） | `docs/screenshots/m2-glass-shader.png` |
| 页内强制 fallback（`glassMode=fallback`） | `docs/screenshots/m2-glass-fallback.png` |
| 动态取色开启（`system_accent1 #216DFF`，整套色板随系统变蓝） | `docs/screenshots/m2-dynamic-color.png` |

旧 `theme_color=orange` 被 `native.legacyPrefs` 迁移成功，演示页种子色显示
`#FF8F1F`；Flutter 侧 `theme_mode` / `theme_use_dynamic` / `enable_blur` 落盘后
重启保持。页内 `关闭玻璃`（`glassMode=off`）已实现但未单独截图。

## 未验证项

- API 24–28 无真机：玻璃预计全部走 fallback，未在真机确认观感与性能。
- 2025 spec 的视觉输出未与旧 Kotlin 版逐像素对比；只验证了 2021/2025 输出不同、
  9 种样式互不相同与对比度下限。
- 深色系统栏图标、动态取色在非蓝色壁纸下的观感未逐一验证。
