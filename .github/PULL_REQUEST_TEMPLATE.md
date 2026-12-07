## 改了什么

<!-- 一两句话说明目的；关联的 Issue 用 "Closes #123" -->

## 怎么验证的

- [ ] `flutter analyze --no-fatal-infos` 无 warning / error
- [ ] `flutter test` 全部通过
- [ ] 构建 `flutter build apk --debug --target-platform android-arm64`
- [ ] 真机验证（设备 / Android 版本：______）
- [ ] 仅文档 / 模板改动，未跑构建（说明原因）

<!-- 写清实际执行过的命令、真机步骤和结果；不要只写「已测试」 -->

## 是否影响老用户数据

- [ ] 不影响
- [ ] 影响旧版主题 / 下载记录 / 登录态 / outbox（说明迁移方式与验证过程）
- [ ] 影响本地接口或字段（说明兼容策略）

## 截图 / 录屏

<!-- UI 改动请附上；没有就删掉这一节 -->

## 检查清单

- [ ] 没有提交 `keystore/`、口令、token 或服务器密钥
- [ ] 改了依赖时，`flutter_app/pubspec.lock` 由 Flutter 3.50.1 重新生成并一起提交
- [ ] 用户可见的变化已更新 `CHANGELOG.md`
- [ ] 新代码使用 `design/tokens.dart` 与 `prism_ui`，未引入动画库或第二套 UI 体系
- [ ] 改动原生通道 / 协议时，同步更新了 `docs/ARCHITECTURE.md` 与对应模块文档
- [ ] 贡献内容可按 GPL-3.0 分发
