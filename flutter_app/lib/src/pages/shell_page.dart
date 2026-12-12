import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show SystemChannels, SystemNavigator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../config/server_config.dart';
import '../design/components/app_dock.dart';
import '../design/components/tab_switch.dart';
import '../social/social_providers.dart';
import '../theme/theme_controller.dart';
import 'explore_page.dart';
import 'groups_page.dart';
import 'home_page.dart';
import 'page_bar.dart';
import 'profile_page.dart';

/// 应用外壳：四个 tab；首页/分类/群组/我的都接真实数据，
/// 页面转场与返回手势由 prism 的 CardPageRoute 负责（BaseNavigator.push）。
class ShellPage extends ConsumerStatefulWidget {
  const ShellPage({super.key, required this.controller});

  final ThemeController controller;

  @override
  ConsumerState<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends ConsumerState<ShellPage> {
  List<String> get _titles => [
    ServerConfig.displayName,
    '分类',
    '群组',
    '我的',
  ];

  int _index = 0;
  final _exploreKey = GlobalKey<ExplorePageState>();

  @override
  Widget build(BuildContext context) {
    // 群聊 + 私聊的未读归「群组」tab；「我的」只留通知中心，一个红点只在一个地方。
    // 未加入的群也算 unread（服务端给的是公开群），但点不进去，不计入红点。
    final groups = ref.watch(socialGroupsProvider).value;
    final groupUnread = groups == null
        ? 0
        : groups.fold<int>(
            0,
            (sum, group) => group.joined ? sum + group.unread : sum,
          );
    final chatUnread = combinedUnread(
      ref.watch(pmConversationsProvider).totalUnread,
      groupUnread,
    );
    // 页头标题跟随「群组 / 私聊」分段。
    final title = _index == 2
        ? (ref.watch(groupsSegmentProvider) == 1 ? '私聊' : '群组')
        : _titles[_index];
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
        // 「我的」页内已有「编辑资料 | 设置」两个按钮，顶栏不再放齿轮。
        bar: PageBar(title: title),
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
            AppDockDestination(
              icon: const Icon(CupertinoIcons.bubble_left),
              label: '群组',
              badge: chatUnread,
            ),
            AppDockDestination(
              icon: const Icon(CupertinoIcons.person_crop_circle),
              label: '我的',
              badge: ref.watch(notificationsProvider).unread,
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
