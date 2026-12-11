import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import 'points_controller.dart';

/// 积分中心；登录后自动拉一次，游客不请求。
final pointsProvider = ChangeNotifierProvider<PointsController>((ref) {
  final controller = PointsController(ref.watch(fenglingApiProvider));
  ref.onDispose(controller.dispose);
  if (ref.watch(authSessionProvider).isSignedIn) controller.load();
  return controller;
});
