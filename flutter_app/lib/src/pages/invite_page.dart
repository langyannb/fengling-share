import 'package:flutter/services.dart' show Clipboard, ClipboardData, TextCapitalization, TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import '../auth/require_auth.dart';
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../browse/widgets/dialogs.dart' show messageOf, showMessage;
import '../design/components/states.dart';
import '../design/motion/format_count.dart';
import '../models/rewards.dart';
import '../points/points_providers.dart';
import '../points/rewards_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

Future<void> openInvitePage(BuildContext context, WidgetRef ref) async {
  final ok = await requireSignIn(context, ref, action: '查看邀请');
  if (!ok || !context.mounted) return;
  await prism.BaseNavigator.push(context, const InvitePage());
}

class InvitePage extends ConsumerStatefulWidget {
  const InvitePage({super.key});

  @override
  ConsumerState<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends ConsumerState<InvitePage> {
  final _code = TextEditingController();
  bool _binding = false;
  bool _bound = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _copy(String code) async {
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    prism.BannerHost.maybeOf(
      context,
    )?.show('邀请码已复制', level: prism.BannerLevel.success);
  }

  Future<void> _bind() async {
    final code = _code.text.trim();
    if (code.length < 6) {
      await showMessage(context, title: '邀请码不对', message: '请输入 6–12 位邀请码。');
      return;
    }
    setState(() => _binding = true);
    try {
      final result = await ref.read(fenglingApiProvider).inviteBind(code);
      if (!mounted) return;
      setState(() {
        _bound = true;
        _code.clear();
      });
      ref.invalidate(inviteInfoProvider);
      ref.invalidate(pointsProvider);
      prism.BannerHost.maybeOf(context)?.show(
        '绑定成功，获得 ${result.inviteePoints} 积分',
        level: prism.BannerLevel.success,
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '绑定失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _binding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authSessionProvider).isSignedIn;
    final info = ref.watch(inviteInfoProvider);
    return prism.PrismScaffold(
      bar: PageBar(title: '邀请好友', leading: PageBar.back(context)),
      body: PageBody(
        child: !signedIn
            ? ListView(
                padding: const EdgeInsets.all(AppSpacing.page),
                children: const [
                  SignInHint(message: '登录后查看邀请码和邀请记录。', action: '查看邀请'),
                ],
              )
            : info.when(
                loading: () => const _InviteSkeleton(),
                error: (error, _) => Padding(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  child: SizedBox(
                    height: 320,
                    child: ErrorState(
                      message: messageOf(error),
                      onRetry: () => ref.invalidate(inviteInfoProvider),
                    ),
                  ),
                ),
                data: _content,
              ),
      ),
    );
  }

  Widget _content(InviteInfo info) {
    final scheme = prism.Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.xl,
      ),
      children: [
        GlassSurface(
          layer: AppGlassLayer.glass,
          radius: AppRadii.card,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '我的邀请码',
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                info.inviteCode.isEmpty ? '—' : info.inviteCode,
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.display
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.primary, letterSpacing: 2),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      label: '已邀请',
                      value: '${info.invitedCount} 人',
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      label: '累计积分',
                      value: formatCount(info.totalPoints),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              prism.FilledButton(
                onPressed: () => _copy(info.inviteCode),
                child: const Text('复制邀请码'),
              ),
            ],
          ),
        ),
        if (!_bound) ...[
          const SizedBox(height: AppSpacing.md),
          GlassSurface(
            layer: AppGlassLayer.glass,
            radius: AppRadii.card,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '补填邀请码',
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  '注册 7 天内可绑定一次，绑定后双方都有积分。',
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: prism.TextField(
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _bind(),
                        decoration: const prism.InputDecoration(
                          hintText: '6–12 位邀请码',
                          isDense: true,
                          filled: false,
                          border: prism.NoInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    prism.FilledButton(
                      onPressed: _binding ? null : _bind,
                      child: Text(_binding ? '绑定中…' : '绑定'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.section),
        SectionTitle(
          '邀请记录',
          trailing: info.recent.isEmpty ? null : '${info.recent.length} 条',
        ),
        if (info.recent.isEmpty)
          const SizedBox(
            height: 220,
            child: EmptyState(
              label: '还没有邀请记录',
              description: '把邀请码发给朋友，注册后会自动记在这里。',
            ),
          )
        else
          prism.generateGroup([
            for (final record in info.recent)
              prism.DecorationListItem(
                title: Text(
                  record.nickname.trim().isEmpty
                      ? record.username
                      : record.nickname,
                ),
                subtitle: Text(record.createdAt),
                trailing: Text(
                  '+${formatCount(record.points)}',
                  style: prism.AppTextStyle.body
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ),
          ]),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: prism.AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
      ],
    );
  }
}

class _InviteSkeleton extends StatelessWidget {
  const _InviteSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppSpacing.page),
    children: const [
      prism.Card(
        inert: true,
        padding: EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            prism.SkeletonText(width: 100),
            SizedBox(height: AppSpacing.sm),
            prism.SkeletonPill(width: 200, height: 40),
            SizedBox(height: AppSpacing.md),
            prism.SkeletonText(width: 220),
          ],
        ),
      ),
    ],
  );
}
