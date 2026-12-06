import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../theme/theme_controller.dart';
import 'explore_page.dart';
import 'home_page.dart';
import 'page_bar.dart';
import 'placeholder_page.dart';
import 'profile_page.dart';

/// 应用外壳：四个 tab；群组仍是占位，首页/分类/我的已接真实数据。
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
          PlaceholderPage(
            icon: CupertinoIcons.bubble_left,
            title: '群组',
            message: '频道 / 群聊属于社交链路，M3 之后再做。',
          ),
          ProfilePage(controller: widget.controller),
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
