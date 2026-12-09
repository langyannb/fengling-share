import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../pages/detail_page.dart';

/// 打开软件详情：和 FlClash 一样直接用 prism 的 CardPageRoute，不自造转场。
Future<T?> openAppDetail<T>(
  BuildContext context, {
  required int appId,
  String? heroScope,
}) => Navigator.of(context).push<T>(
  prism.CardPageRoute<T>(
    builder: (_) => AppDetailPage(appId: appId, heroScope: heroScope),
  ),
);
