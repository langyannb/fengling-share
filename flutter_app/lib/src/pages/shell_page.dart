import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show SystemChannels, SystemNavigator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/app_dock.dart';
import '../design/components/tab_switch.dart';
import '../social/social_providers.dart';
import '../theme/theme_controller.dart';
import 'explore_page.dart';
import 'groups_page.dart';
import 'home_page.dart';
import 'page_bar.dart';
import 'profile_page.dart';
import 'settings_page.dart';

/// 应用外壳：四个 tab；首页/分类/群组/我的都接真实数据，
/// 页面转场与返回手势由 prism 的 CardPageRoute 负责（BaseNavigator.push）。
class ShellPage extends ConsumerStatefulWidget {
  const ShellPage({super.key, required this.controller});

  final ThemeController controller;

  @override
  ConsumerState<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends ConsumerState<ShellPage> {
  static const _titles = ['风铃分享', '分类', '群组', '我的'];

  int _index = 0;
  final _exploreKey = GlobalKey<ExplorePageState>();

  @override
  Widget build(BuildContext context) {
    // 私聊 + 通知的未读合成一个红点，避免「我的」tab 叠两个红点。
    final unread = combinedUnread(
      ref.watch(pmConversationsProvider).totalUnread,
      ref.watch(notificationsProvider).unread,
    );
    return PopScope(
      // 根页面拦一层返回，逐级回收而不是一次退出：
      // 键盘弹着 → 只收键盘（焦点留着）；搜索框还聚焦 → 只失焦；
      // 分类停在二级列表 → 退回顶级网格；都没东西可收 → 交给系统退 App。
      //
      // 二级分类不是路由，是分类页自己的状态，Navigator 里看不到它，
      // 所以得在这里显式问一次，否则返回会直接被当成「到根了」退出 App。
      // 根路由是首个路由，这段不影响第 3 条。
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (MediaQuery.viewInsetsOf(context).bottom > 0) {
          SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
          return;
        }
        final explore = _exploreKey.currentState;
        if (explore?.searchFocused ?? false) {
          explore?.clearSearchFocus();
          return;
        }
        if (_index == 1 && (explore?.hasCategoryLevel ?? false)) {
          explore?.backToTopCategories();
          return;
        }
        SystemNavigator.pop();
      },
      child: prism.PrismScaffold(
        // 应用名只出现在这一条栏上：首页内容区不再自己写一次标题。
        // 「我的」tab 的设置入口就是这颗齿轮（iOS 的个人页做法），页内不再放按钮。
        bar: PageBar(
          title: _titles[_index],
          actions: _index == 3
              ? [
                  PageBar.action(
                    context,
                    icon: CupertinoIcons.gear,
                    tooltip: '设置',
                    onPressed: () => prism.BaseNavigator.push(
                      context,
                      SettingsPage(controller: widget.controller),
                    ),
                  ),
                ]
              : const [],
        ),
        // 键盘弹起时底栏让位：它浮在内容上，会把分类网格挤到只剩一截。
        footHidden: MediaQuery.viewInsetsOf(context).bottom > 0,
        body: _TabStack(
          index: _index,
          children: [
            const HomePage(),
            ExplorePage(key: _exploreKey),
            const GroupsPage(),
            ProfilePage(controller: widget.controller),
          ],
        ),
        foot: AppDock(
          selectedIndex: _index,
          onSelected: (index) => setState(() => _index = index),
          destinations: [
            const AppDockDestination(
              icon: Icon(CupertinoIcons.house_fill),
              label: '首页',
            ),
            const AppDockDestination(
              icon: Icon(CupertinoIcons.square_grid_2x2),
              label: '分类',
            ),
            const AppDockDestination(
              icon: Icon(CupertinoIcons.bubble_left),
              label: '群组',
            ),
            AppDockDestination(
              icon: const Icon(CupertinoIcons.person_crop_circle),
              label: '我的',
              badge: unread,
            ),
          ],
        ),
      ),
    );
  }
}

/// 四个 tab 都保活，只按「选项卡动画」设置换场（滑动/淡入），
/// 离屏页停 ticker、不参与焦点与读屏。
class _TabStack extends StatelessWidget {
  const _TabStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      TabSwitch(index: index, children: children);
}
