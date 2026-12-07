# 安装包 ABI 现状

- **当前只发布 arm64-v8a**（`fengling-<version>-arm64-v8a.apk`）：32 位 ARM 设备与
  x86 模拟器不再提供安装包，见 `docs/release-runbook.md` §8。
- 服务端 `version.apks` 只下发 arm64 一项；`url` 与 `apks[0].url` 指向同一个文件
  （`version_update` 不给 `url` 时自动补 arm64 那一项）。
- 客户端保留 `apks` 数组与按 ABI 选包（`lib/src/update/update_package.dart`）：
  `apks` 非空但没有当前架构的项时显示「当前设备架构暂无安装包」，不退回 `url`
  下错架构的包，也不会漏掉大小显示（`size` 取选中项）。
