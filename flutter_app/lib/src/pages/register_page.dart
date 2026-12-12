import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../auth/auth_validators.dart';
import '../auth/code_countdown.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../config/server_config.dart';
import '../legal/privacy_policy.dart';
import '../network/api_exception.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 注册：图形验证码 → send_code（邮箱验证码）→ register（注册即登录）。
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _nickname = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _code = TextEditingController();
  final _captchaCode = TextEditingController();
  final _invite = TextEditingController();
  final _captchaKey = GlobalKey<CaptchaInputState>();
  final _countdown = VerificationCountdown();

  Timer? _timer;
  String _captchaToken = '';
  bool _submitted = false;
  bool _sending = false;
  bool _registering = false;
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
    _username.dispose();
    _nickname.dispose();
    _password.dispose();
    _confirm.dispose();
    _code.dispose();
    _captchaCode.dispose();
    _invite.dispose();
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

  bool get _requireEmail => ServerConfig.config.register.requireEmail;
  bool get _requireCaptcha =>
      _requireEmail && ServerConfig.config.register.requireCaptcha;
  String get _invitePolicy => ServerConfig.config.register.invitePolicy;
  bool get _showInvite => _invitePolicy != 'none';
  bool get _inviteRequired => _invitePolicy == 'required';

  String? get _emailError =>
      _submitted && _requireEmail ? validateEmail(_email.text) : null;
  String? get _usernameError =>
      _submitted ? validateUsername(_username.text) : null;
  String? get _nicknameError =>
      _submitted ? validateOptionalNickname(_nickname.text) : null;
  String? get _passwordError =>
      _submitted ? validatePassword(_password.text) : null;
  String? get _confirmError =>
      _submitted ? validateConfirm(_password.text, _confirm.text) : null;
  String? get _codeError =>
      _submitted && _requireEmail ? validateEmailCode(_code.text) : null;
  String? get _captchaError =>
      _submitted && _requireCaptcha ? validateCaptcha(_captchaCode.text) : null;
  String? get _inviteError => _submitted && _inviteRequired && _invite.text.trim().isEmpty
      ? '邀请码必填'
      : null;

  /// 服务端还没跟上下发开关时，401 会被通用文案说成「登录已过期」。
  String _registerError(Object error) {
    if (error is UnauthorizedException) {
      return '服务端暂未开放这种注册方式，请稍后再试或联系管理员';
    }
    return authErrorMessage(error);
  }

  Future<void> _sendCode() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (_emailError != null || _captchaError != null) return;
    if (_requireCaptcha && _captchaToken.isEmpty) {
      setState(() => _error = '图形验证码还没加载好，点图片刷新一次');
      return;
    }

    setState(() => _sending = true);
    try {
      await ref
          .read(fenglingApiProvider)
          .sendCode(
            email: _email.text.trim(),
            captchaToken: _requireCaptcha ? _captchaToken : '',
            captchaCode: _requireCaptcha ? _captchaCode.text.trim() : '',
          );
      if (!mounted) return;
      _startCountdown();
      // captcha 一次性；换一张，下一次发送（60 秒后）直接用新的。
      if (_requireCaptcha) _refreshCaptcha();
      setState(() => _notice = '验证码已发送，请查收邮件（5 分钟内有效）');
    } catch (error) {
      if (!mounted) return;
      final message = _registerError(error);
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

  Future<void> _register() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (_emailError != null ||
        _usernameError != null ||
        _nicknameError != null ||
        _passwordError != null ||
        _confirmError != null ||
        _codeError != null ||
        _inviteError != null) {
      return;
    }

    setState(() => _registering = true);
    try {
      final result = await ref
          .read(fenglingApiProvider)
          .register(
            username: _username.text.trim(),
            password: _password.text,
            email: _requireEmail ? _email.text.trim() : '',
            code: _requireEmail ? _code.text.trim() : '',
            nickname: _nickname.text,
            inviteCode: _showInvite ? _invite.text.trim() : '',
          );
      await ref.read(authSessionProvider).save(result);
      // AuthGate 会换到首页并清掉本页（注册即登录）。
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _registerError(error));
    } finally {
      if (mounted) setState(() => _registering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final busy = _sending || _registering;
    return prism.PrismScaffold(
      bar: PageBar(title: '注册', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            Text(
              _requireEmail
                  ? '用邮箱验证码注册，注册后直接登录。'
                  : '填写用户名和密码即可注册，注册后直接登录。',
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
                  if (_requireEmail) ...[
                    prism.TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: prism.InputDecoration(
                        hintText: '邮箱（用于接收验证码）',
                        errorText: _emailError,
                      ),
                    ),
                    if (_requireCaptcha) ...[
                      const SizedBox(height: AppSpacing.sm),
                      CaptchaInput(
                        key: _captchaKey,
                        codeController: _captchaCode,
                        errorText: _captchaError,
                        onToken: (token) => _captchaToken = token,
                      ),
                    ],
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
                  ],
                  prism.TextField(
                    controller: _username,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '用户名（3-20 位字母/数字/下划线）',
                      errorText: _usernameError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  prism.TextField(
                    controller: _nickname,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '昵称（可选，默认用用户名）',
                      errorText: _nicknameError,
                    ),
                  ),
                  if (_showInvite) ...[
                    const SizedBox(height: AppSpacing.sm),
                    prism.TextField(
                      controller: _invite,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.next,
                      decoration: prism.InputDecoration(
                        hintText: _inviteRequired ? '邀请码（必填）' : '邀请码（可选）',
                        errorText: _inviteError,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _password,
                    hint: '密码（至少 6 位）',
                    errorText: _passwordError,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _confirm,
                    hint: '再输入一次密码',
                    errorText: _confirmError,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _register(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '注册即表示你已阅读并同意',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  prism.TextButton(
                    onPressed: busy
                        ? null
                        : () => prism.BaseNavigator.push(
                            context,
                            const PrivacyPolicyPage(),
                          ),
                    child: const Text('《隐私政策》'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              width: double.infinity,
              child: prism.FilledButton(
                onPressed: busy ? null : _register,
                child: Text(_registering ? '注册中…' : '注册并登录'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: prism.TextButton(
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
                child: const Text('已有账号，返回登录'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
