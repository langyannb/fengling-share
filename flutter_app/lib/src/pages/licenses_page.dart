import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/browse_states.dart';
import '../design/components/app_card.dart';
import '../design/components/states.dart';
import '../design/tokens.dart';
import 'page_bar.dart';

/// 直接依赖与许可（以「许可证全文」页里 Flutter 收集到的原文为准）。
///
/// 只列 pubspec.yaml 里直接声明的包；传递依赖由 [LicenseRegistry] 自动汇总，
/// 不在这里手抄一遍。
const _packages = <(String, String)>[
  ('prism_ui', 'GPL-3.0'),
  ('libmonet', 'MIT'),
  ('liquidum', 'MIT'),
  ('liquid_glass_widgets', 'MIT'),
  ('flutter_riverpod', 'MIT'),
  ('shared_preferences', 'BSD-3-Clause'),
  ('freezed_annotation', 'MIT'),
  ('http', 'BSD-3-Clause'),
  ('cached_network_image', 'MIT'),
  ('flutter_cache_manager', 'MIT'),
  ('webview_flutter', 'BSD-3-Clause'),
  ('url_launcher', 'BSD-3-Clause'),
  ('image_picker', 'BSD-3-Clause'),
  ('video_player', 'BSD-3-Clause'),
  ('cupertino_icons', 'MIT'),
];

/// 开源许可：项目自身 GPL-3.0 声明 + 直接依赖清单 + 依赖许可证全文。
///
/// 全文不打包进 assets：仓库根目录的 LICENSE / NOTICE 是权威来源，运行时用
/// Flutter 的 [LicenseRegistry] 汇总各包声明，避免手抄一份会过期的副本。
class LicensesPage extends StatelessWidget {
  const LicensesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(title: '开源许可', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '风铃分享 Flutter 客户端',
                    style: prism.AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'GNU General Public License v3.0',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '本仓库整体以 GPL-3.0 发布：可以自由使用、修改与再分发，'
                    '但衍生作品必须以同一许可开源，且不提供担保。'
                    '许可全文见仓库根目录 LICENSE，第三方组件声明见 NOTICE：'
                    'github.com/langyannb/fengling-share',
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.section),
            const SectionTitle('第三方依赖'),
            AppCard(
              child: Column(
                children: [
                  for (final (index, entry) in _packages.indexed) ...[
                    if (index > 0) const prism.Divider(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.$1,
                            style: prism.AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: scheme.onSurface),
                          ),
                        ),
                        Text(
                          entry.$2,
                          style: prism.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.section),
            const SectionTitle('许可证全文'),
            Text(
              'Flutter 会收集所有依赖包随包附带的许可证声明，点开即可查看原文。',
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: prism.TonalButton(
                label: '查看全部许可证',
                onPressed: () => prism.BaseNavigator.push(
                  context,
                  const _LicenseTextsPage(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LicenseTextsPage extends StatefulWidget {
  const _LicenseTextsPage();

  @override
  State<_LicenseTextsPage> createState() => _LicenseTextsPageState();
}

class _LicenseTextsPageState extends State<_LicenseTextsPage> {
  late Future<List<LicenseEntry>> _licenses;

  @override
  void initState() {
    super.initState();
    _licenses = LicenseRegistry.licenses.toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(title: '许可证全文', leading: PageBar.back(context)),
      body: PageBody(
        child: FutureBuilder<List<LicenseEntry>>(
          future: _licenses,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ErrorState(
                message: '读取许可证失败：${snapshot.error}',
                onRetry: () => setState(() {
                  _licenses = LicenseRegistry.licenses.toList();
                }),
              );
            }
            final entries = snapshot.data;
            if (entries == null) {
              return ListView(
                padding: const EdgeInsets.all(AppSpacing.page),
                children: const [
                  prism.SkeletonPill(width: double.infinity, height: 96),
                  SizedBox(height: AppSpacing.card),
                  prism.SkeletonPill(width: double.infinity, height: 96),
                ],
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.xl,
              ),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final text = entry.paragraphs
                    .map((paragraph) => paragraph.text)
                    .join('\n\n');
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.card),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.packages.join(', '),
                          style: prism.AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onSurface),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          text,
                          style: prism.AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
