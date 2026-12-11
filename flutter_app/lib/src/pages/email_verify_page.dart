import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../auth/auth_validators.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../models/user.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 邮箱验证：email_verify_send（带图形验证码）→ email_verify。
/// 入口在「设置 → 账号安全」，需要已登录。
class EmailVerifyPage extends ConsumerStatefulWidget {
  const EmailVerifyPage({super.key});

  @override
  ConsumerState<EmailVerifyPage> createState() => _EmailVerifyPageState();
}

class _EmailVerifyPageState extends ConsumerState<EmailVerifyPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _captchaCode = TextEditingController();
  final _captchaKey = GlobalKey<CaptchaInputState>();

  String _captchaToken = '';
  bool _submitted = false;
  bool _sending = false;
  bool _verifying = false;
  String? _error;
  String? _notice;
  User? _verifiedUser;

  @override
  void initState() {
    super.initState();
    _email.text = ref.read(authSessionProvider).user?.email ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _captchaCode.dispose();
    super.dispose();
  }

  String? get _emailError => _submitted ? validateEmail(_email.text) : null;
  String? get _codeError => _submitted ? validateEmailCode(_code.text) : null;
  String? get _captchaError =>
      _submitted ? validateCaptcha(_captchaCode.text) : null;

  Future<void> _send() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (_emailError != null || _captchaError != null) return;
    if (_captchaToken.isEmpty) {
      setState(() => _error = '图形验证码还没加载好，点图片刷新一次');
      return;
    }

    setState(() => _sending = true);
    try {
      await ref
          .read(fenglingApiProvider)
          .emailVerifySend(
            email: _email.text.trim(),
            captchaToken: _captchaToken,
            captchaCode: _captchaCode.text.trim(),
          );
      if (!mounted) return;
      // captcha 一次性，换一张给下一次发送用。
      _captchaCode.clear();
      _captchaKey.currentState?.refresh();
      setState(() => _notice = '验证码已发送到 ${_email.text.trim()}');
    } catch (error) {
      if (!mounted) return;
      final message = authErrorMessage(error);
      setState(() => _error = message);
      if (message.contains('图形验证码')) {
        _captchaCode.clear();
        _captchaKey.currentState?.refresh();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _verify() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (_emailError != null || _codeError != null) return;

    setState(() => _verifying = true);
    try {
      final user = await ref
          .read(fenglingApiProvider)
          .emailVerify(email: _email.text.trim(), code: _code.text.trim());
      await ref.read(authSessionProvider).updateUser(user);
      if (!mounted) return;
      setState(() {
        _verifiedUser = user;
        _notice = '邮箱已验证，可用于接收通知与找回密码';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final current = _verifiedUser ?? ref.watch(authSessionProvider).user;
    final busy = _sending || _verifying;
    return prism.PrismScaffold(
      bar: PageBar(title: '验证邮箱', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            Text(
              current == null
                  ? '验证邮箱后可接收通知，也能在设置里修改密码。'
                  : current.emailVerifiedBool
                  ? '当前邮箱 ${current.email} 已验证；如需换邮箱，填新的地址重新验证。'
                  : '验证 ${current.email} 后可用于接收通知与修改密码。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_error != null) AuthErrorBanner(_error!),
            if (_notice != null) AuthErrorBanner(_notice!, tone: 'info'),
            // prism 的填充输入：无描边、超椭圆，聚焦时是 2dp 主色环。
            prism.FilledInputTheme(
              child: Column(
                children: [
                  prism.TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '邮箱',
                      errorText: _emailError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  CaptchaInput(
                    key: _captchaKey,
                    codeController: _captchaCode,
                    errorText: _captchaError,
                    onToken: (token) => _captchaToken = token,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Align(
                    alignment: Alignment.centerRight,
                    child: prism.TextButton(
                      onPressed: busy ? null : _send,
                      child: Text(_sending ? '发送中…' : '获取邮箱验证码'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  prism.TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _verify(),
                    decoration: prism.InputDecoration(
                      hintText: '6 位邮箱验证码',
                      errorText: _codeError,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: prism.FilledButton(
                onPressed: busy ? null : _verify,
                child: Text(_verifying ? '验证中…' : '验证邮箱'),
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  GlyphIcon(Glyphs.check, size: 18, color: scheme.primary),
                  const SizedBox(width: AppSpacing.xxs),
                  Expanded(
                    child: Text(
                      _notice!,
                      style: prism.AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: scheme.primary),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
