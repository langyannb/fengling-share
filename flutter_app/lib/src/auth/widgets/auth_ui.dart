import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../browse/browse_providers.dart';
import '../../theme/tokens.dart';
import '../auth_errors.dart';

/// 表单顶部的一条错误/提示。不统一报“登录失败”，文案来自后端映射。
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner(this.message, {super.key, this.tone = 'error'});

  final String message;
  final String tone;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final isError = tone == 'error';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: (isError ? scheme.error : scheme.primary).withValues(alpha: .1),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Text(
        message,
        style: prism.AppTextStyle.footnote
            .of(context)
            .copyWith(color: isError ? scheme.error : scheme.primary),
      ),
    );
  }
}

/// 密码输入框：右侧眼睛切换明文。
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.errorText,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final String? errorText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return prism.TextField(
      controller: widget.controller,
      obscureText: _obscure,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      decoration: prism.InputDecoration(
        hintText: widget.hint,
        errorText: widget.errorText,
        suffixIcon: prism.IconButton(
          onPressed: () => setState(() => _obscure = !_obscure),
          icon: GlyphIcon(_obscure ? Glyphs.eye : Glyphs.eyeOff),
          iconSize: 18,
          tooltip: _obscure ? '显示密码' : '隐藏密码',
          padding: EdgeInsets.zero,
        ),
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
              child: GestureDetector(
                onTap: refresh,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                  child: SizedBox(
                    width: 124,
                    height: 46,
                    child: _image != null
                        ? Image.memory(_image!, fit: BoxFit.cover)
                        : const prism.SkeletonPill(width: 124, height: 46),
                  ),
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
