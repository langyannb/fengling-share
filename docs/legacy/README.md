# 旧资产归档

这里保留被当前代码与文档取代、但仍有回滚或追溯价值的东西。不要在新文档里引用它们。

## `build.sh`

旧 Kotlin/Compose 客户端在 Android Code Studio（ACS Lite，proot）里的本地构建脚本。

- 状态：**已废弃**。
- 取代者：`.github/workflows/android-build.yml` 在 CI 上构建旧工程。
- 保留原因：旧版发布包需要回滚时，可能还要用同一套本地流程复现构建环境。
- 不要把这个脚本当作 Flutter 客户端的构建入口；Flutter 构建见 `README.md` 与 `.github/workflows/flutter-build.yml`。

## `superpowers/`

2026-11-27 的 WebSocket + 全 App 动效实施计划与设计稿，写作对象是旧 Kotlin/Compose 客户端。

- 状态：**已过时**。
- 当时的服务器还是 `43.248.187.94:9845`，项目后来已迁移到 `43.248.184.131:9845`。
- 计划里的传输层后来由 M1b 重做，动效由 M3 视觉层取代。
- 现行架构见 [`docs/ARCHITECTURE.md`](../ARCHITECTURE.md)，实时通道见
  [`flutter_app/docs/m1b-realtime.md`](../../flutter_app/docs/m1b-realtime.md)。
- 保留原因：追溯当时的取舍与测试口径；不要再按这两篇里的路径或地址操作。
