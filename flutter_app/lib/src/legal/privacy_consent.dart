import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../realtime/realtime_providers.dart';
import '../theme/tokens.dart';
import 'privacy_policy.dart';

/// 用户已同意的政策版本。首次启动（或政策版本升级后）没有这个值就会先看到
/// 同意页；同意后写入，之后启动直接进入 [PrivacyConsentGate.child]。
const privacyConsentPrefsKey = 'privacy_policy_accepted_version';

/// 首次启动的政策同意门。
///
/// 不做成弹窗：它是启动时的一整页，用户可以选择「暂不同意」，随后进入受限说明页，
/// 从那里可以重新阅读政策、重新同意，或退出 App。未同意时不会构建 [child]，
/// 因此登录、注册、群组、私信这些需要账号的功能天然不可用。
class PrivacyConsentGate extends ConsumerStatefulWidget {
  const PrivacyConsentGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PrivacyConsentGate> createState() => _PrivacyConsentGateState();
}

class _PrivacyConsentGateState extends ConsumerState<PrivacyConsentGate> {
  late int _acceptedVersion;
  bool _declined = false;

  @override
  void initState() {
    super.initState();
    _acceptedVersion =
        ref.read(sharedPreferencesProvider).getInt(privacyConsentPrefsKey) ??
        0;
  }

  Future<void> _accept() async {
    await ref
        .read(sharedPreferencesProvider)
        .setInt(privacyConsentPrefsKey, privacyPolicyVersion);
    if (mounted) setState(() => _acceptedVersion = privacyPolicyVersion);
  }

  void _openPolicy() =>
      prism.BaseNavigator.push(context, const PrivacyPolicyPage());

  @override
  Widget build(BuildContext context) {
    if (_acceptedVersion >= privacyPolicyVersion) return widget.child;
    if (_declined) {
      return _LimitedPage(
        onReview: () => setState(() => _declined = false),
        onAccept: _accept,
      );
    }
    return _ConsentPage(
      onAccept: _accept,
      onDecline: () => setState(() => _declined = true),
      onOpenPolicy: _openPolicy,
    );
  }
}

class _ConsentPage extends StatelessWidget {
  const _ConsentPage({
    required this.onAccept,
    required this.onDecline,
    required this.onOpenPolicy,
  });

  final Future<void> Function() onAccept;
  final VoidCallback onDecline;
  final VoidCallback onOpenPolicy;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.xl,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            Text(
              '欢迎使用风铃分享',
              style: prism.AppTextStyle.title1
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '开始之前，请阅读并同意《隐私政策》。',
              style: prism.AppTextStyle.callout
                  .of(context)
                  .copyWith(color: scheme.onSurface, height: 1.5),
            ),
            const SizedBox(height: AppSpacing.lg),
            _Point(
              title: '我们会收集什么',
              body:
                  '注册用邮箱与验证码、用户名、昵称、加密后的密码；'
                  '你主动填写的简介和上传的头像；群聊与私信的文字、图片和视频；'
                  '「反馈和谐」内容；服务器会记录 IP 与客户端标识用于限流和排障。',
            ),
            const SizedBox(height: AppSpacing.sm),
            _Point(
              title: '用在哪里',
              body: '登录、展示资料、收发消息、发送验证码、防滥用和排查故障；不用于广告，也不出售。',
            ),
            const SizedBox(height: AppSpacing.sm),
            _Point(
              title: '第三方',
              body:
                  '雨云对象存储（头像与群图片/视频）、QQ 邮箱 SMTP（验证码邮件）、'
                  '腾讯 qlogo（QQ 邮箱的默认头像），以及系统下载器与 WebView。',
            ),
            const SizedBox(height: AppSpacing.lg),
            Center(
              child: prism.TextButton(
                onPressed: onOpenPolicy,
                child: const Text('查看《隐私政策》全文'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: prism.TonalButton(
                label: '同意并继续',
                onPressed: onAccept,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: prism.TextButton(
                onPressed: onDecline,
                child: const Text('暂不同意'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              '选择「暂不同意」不会退出本页；你仍可以重新阅读政策，或退出 App。',
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: prism.AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          body,
          style: prism.AppTextStyle.footnote
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant, height: 1.5),
        ),
      ],
    );
  }
}

/// 拒绝后的受限页：不构建主界面，说明哪些功能不可用，并给出重新同意或退出的出口。
class _LimitedPage extends StatelessWidget {
  const _LimitedPage({required this.onReview, required this.onAccept});

  final VoidCallback onReview;
  final Future<void> Function() onAccept;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.page),
          children: [
            const SizedBox(height: AppSpacing.xl),
            Text(
              '尚未同意隐私政策',
              style: prism.AppTextStyle.title2
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '你选择了暂不同意。同意后：不登录也能浏览公开的软件与评论；'
              '登录后才能发表评论、加入群聊、私聊。在同意之前，App 不加载任何内容。',
              style: prism.AppTextStyle.callout
                  .of(context)
                  .copyWith(color: scheme.onSurface, height: 1.5),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: prism.TonalButton(label: '同意并继续', onPressed: onAccept),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: prism.TextButton(
                onPressed: onReview,
                child: const Text('重新阅读隐私政策'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: prism.TextButton(
                onPressed: () => SystemNavigator.pop(),
                child: const Text('退出 App'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
