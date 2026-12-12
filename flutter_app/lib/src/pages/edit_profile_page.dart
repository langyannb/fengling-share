import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../auth/auth_validators.dart';
import '../auth/widgets/auth_ui.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show showMessage;
import '../models/user.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 编辑昵称 / 简介。标签只有管理员能改（契约没有普通用户改 tags 的接口），这里只读。
class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage({super.key, required this.user});

  final User user;

  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends ConsumerState<EditProfilePage> {
  late final TextEditingController _nickname = TextEditingController(
    text: widget.user.nickname,
  );
  late final TextEditingController _bio = TextEditingController(
    text: widget.user.bio,
  );

  // FlClash 的表单：昵称 next → 简介，简介 done → 保存。
  final _nicknameFocus = FocusNode();
  final _bioFocus = FocusNode();
  bool _submitted = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nicknameFocus.dispose();
    _bioFocus.dispose();
    _nickname.dispose();
    _bio.dispose();
    _bioFocus.dispose();
    super.dispose();
  }

  String? get _nicknameError =>
      _submitted ? validateNickname(_nickname.text) : null;
  String? get _bioError => _submitted ? validateBio(_bio.text) : null;

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_nicknameError != null || _bioError != null) return;

    setState(() => _saving = true);
    try {
      final user = await ref
          .read(fenglingApiProvider)
          .updateUser(nickname: _nickname.text.trim(), bio: _bio.text.trim());
      await ref.read(authSessionProvider).updateUser(user);
      if (!mounted) return;
      Navigator.of(context).maybePop();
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
      // 保存放栏里（FlClash FormPage 的 confirmationAction）：跑的时候按钮
      // 变 ActivityIndicator 并禁用，不再在页底压一颗大按钮。
      bar: PageBar(
        title: '编辑资料',
        leading: PageBar.back(context),
        actions: [
          PageBar.action(
            context,
            glyph: Glyphs.check,
            tooltip: _saving ? '保存中…' : '保存',
            isLoading: _saving,
            onPressed: _save,
          ),
        ],
      ),
      body: PageBody(
        child: ListView(
          padding: authFormPadding(context),
          children: [
            if (_error != null) AuthErrorBanner(_error!),
            // prism 的填充输入：无描边、超椭圆，聚焦时是 2dp 主色环。
            // 简介是多行框，圆角收到 24 才不会变成一根竖着的胶囊。
            prism.FilledInputTheme(
              borderRadius: prism.AppRadius.xl,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '昵称',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  prism.TextField(
                    controller: _nickname,
                    focusNode: _nicknameFocus,
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => _bioFocus.requestFocus(),
                    decoration: prism.InputDecoration(
                      hintText: '昵称（最多 20 字）',
                      errorText: _nicknameError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    '简介',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  prism.TextField(
                    controller: _bio,
                    focusNode: _bioFocus,
                    maxLines: 4,
                    maxLength: 100,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    decoration: prism.InputDecoration(
                      hintText: '简介（最多 100 字）',
                      errorText: _bioError,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              '标签',
              style: prism.AppTextStyle.headline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (widget.user.tags.isEmpty)
              Text(
                '暂无标签。标签由管理员设置，客户端没有普通用户改标签的接口。',
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              )
            else
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final tag in widget.user.tags)
                    prism.Chip(label: tag, selected: true),
                  prism.Chip(
                    label: '+ 申请标签',
                    onPressed: () => showMessage(
                      context,
                      title: '标签由管理员设置',
                      message: '当前版本没有修改标签的接口，请联系管理员或在群公告反馈。',
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
