import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/pan_type.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/pan_link.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';
import 'web_page.dart';

/// 详情页：截图、整合包/子包、网盘链接（link_click）、和谐反馈入口。
class AppDetailPage extends ConsumerWidget {
  const AppDetailPage({super.key, required this.appId});

  final int appId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(appDetailProvider(appId));
    final app = detail.asData?.value.app;
    return prism.PrismScaffold(
      bar: PageBar(
        title: app?.name ?? '软件详情',
        leading: PageBar.back(context),
      ),
      body: PageBody(
        child: detail.when(
          loading: () => const _DetailSkeleton(),
          error: (error, _) => BrowseErrorView(
            message: messageOf(error),
            onRetry: () => ref.invalidate(appDetailProvider(appId)),
          ),
          data: (data) => _DetailBody(detail: data, ref: ref),
        ),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.detail, required this.ref});

  final AppDetail detail;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final app = detail.app;
    final scheme = prism.Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        96,
      ),
      children: [
        _Header(app: app),
        if (app.screenshots.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('截图'),
          SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: app.screenshots.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
              itemBuilder: (context, index) => RemoteImage(
                url: app.screenshots[index],
                width: 124,
                height: 220,
                radius: AppRadii.md,
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionTitle('介绍'),
        Text(
          (app.description ?? '').trim().isEmpty
              ? '这个软件还没有写介绍。'
              : app.description!.trim(),
          style: prism.AppTextStyle.callout
              .of(context)
              .copyWith(color: scheme.onSurface),
        ),
        if (detail.parentPack != null) ...[
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('所属整合包'),
          prism.Card(
            padding: EdgeInsets.zero,
            onPressed: () => prism.BaseNavigator.push(
              context,
              AppDetailPage(appId: detail.parentPack!.id),
            ),
            child: prism.ListRow(
              leading: SizedBox.square(
                dimension: 44,
                child: RemoteImage(url: detail.parentPack!.icon),
              ),
              title: Text(
                detail.parentPack!.name,
                style: prism.AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              subtitle: Text(
                '整合包 · 这里是其中的一个子项',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              trailing: GlyphIcon(
                Glyphs.chevronForward,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        if (detail.packItems.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          SectionTitle('整合包子项', trailing: '${detail.packItems.length} 个'),
          for (final item in detail.packItems)
            _PackItemRow(item: item),
        ],
        const SizedBox(height: AppSpacing.lg),
        SectionTitle('下载', trailing: '${detail.panLinks.length} 个链接'),
        if (detail.panLinks.isEmpty)
          Text(
            '暂时没有可用的下载链接，可以用下面的「反馈和谐」告诉我们。',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          )
        else
          for (final link in detail.panLinks)
            _PanLinkCard(link: link, appName: app.name),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Text(
                '下载次数来自链接点击统计；链接失效请反馈。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            prism.TonalButton(
              label: '反馈和谐',
              size: prism.TonalButtonSize.compact,
              onPressed: () => _reportHarm(
                context,
                ref: ref,
                appId: app.id,
                appName: app.name,
              ),
            ),
          ],
        ),
        if (app.updatedAt.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '更新于 ${app.updatedAt}',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.app});

  final AppItem app;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = [
      if (app.version.isNotEmpty) 'v${app.version}',
      if ((app.categoryName ?? '').isNotEmpty) app.categoryName!,
      if (app.downloadCount > 0) '${app.downloadCount} 次下载',
      if (app.rating > 0) '评分 ${app.rating.toStringAsFixed(1)}',
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox.square(
          dimension: 72,
          child: RemoteImage(url: app.icon, radius: AppRadii.md),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      app.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.title2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                  ),
                  if (app.isNew == 1)
                    Padding(
                      padding: const EdgeInsets.only(left: AppSpacing.xs),
                      child: prism.Chip(label: '新', selected: true),
                    ),
                ],
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  meta,
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (app.packageName.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  app.packageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PackItemRow extends StatelessWidget {
  const _PackItemRow({required this.item});

  final PackItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: prism.Card(
        padding: EdgeInsets.zero,
        onPressed: () => prism.BaseNavigator.push(
          context,
          AppDetailPage(appId: item.id),
        ),
        child: prism.ListRow(
          leading: SizedBox.square(
            dimension: 44,
            child: RemoteImage(url: item.icon),
          ),
          title: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          subtitle: Text(
            [
              if (item.version.isNotEmpty) 'v${item.version}',
              if (item.downloadCount > 0) '${item.downloadCount} 次下载',
            ].join(' · '),
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          trailing: Text(
            '查看',
            style: prism.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: scheme.primary),
          ),
        ),
      ),
    );
  }
}

/// 一条网盘链接：点整行走 link_click → 内置浏览器；右侧复制提取码。
class _PanLinkCard extends ConsumerStatefulWidget {
  const _PanLinkCard({required this.link, required this.appName});

  final PanLink link;
  final String appName;

  @override
  ConsumerState<_PanLinkCard> createState() => _PanLinkCardState();
}

class _PanLinkCardState extends ConsumerState<_PanLinkCard> {
  bool _busy = false;
  bool _copied = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final target = await ref
          .read(fenglingApiProvider)
          .linkClick(widget.link.id);
      if (!mounted) return;
      await prism.BaseNavigator.push(
        context,
        WebPage(
          url: target.url.isNotEmpty ? target.url : widget.link.url,
          password: target.password.isNotEmpty
              ? target.password
              : widget.link.password,
          title: panDisplayName(widget.link.panType, widget.link.label),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(
        context,
        title: '打不开链接',
        message: messageOf(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.link.password));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final link = widget.link;
    final name = panDisplayName(link.panType, link.label);
    final accent = panAccent(scheme, link.panType);
    final password = link.password.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: prism.Card(
        padding: EdgeInsets.zero,
        onPressed: _busy ? null : _open,
        child: prism.ListRow(
          leading: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadii.sm),
            ),
            child: Icon(
              CupertinoIcons.cloud_download_fill,
              size: 20,
              color: accent,
            ),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          subtitle: Text(
            password.isEmpty ? '点击打开网盘链接' : '提取码 $password',
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          trailing: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: Center(child: prism.ActivityIndicator(size: 18)),
                )
              : password.isEmpty
                  ? GlyphIcon(
                      Glyphs.chevronForward,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    )
                  : prism.TonalButton(
                      label: _copied ? '已复制' : '复制',
                      size: prism.TonalButtonSize.compact,
                      glyph: Glyphs.copy,
                      onPressed: _copy,
                    ),
        ),
      ),
    );
  }
}

Future<void> _reportHarm(
  BuildContext context, {
  required WidgetRef ref,
  required int appId,
  required String appName,
}) async {
  final content = await prism.showFloatingDialog<String>(
    context: context,
    child: const _HarmReportDialog(),
  );
  if (content == null || !context.mounted) return;
  if (content.isEmpty) {
    await showMessage(context, title: '还没写内容', message: '写一句哪里被和谐了再提交。');
    return;
  }
  try {
    await ref
        .read(fenglingApiProvider)
        .harmReport(content: content, appId: appId, appName: appName);
    if (!context.mounted) return;
    await showMessage(context, title: '已提交', message: '谢谢反馈，管理员会尽快处理。');
  } catch (error) {
    if (!context.mounted) return;
    await showMessage(context, title: '提交失败', message: messageOf(error));
  }
}

class _HarmReportDialog extends StatefulWidget {
  const _HarmReportDialog();

  @override
  State<_HarmReportDialog> createState() => _HarmReportDialogState();
}

class _HarmReportDialogState extends State<_HarmReportDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return prism.AlertDialog(
      title: '反馈和谐',
      hasFields: true,
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('提交'),
        ),
      ],
      child: prism.TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        maxLength: 500,
        decoration: const prism.InputDecoration(
          hintText: '哪里被和谐了？比如链接失效、内容不符',
        ),
      ),
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: const [
        Row(
          children: [
            prism.SkeletonPill(width: 72, height: 72),
            SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  prism.SkeletonText(width: 160),
                  SizedBox(height: AppSpacing.xs),
                  prism.SkeletonText(width: 100),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: AppSpacing.lg),
        prism.SkeletonPill(width: double.infinity, height: 220),
        SizedBox(height: AppSpacing.lg),
        BrowseSkeleton(rows: 3),
      ],
    );
  }
}
