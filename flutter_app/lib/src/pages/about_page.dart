import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../config/app_info.dart';
import '../config/legacy_migration.dart';
import '../design/components/settings_group.dart';
import '../design/components/skeleton_group.dart';
import '../design/tokens.dart';
import '../models/auth.dart';
import '../models/contributor.dart';
import '../realtime/realtime_providers.dart';
import '../site/site_providers.dart';
import 'licenses_page.dart';
import 'page_bar.dart';
import 'settings_sections.dart';
import 'web_page.dart';

/// 关于：应用信息、更新、链接、许可、贡献者与旧版迁移状态。
///
/// 版本/公告/联系配置来自服务端三个只读接口；投稿人来自 `contributors`，
/// 取不到就静态列上游项目，不把整页拖进错误态。
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  static const repository = 'https://github.com/langyannb/fengling-share';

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

  static String _webUrl(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return text;
    if (text.contains('://')) return text;
    return text.contains('.') ? 'https://$text' : text;
  }

  static void _open(BuildContext context, String url, String title) {
    final uri = Uri.tryParse(_webUrl(url));
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      unawaited(
        showMessage(
          context,
          title: '链接不可用',
          message: '服务端还没有配置这个地址。',
        ),
      );
      return;
    }
    prism.BaseNavigator.push(
      context,
      WebPage(url: _webUrl(url), title: title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final about = data.about;
    final noticeText = _plainText(data.notice.content);
    final website = about.website.trim().isEmpty
        ? AboutPage.repository
        : about.website.trim();
    final feedback = about.feedback.trim().isEmpty
        ? '${AboutPage.repository}/issues'
        : about.feedback.trim();
    final community = <(IconData, String, String)>[
      if (about.qqGroup.trim().isNotEmpty)
        (CupertinoIcons.person_2, 'QQ 群', about.qqGroup.trim()),
      if (about.qqChannel.trim().isNotEmpty)
        (CupertinoIcons.chat_bubble_2, 'QQ 频道', about.qqChannel.trim()),
      if (about.donate.trim().isNotEmpty)
        (CupertinoIcons.gift, '捐赠', about.donate.trim()),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      children: [
        _AboutHero(about: about),
        const SizedBox(height: AppSpacing.section),
        VersionSection(initial: data.version),
        const SizedBox(height: AppSpacing.section),
        SettingsGroup(
          title: '链接',
          children: [
            SettingsRow(
              icon: CupertinoIcons.globe,
              title: '项目主页',
              subtitle: website.replaceFirst(RegExp(r'^https?://'), ''),
              subtitleMaxLines: 1,
              onTap: () => _open(context, website, '项目主页'),
            ),
            SettingsRow(
              icon: CupertinoIcons.tags,
              title: '源码仓库',
              subtitle: 'github.com/langyannb/fengling-share',
              subtitleMaxLines: 1,
              onTap: () => _open(context, AboutPage.repository, '源码仓库'),
            ),
            SettingsRow(
              icon: CupertinoIcons.chat_bubble_text,
              title: '问题反馈',
              subtitle: feedback.replaceFirst(RegExp(r'^https?://'), ''),
              subtitleMaxLines: 1,
              onTap: () => _open(context, feedback, '问题反馈'),
            ),
          ],
        ),
        if (community.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.section),
          SettingsGroup(
            title: '社区',
            children: [
              for (final (icon, title, value) in community)
                SettingsRow(
                  icon: icon,
                  title: title,
                  value: value,
                  showChevron: false,
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.section),
        SettingsGroup(
          title: '开源许可',
          children: [
            SettingsRow(
              icon: CupertinoIcons.doc_text,
              title: 'GPL-3.0 许可全文',
              subtitle: '本客户端整体以 GPL-3.0 发布',
              onTap: () => prism.BaseNavigator.push(
                context,
                const LicensesPage(),
              ),
            ),
            SettingsRow(
              icon: CupertinoIcons.square_stack,
              title: '第三方组件',
              subtitle: 'prism_ui、Flutter 及依赖的许可证声明',
              onTap: () => prism.BaseNavigator.push(
                context,
                const LicensesPage(),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.section),
        const _ContributorsGroup(),
        if (noticeText.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.section),
          const SectionTitle('公告'),
          Text(
            noticeText,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
        ],
        const SizedBox(height: AppSpacing.section),
        SettingsGroup(
          title: '旧版数据迁移',
          children: [
            SettingsRow(
              icon: CupertinoIcons.arrow_right_arrow_left,
              title: '迁移状态',
              subtitle: migrationSummary ?? '未运行',
              showChevron: false,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '只读：迁移在启动时跑一次，失败会自动重试；这里只展示最近一次结果，'
          '方便反馈问题时核对。',
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.section),
        Center(
          child: Text(
            '风铃分享 Flutter 版 · GPL-3.0',
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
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

class _AboutHero extends StatelessWidget {
  const _AboutHero({required this.about});

  final AboutConfig about;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final description = about.bannerSub.trim().isEmpty
        ? '软件分享库 · Flutter 客户端'
        : about.bannerSub.trim();
    return Column(
      children: [
        Container(
          width: 96,
          height: 96,
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: prism.SurfaceScope.of(context).next.colorOf(scheme),
            shape: prism.AppShape.xl.copyWith(
              side: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          child: Image.asset(
            'assets/app_icon.webp',
            width: 68,
            height: 68,
            filterQuality: FilterQuality.high,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '风铃分享',
          style: prism.AppTextStyle.title2
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          description,
          textAlign: TextAlign.center,
          style: prism.AppTextStyle.subheadline
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.center,
          children: [
            _Pill(
              label: 'v$appVersionName',
              color: scheme.primary,
              foreground: scheme.onPrimary,
            ),
            _Pill(
              label: '构建 $appVersionCode',
              color: prism.SurfaceScope.of(context).next.colorOf(scheme),
              foreground: scheme.onSurfaceVariant,
            ),
            _Pill(
              label: 'GPL-3.0',
              color: prism.SurfaceScope.of(context).next.colorOf(scheme),
              foreground: scheme.onSurfaceVariant,
            ),
          ],
        ),
        if (about.bannerText.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            about.bannerText.trim(),
            textAlign: TextAlign.center,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.color,
    required this.foreground,
  });

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: color, shape: prism.AppShape.full),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      child: Text(
        label,
        style: prism.AppTextStyle.caption1
            .of(context, emphasized: true)
            .copyWith(color: foreground),
      ),
    ),
  );
}

class _ContributorsGroup extends ConsumerWidget {
  const _ContributorsGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contributors = ref.watch(contributorsProvider);
    return contributors.when(
      loading: () => const SettingsGroup(
        title: '贡献者',
        children: [
          SettingsRow(
            icon: CupertinoIcons.heart,
            title: '正在加载贡献者…',
            showChevron: false,
          ),
        ],
      ),
      error: (_, _) => const _StaticThanks(),
      data: (items) =>
          items.isEmpty ? const _StaticThanks() : _ContributorRows(items: items),
    );
  }
}

class _ContributorRows extends StatelessWidget {
  const _ContributorRows({required this.items});

  final List<Contributor> items;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return SettingsGroup(
      title: '贡献者',
      children: [
        for (final contributor in items)
          SettingsRow(
            leading: _ContributorAvatar(
              name: contributor.name,
              avatar: contributor.avatar,
            ),
            title: contributor.name.isEmpty ? '匿名投稿' : contributor.name,
            subtitle: contributor.bio.trim().isNotEmpty
                ? contributor.bio.trim()
                : contributor.appNames.isEmpty
                ? '投稿与整理'
                : '投稿：${contributor.appNames.join('、')}',
            trailing: contributor.appNames.isEmpty
                ? null
                : Text(
                    '${contributor.appNames.length} 个应用',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
            showChevron: false,
          ),
      ],
    );
  }
}

class _ContributorAvatar extends StatelessWidget {
  const _ContributorAvatar({required this.name, required this.avatar});

  final String name;
  final String avatar;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '铃' : name.trim().substring(0, 1);
    return ClipOval(
      child: SizedBox.square(
        dimension: 36,
        child: RemoteImage(
          url: avatar,
          width: 36,
          height: 36,
          radius: 18,
          fallback: _FallbackAvatar(initial: initial),
        ),
      ),
    );
  }
}

class _FallbackAvatar extends StatelessWidget {
  const _FallbackAvatar({required this.initial});

  final String initial;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.center,
      color: scheme.secondaryContainer,
      child: Text(
        initial,
        style: prism.AppTextStyle.caption1
            .of(context, emphasized: true)
            .copyWith(color: scheme.onSecondaryContainer),
      ),
    );
  }
}

/// 贡献者接口不可用时静态列上游，页面不空着也不进错误态。
class _StaticThanks extends StatelessWidget {
  const _StaticThanks();

  @override
  Widget build(BuildContext context) => const SettingsGroup(
    title: '致谢',
    children: [
      SettingsRow(
        icon: CupertinoIcons.square_stack_3d_up,
        title: 'prism_ui',
        subtitle: '界面基础库 · chen08209 · GPL-3.0',
        showChevron: false,
      ),
      SettingsRow(
        icon: CupertinoIcons.paintbrush,
        title: 'FlClash',
        subtitle: '视觉与交互参考 · concord-net · GPL-3.0',
        showChevron: false,
      ),
      SettingsRow(
        icon: CupertinoIcons.hammer,
        title: 'Flutter',
        subtitle: '客户端运行时 · flutter.dev · BSD-3-Clause',
        showChevron: false,
      ),
    ],
  );
}

class _AboutSkeleton extends StatelessWidget {
  const _AboutSkeleton();

  @override
  Widget build(BuildContext context) => const SkeletonGroup(header: true, rows: 3);
}
