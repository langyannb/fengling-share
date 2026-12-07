import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../pages/login_page.dart';
import '../theme/tokens.dart';
import 'auth_providers.dart';

/// 游客模式的统一入口：需要身份的操作先问一句，同意后打开登录页。
///
/// 登录页是 push 出来的普通页面，登录成功自己 pop 回原页面（滚动位置保留）；
/// 返回值是「现在是否已登录」，调用方据此决定要不要继续原操作。
Future<bool> requireSignIn(
  BuildContext context,
  WidgetRef ref, {
  required String action,
}) async {
  if (ref.read(authSessionProvider).isSignedIn) return true;
  final go = await _askToSignIn(context, action);
  if (go != true) return false;
  if (!context.mounted) return false;
  await prism.BaseNavigator.push(context, const LoginPage());
  return ref.read(authSessionProvider).isSignedIn;
}

/// 页面内联的「需要登录」提示：带一句说明和「去登录」按钮，样式跟卡片一致。
class SignInHint extends ConsumerWidget {
  const SignInHint({super.key, required this.message, this.action = '登录'});

  final String message;
  final String action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(Glyphs.eyeOff, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  message,
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant, height: 1.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: prism.TonalButton(
              label: '去登录',
              size: prism.TonalButtonSize.compact,
              onPressed: () => requireSignIn(context, ref, action: action),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool?> _askToSignIn(BuildContext context, String action) =>
    prism.showFloatingDialog<bool>(
      context: context,
      child: prism.AlertDialog(
        title: '登录后才能$action',
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('去登录'),
          ),
        ],
        child: Text(
          '游客也能浏览软件与评论；$action需要账号。登录后会回到现在这一页。',
        ),
      ),
    );
