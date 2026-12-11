import 'package:flutter_riverpod/legacy.dart' show StateProvider;

/// 强制更新阻断期间为 true。前台横幅、通知跳转这类不经过首页的入口
/// 用它停手，保证阻断页之外没有任何可用页面。
final startupLockedProvider = StateProvider<bool>((_) => false);
