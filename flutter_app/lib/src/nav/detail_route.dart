import 'package:flutter/widgets.dart';

import '../pages/detail_page.dart';
import 'app_page_route.dart';
import 'page_motion.dart';

/// 打开软件详情：所有入口都走这里，转场是「容器变换」原型。
Future<T?> openAppDetail<T>(
  BuildContext context, {
  required int appId,
  String? heroScope,
}) => appPush<T>(
  context,
  AppDetailPage(appId: appId, heroScope: heroScope),
  kind: PageMotionKind.container,
);
