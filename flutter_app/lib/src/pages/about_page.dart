import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../config/legacy_migration.dart';
import '../realtime/realtime_providers.dart';
import '../site/site_providers.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 关于：读 `version` / `notice_get` / `about_config_get` 三个只读配置，
/// 外加 M4-3 本地迁移状态（只读，便于用户支持时排查）。
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(siteInfoProvider);
    final migration = ref
        .watch(sharedPreferencesProvider)
        .getString(LegacyMigration.keySummary);
    return prism.PrismScaffold(
      bar: PageBar(title: '关于', leading: PageBar.back(context)),
      body: PageBody(
        child: info.when(
          loading: () => const _AboutSkeleton(),
          error: (error, _) => BrowseErrorView(
            message: messageOf(error),
            onRetry: () => ref.invalidate(siteInfoProvider),
          ),
          data: (data) => _AboutBody(data: data, migrationSummary: migration),
        ),
      ),
    );
  }
}

class _AboutBody extends StatelessWidget {
  const _AboutBody({required this.data, this.migrationSummary});

  final SiteInfo data;
  final String? migrationSummary;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final version = data.version;
    final notice = data.notice;
    final about = data.about;
    final noticeText = _plainText(notice.content);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        AppSpacing.xl,
      ),
      children: [
        Text(
          '风铃分享',
          style: prism.AppTextStyle.title1
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          '软件分享库 · Flutter 客户端',
          style: prism.AppTextStyle.footnote
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        if (about.bannerText.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            about.bannerText,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
        ],
        if (about.bannerSub.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            about.bannerSub,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionTitle('版本'),
        _InfoRow(label: '最新版本', value: version.version),
        if (version.releaseDate != null && version.releaseDate!.isNotEmpty)
          _InfoRow(label: '发布日期', value: version.releaseDate!),
        if (version.updateLog.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            version.updateLog,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (noticeText.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('公告'),
          Text(
            noticeText,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionTitle('旧版数据迁移'),
        _InfoRow(label: '状态', value: migrationSummary ?? '未运行'),
        const SizedBox(height: AppSpacing.lg),
        const SectionTitle('联系我们'),
        if (about.qqGroup.trim().isNotEmpty)
          _InfoRow(label: 'QQ 群', value: about.qqGroup),
        if (about.qqChannel.trim().isNotEmpty)
          _InfoRow(label: 'QQ 频道', value: about.qqChannel),
        if (about.website.trim().isNotEmpty)
          _InfoRow(label: '官网', value: about.website),
        if (about.github.trim().isNotEmpty)
          _InfoRow(label: 'GitHub', value: about.github),
        if (about.feedback.trim().isNotEmpty)
          _InfoRow(label: '反馈', value: about.feedback),
        if (about.donate.trim().isNotEmpty)
          _InfoRow(label: '捐赠', value: about.donate),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '本页内容来自服务端配置，只读；管理员在后台修改后重新进入即可看到。',
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  /// 公告是 HTML（服务端按富文本存），这里只取纯文本展示，不做渲染。
  static String _plainText(String html) => html
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'&[a-zA-Z#0-9]+;'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: prism.AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutSkeleton extends StatelessWidget {
  const _AboutSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: const [
        prism.SkeletonText(width: 160),
        SizedBox(height: AppSpacing.md),
        prism.SkeletonText(width: 240),
        SizedBox(height: AppSpacing.sm),
        prism.SkeletonText(width: 200),
        SizedBox(height: AppSpacing.lg),
        prism.SkeletonPill(width: double.infinity, height: 96),
      ],
    );
  }
}
