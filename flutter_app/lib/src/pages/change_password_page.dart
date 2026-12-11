import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_validators.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 修改密码（user_password，需要原密码）。
class ChangePasswordPage extends ConsumerStatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _submitted = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? get _oldError => _submitted ? validateOldPassword(_old.text) : null;
  String? get _newError => _submitted ? validatePassword(_new.text) : null;
  String? get _confirmError =>
      _submitted ? validateConfirm(_new.text, _confirm.text) : null;

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_oldError != null || _newError != null || _confirmError != null) {
      return;
    }

    setState(() => _saving = true);
    try {
      await ref
          .read(fenglingApiProvider)
          .changePassword(oldPassword: _old.text, newPassword: _new.text);
      if (!mounted) return;
      await showMessage(context, title: '密码已修改', message: '下次登录请使用新密码。');
      if (mounted) Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(title: '修改密码', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            Text(
              '修改后当前设备不会退出登录；其它设备上的旧会话不受影响。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_error != null) AuthErrorBanner(_error!),
            // prism 的填充输入：无描边、超椭圆，聚焦时是 2dp 主色环。
            prism.FilledInputTheme(
              child: Column(
                children: [
                  PasswordField(
                    controller: _old,
                    hint: '原密码',
                    errorText: _oldError,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _new,
                    hint: '新密码（至少 6 位）',
                    errorText: _newError,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PasswordField(
                    controller: _confirm,
                    hint: '再输入一次新密码',
                    errorText: _confirmError,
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
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? '保存中…' : '保存新密码'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
