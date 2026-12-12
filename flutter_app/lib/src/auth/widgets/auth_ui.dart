import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../browse/browse_providers.dart';
import '../../theme/tokens.dart';
import '../auth_errors.dart';

/// 表单顶部的一条错误/提示。不统一报“登录失败”，文案来自后端映射。
///
/// prism 没有内联提示条，这里用它的 [prism.PressSurface]（Card 的底层面）
/// 承载 error/primary 容器色，圆角走超椭圆 token，不再自绘 BoxDecoration。
/// 不用 Card 是因为它的 64dp 最小高度会把单行提示撑成一块卡片。
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner(this.message, {super.key, this.tone = 'error'});

  final String message;
  final String tone;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final isError = tone == 'error';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: prism.PressSurface(
        fill: isError ? scheme.errorContainer : scheme.primaryContainer,
        shape: prism.AppShape.all(prism.AppCorner.md),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Text(
          message,
          style: prism.AppTextStyle.footnote.of(context).copyWith(
            color: isError
                ? scheme.onErrorContainer
                : scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

/// 密码输入框：prism 自己的密文框，右侧眼睛（含切换语义与提示）由它自带。
class PasswordField extends StatelessWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.errorText,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.autofocus = false,
    this.focusNode,
    this.prefixIcon,
  });

  final TextEditingController controller;
  final String hint;
  final String? errorText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final FocusNode? focusNode;
  final Widget? prefixIcon;

  @override
  Widget build(BuildContext context) {
    return prism.SecretTextFormField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      textInputAction: textInputAction,
      onFieldSubmitted: onSubmitted,
      decoration: prism.InputDecoration(
        hintText: hint,
        errorText: errorText,
        prefixIcon: prefixIcon,
      ),
    );
  }
}

/// 图形验证码：图片本身可点刷新，右边是输入框和刷新按钮。
/// 契约里 captcha 一次性，错误一次就得换图（`captcha_check` 先置 used）。
class CaptchaInput extends ConsumerStatefulWidget {
  const CaptchaInput({
    super.key,
    required this.codeController,
    required this.onToken,
    this.errorText,
  });

  final TextEditingController codeController;
  final ValueChanged<String> onToken;
  final String? errorText;

  @override
  CaptchaInputState createState() => CaptchaInputState();
}

class CaptchaInputState extends ConsumerState<CaptchaInput> {
  Uint8List? _image;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final captcha = await ref.read(fenglingApiProvider).captcha();
      if (!mounted) return;
      final bytes = _decodeImage(captcha.image);
      setState(() {
        _image = bytes;
        _error = bytes == null ? '验证码图片解析失败，点击重试' : null;
      });
      if (bytes != null && captcha.token.isNotEmpty) {
        widget.onToken(captcha.token);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static Uint8List? _decodeImage(String image) {
    var raw = image.trim();
    final comma = raw.indexOf(',');
    if (raw.startsWith('data:') && comma >= 0) {
      raw = raw.substring(comma + 1);
    }
    if (raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              label: '刷新图形验证码',
              child: prism.PressSurface(
                fill: scheme.surfaceContainerHighest,
                shape: prism.AppShape.all(prism.AppCorner.sm),
                // 验证码是位图，按 prism 的超椭圆形状裁切，按压时整块压暗。
                clipsChild: true,
                look: prism.PressLook.tint,
                onPressed: refresh,
                child: SizedBox(
                  width: 124,
                  height: 48,
                  child: _image != null
                      ? Image.memory(_image!, fit: BoxFit.cover)
                      : const prism.SkeletonPill(width: 124, height: 48),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: prism.TextField(
                controller: widget.codeController,
                textInputAction: TextInputAction.next,
                decoration: prism.InputDecoration(
                  hintText: '图形验证码',
                  errorText: widget.errorText,
                ),
              ),
            ),
            prism.IconButton(
              onPressed: _loading ? null : refresh,
              icon: const Icon(CupertinoIcons.refresh),
              iconSize: 20,
              tooltip: '换一张',
            ),
          ],
        ),
        if (_error != null || _loading)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              _error ?? '验证码加载中…',
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// 表单页统一的滚动边距：键盘弹出时不遮最后一项。
EdgeInsets authFormPadding(BuildContext context) => EdgeInsets.fromLTRB(
  AppSpacing.page,
  AppSpacing.sm,
  AppSpacing.page,
  AppSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
);
