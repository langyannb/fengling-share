import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../theme/theme_controller.dart';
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
            action: prism.TonalButton(
              label: '打开主题演示（M2）',
              onPressed: () => prism.BaseNavigator.push(
                context,
                ThemeDemoPage(controller: widget.controller),
              ),
            ),
          ),
        ],
      ),
      foot: prism.NavigationBar(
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
    );
  }
}
