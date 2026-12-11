# 文档索引

先看根目录的 [README](../README.md)。这里的文档按读者分成三类；**阶段记录不是当前规范，
与代码冲突时以代码为准**。

## 给用户

| 文档 | 内容 |
|---|---|
| [隐私政策](../flutter_app/docs/privacy-policy.md) | 采集哪些数据、用途、存储与删除方式；App 内首次启动的同意页对应这份文本 |
| [旧版数据迁移](../flutter_app/docs/m4-3-migration.md) | 覆盖安装后主题、下载记录、登录态如何处理 |
| [安装包 ABI](../flutter_app/docs/release-abi.md) | 为什么只发 `arm64-v8a`，以及自更新如何选包 |

## 给开发者

| 文档 | 内容 |
|---|---|
| [架构说明](ARCHITECTURE.md) | 客户端分层、HTTP/WS/outbox 数据流、后端双线与关键约束 |
| [发布手册](release-runbook.md) | tag、版本校验、签名、草稿 Release 与回滚 |
| [M1 网络核心](../flutter_app/docs/m1-network.md) | 信封协议、服务器配置、旧登录态迁移 |
| [M1b 实时通道](../flutter_app/docs/m1b-realtime.md) | WS 帧、重连、游标、outbox 补发 |
| [M2 主题系统](../flutter_app/docs/m2-theme.md) | HCT 色板、明度模式、玻璃能力与降级 |
| [M3g 底栏 / 设置 / 外观 / 关于](../flutter_app/docs/m3g-ui-shell.md) | 应用外壳与 FlClash 对齐的实现说明 |
| [M4 保活设计](../flutter_app/docs/m4-keepalive-design.md) | 原生前台服务的设计依据与 targetSdk 37 的 6 小时限制 |
| [GRP-1 群列表与群聊](../flutter_app/docs/grp1-groups-chat.md) | 群列表、引用、@、左滑操作等交互的实现记录 |

## 历史记录

这些是当时的实施/验收记录，用于追溯取舍与真机证据，不是当前规范。

| 文档 | 阶段 |
|---|---|
| [M3 浏览链路](../flutter_app/docs/m3-pages.md) | 首页 / 分类 / 搜索 / 详情 / WebView |
| [M3b 账号](../flutter_app/docs/m3b-account.md) | 登录、注册、资料、设置 |
| [M3c-1 群聊基础](../flutter_app/docs/m3c1-groups.md) | 群列表、消息、图片、撤回 |
| [M3c-2 群管理](../flutter_app/docs/m3c2-groups.md) | 成员、禁言、公告、相册、视频 |
| [M3d-1 私聊](../flutter_app/docs/m3d1-pm.md) | 会话列表与私聊消息 |
| [M3d-2 通知与抽奖](../flutter_app/docs/m3d2-notify-lottery.md) | 通知中心、抽奖 |
| [M3e 下载中心](../flutter_app/docs/m3e-download-center.md) | 系统下载、安装、更新 |
| [M3f-2 视觉](../flutter_app/docs/m3f2-visual.md) | 视觉层接入与验收 |
| [M3 验收修复](../flutter_app/docs/m3fix-acceptance.md) | 验收问题的 before/after |
| [合规审计快照](release-compliance-audit.md) | 明文传输、隐私、密钥事件等记录；待脱敏，勿据此操作 |
| [旧计划与构建脚本](legacy/README.md) | 已废弃的 `build.sh` 与 2026-11 的 Kotlin/Compose 计划 |
| [截图归档](evidence/README.md) | 当前文档不再引用的真机截图 |

## 维护约定

- 新功能的**阶段记录**放 `flutter_app/docs/`，文件名用阶段前缀；只写事实、命令、设备与结果。
- 长期有效的规则、分层与约束放 [ARCHITECTURE.md](ARCHITECTURE.md) 或 [CONTRIBUTING](../CONTRIBUTING.md)，不要埋在阶段记录里。
- 仍被文档引用的截图放 `flutter_app/docs/screenshots/`；无人引用的放 `docs/evidence/` 并在清单里登记。
- 被取代但需要回滚/追溯的脚本与计划放 `docs/legacy/`，并在 `docs/legacy/README.md` 说明取代者。
