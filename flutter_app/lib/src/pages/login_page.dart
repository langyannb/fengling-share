import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../auth/auth_validators.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../config/server_config.dart';
import '../theme/tokens.dart';
import 'forgot_password_page.dart';
import 'page_bar.dart';
import 'register_page.dart';

/// 登录：账号/邮箱 + 密码。错误文案按后端 msg/code 映射，不统一报“登录失败”。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  bool _submitted = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  String? get _accountError =>
      _submitted ? validateLoginAccount(_account.text) : null;
  String? get _passwordError =>
      _submitted ? validatePassword(_password.text) : null;

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_accountError != null || _passwordError != null) return;

    setState(() => _loading = true);
    try {
      final result = await ref
          .read(fenglingApiProvider)
          .login(username: _account.text.trim(), password: _password.text);
      await ref.read(authSessionProvider).save(result);
      if (!mounted) return;
      // 登录页只会被「去登录」push 出来：登录成功就 pop 回原页面（详情页/群列表），
      // 根路由不再切页，AuthGate 只重建外壳，不清导航栈。
      Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openRegister() =>
      prism.BaseNavigator.push(context, const RegisterPage());

  Future<void> _forgotPassword() async {
    // 重置成功会把邮箱带回来，直接填进账号框，省一次输入。
    final email = await prism.BaseNavigator.push<String>(
      context,
      const ForgotPasswordPage(),
    );
    if (!mounted || email == null || email.isEmpty) return;
    setState(() {
      _account.text = email;
      _submitted = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final sessionMessage = ref.watch(authSessionProvider).message;
    final message = _error ?? sessionMessage;
    final registerEnabled = ServerConfig.config.register.enabled;
    return prism.PrismScaffold(
      bar: const PageBar(title: '登录'),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            const SizedBox(height: AppSpacing.lg),
            Text(
              ServerConfig.displayName,
              style: prism.AppTextStyle.title1
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              '登录后同步头像、昵称与收藏；游客也能浏览软件库。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (message != null && message.isNotEmpty) AuthErrorBanner(message),
            // prism 的填充输入：无描边、超椭圆，聚焦时是 2dp 主色环。
            prism.FilledInputTheme(
              child: Column(
                children: [
                  prism.TextField(
                    controller: _account,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: prism.InputDecoration(
                      hintText: '用户名或邮箱',
                      errorText: _accountError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _password,
                    hint: '密码',
                    errorText: _passwordError,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: prism.FilledButton(
                onPressed: _loading ? null : _submit,
                child: Text(_loading ? '登录中…' : '登录'),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (registerEnabled)
                  prism.TextButton(
                    onPressed: _loading ? null : _openRegister,
                    child: const Text('注册新账号'),
                  )
                else
                  Text(
                    '注册暂未开放',
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                prism.TextButton(
                  onPressed: _loading ? null : _forgotPassword,
                  child: const Text('忘记密码？'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
