# 隐私政策（App 内文本）

- 政策主体信息已填：**浪颜（个人）** / **langyannb@qq.com**
- 生效日期：**2026-12-07**
- 正文位置：`flutter_app/lib/src/legal/privacy_policy.dart` 的 `privacyPolicyText`
- 版本号：`privacyPolicyVersion`（当前 1）；提高它会让所有用户下次启动重新同意
- 首次启动的同意门：`flutter_app/lib/src/legal/privacy_consent.dart`
- 只读页面：`PrivacyPolicyPage`（设置 → 关于 → 隐私政策；注册页也有入口）

## 换主体时改哪里

1. 「引言」末尾的「本政策中的『我们』指运营者……」
2. 「十、联系我们」的运营者与联系邮箱
3. 文件头注释里的主体说明
4. 如需重新征得同意，把 `privacyPolicyVersion` 加一并更新正文「版本」与「生效日期」

保持个人运营措辞，不要写成公司或团队。
