import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../browser/browser_rules.dart';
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
      child: Text(message),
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
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('好'),
        ),
      ],
      child: Text(message),
    ),
  );
}

/// 「需要某个 App 才能打开」的引导卡片（网盘链接没装 UC 时用）。
///
/// 返回 0 = 取消，1 = 用系统浏览器继续，2 = 下载这个 App
/// （由调用方决定把安装包丢进下载中心）。
Future<int> missingAppDialog(
  BuildContext context,
  ExternalAppInstall guide,
) async {
  final choice = await prism.showFloatingDialog<int>(
    context: context,
    child: prism.AlertDialog(
      title: '需要 ${guide.title}',
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(0),
          child: const Text('取消'),
        ),
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(1),
          child: const Text('用系统浏览器打开'),
        ),
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(2),
          child: Text('下载 ${guide.shortName}'),
        ),
      ],
      child: Text(
        '这个链接要在 ${guide.title} 里打开，本机还没有安装。\n\n'
        '下载装好后回到这里重新点一次链接即可；也可以先用系统浏览器打开。',
      ),
    ),
  );
  return choice ?? 0;
}

/// 页面错误文案：ApiException 带的是人话，其它异常保留类型方便排查。
String messageOf(Object error) =>
    error is ApiException ? error.message : error.toString();
