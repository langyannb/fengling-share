import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_validators.dart';
import '../auth/code_countdown.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 找回密码（未登录）：send_code?purpose=reset → reset_password。
///
/// 改密成功后服务端会删掉该账号全部会话；这里弹一条提示再回登录页，
/// 把邮箱带回去填进账号框。
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _captchaCode = TextEditingController();
  final _captchaKey = GlobalKey<CaptchaInputState>();
  final _countdown = VerificationCountdown();

  Timer? _timer;
  String _captchaToken = '';
  bool _submitted = false;
  bool _sending = false;
  bool _resetting = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _countdown.addListener(_onCountdownTick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _countdown.dispose();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    _captchaCode.dispose();
    super.dispose();
  }

  void _onCountdownTick() {
    if (mounted) setState(() {});
  }

  void _startCountdown() {
    _timer?.cancel();
    _countdown.start();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdown.tick()) timer.cancel();
    });
  }

  String? get _emailError => _submitted ? validateEmail(_email.text) : null;
  String? get _codeError => _submitted ? validateEmailCode(_code.text) : null;
  String? get _passwordError =>
      _submitted ? validatePassword(_password.text) : null;
  String? get _confirmError =>
      _submitted ? validateConfirm(_password.text, _confirm.text) : null;
  String? get _captchaError =>
      _submitted ? validateCaptcha(_captchaCode.text) : null;

  Future<void> _sendCode() async {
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
          .sendCode(
            email: _email.text.trim(),
            captchaToken: _captchaToken,
            captchaCode: _captchaCode.text.trim(),
            purpose: 'reset',
          );
      if (!mounted) return;
      _startCountdown();
      // captcha 一次性；换一张给下一次发送用。
      _refreshCaptcha();
      setState(() => _notice = '验证码已发送到 ${_email.text.trim()}（5 分钟内有效）');
    } catch (error) {
      if (!mounted) return;
      final message = authErrorMessage(error);
      setState(() => _error = message);
      if (message.contains('图形验证码')) _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _refreshCaptcha() {
    _captchaCode.clear();
    _captchaKey.currentState?.refresh();
  }

  Future<void> _reset() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (_emailError != null ||
        _codeError != null ||
        _passwordError != null ||
        _confirmError != null) {
      return;
    }

    setState(() => _resetting = true);
    try {
      final email = _email.text.trim();
      await ref
          .read(fenglingApiProvider)
          .resetPassword(
            email: email,
            code: _code.text,
            newPassword: _password.text,
          );
      if (!mounted) return;
      await showMessage(
        context,
        title: '密码已重置',
        message: '该账号在所有设备上都已退出登录，请用新密码重新登录。',
      );
      if (mounted) Navigator.of(context).pop(email);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final busy = _sending || _resetting;
    return prism.PrismScaffold(
      bar: PageBar(title: '找回密码', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            Text(
              '用注册邮箱收验证码，验证通过后直接设置新密码；'
              '重置成功后所有设备都要重新登录。',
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
                    autofocus: true,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '注册邮箱',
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
                      onPressed: busy || _countdown.state.active
                          ? null
                          : _sendCode,
                      child: Text(
                        _sending
                            ? '发送中…'
                            : _countdown.state.active
                            ? '${_countdown.state.remaining}s 后重发'
                            : '获取邮箱验证码',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  prism.TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '6 位邮箱验证码',
                      errorText: _codeError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _password,
                    hint: '新密码（至少 6 位）',
                    errorText: _passwordError,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _confirm,
                    hint: '再输入一次新密码',
                    errorText: _confirmError,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _reset(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: prism.FilledButton(
                onPressed: busy ? null : _reset,
                child: Text(_resetting ? '提交中…' : '重置密码'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: prism.TextButton(
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
                child: const Text('想起来了，返回登录'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
