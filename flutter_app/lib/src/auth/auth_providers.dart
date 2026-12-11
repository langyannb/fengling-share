/// 登录态 provider 定义在 `realtime/realtime_providers.dart`（和 apiClient 同一处
/// 接线，避免 provider 互相 import 成环）；页面从这里拿，少一条交叉引用。
library;

export '../realtime/realtime_providers.dart' show authSessionProvider;
