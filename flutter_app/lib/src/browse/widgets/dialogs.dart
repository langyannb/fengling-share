import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../network/api_exception.dart';

/// 统一的确认框：返回 true 才继续。所有「跳出 App / 下载 / 提交」都先问一次。
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '继续',
  bool destructive = false,
}) async {
  final confirmed = await prism.showFloatingDialog<bool>(
    context: context,
    child: prism.AlertDialog(
      title: title,
      destructive: destructive,
      child: Text(message),
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

Future<void> showMessage(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return prism.showFloatingDialog<void>(
    context: context,
    child: prism.AlertDialog(
      title: title,
      child: Text(message),
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('好'),
        ),
      ],
    ),
  );
}

/// 页面错误文案：ApiException 带的是人话，其它异常保留类型方便排查。
String messageOf(Object error) =>
    error is ApiException ? error.message : error.toString();
