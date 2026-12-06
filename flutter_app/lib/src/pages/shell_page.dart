import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import '../theme_demo_page.dart';
import 'explore_page.dart';
import 'home_page.dart';
import 'page_bar.dart';
import 'placeholder_page.dart';

/// 应用外壳：四个 tab，只接首页与分类，群组/我的先占位。
/// 页面转场与返回手势由 prism 的 CardPageRoute 负责（BaseNavigator.push）。
class ShellPage extends StatefulWidget {
  const ShellPage({super.key, required this.controller});

  final ThemeController controller;

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  static const _titles = ['风铃分享', '分类', '群组', '我的'];

  int _index = 0;
  final _exploreKey = GlobalKey<ExplorePageState>();

  void _openCategory(int categoryId) {
    setState(() => _index = 1);
    _exploreKey.currentState?.selectCategory(categoryId);
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(title: _titles[_index]),
      body: IndexedStack(
        index: _index,
        children: [
          HomePage(onOpenCategory: _openCategory),
          ExplorePage(key: _exploreKey),
          const PlaceholderPage(
            icon: CupertinoIcons.bubble_left,
            title: '群组',
            message: '频道 / 群聊属于社交链路，M3 之后再做。',
          ),
          PlaceholderPage(
            icon: CupertinoIcons.person_crop_circle,
            title: '我的',
            message: '账号、设置与下载中心还没接；主题演示页可以从这里打开。',
            action: Column(
              children: [
                const _ForceErrorSwitch(),
                const SizedBox(height: AppSpacing.md),
                prism.TonalButton(
                  label: '打开主题演示（M2）',
                  onPressed: () => prism.BaseNavigator.push(
                    context,
                    ThemeDemoPage(controller: widget.controller),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      foot: _NavFoot(
        child: prism.NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (index) => setState(() => _index = index),
          destinations: const [
            prism.NavigationDestination(
              icon: Icon(CupertinoIcons.house_fill),
              label: '首页',
            ),
            prism.NavigationDestination(
              icon: Icon(CupertinoIcons.square_grid_2x2),
              label: '分类',
            ),
            prism.NavigationDestination(
              icon: Icon(CupertinoIcons.bubble_left),
              label: '群组',
            ),
            prism.NavigationDestination(
              icon: Icon(CupertinoIcons.person_crop_circle),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }
}

/// PrismScaffold 的 foot 在 body 的 MediaQuery 里（top padding = bar 高度），
/// NavigationBar 自带的 SafeArea 会把这整段当成状态栏再让一次，于是导航栏被撑高
/// 一百多 dp 并把列表盖住。这里把顶部 padding 去掉，只留底部的系统手势区。
class _NavFoot extends StatelessWidget {
  const _NavFoot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.removePadding(context: context, removeTop: true, child: child);
}

/// 真机截错误态用：打开后所有浏览接口直接抛错，页面走统一的错误态。
class _ForceErrorSwitch extends ConsumerWidget {
  const _ForceErrorSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    final forced = ref.watch(forceErrorProvider);
    return Row(
      children: [
        prism.Switch(
          value: forced,
          onChanged: (value) =>
              ref.read(forceErrorProvider.notifier).enabled = value,
          semanticLabel: '强制错误态',
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            '调试：强制错误态（DEBUG_FORCE_ERROR）',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
