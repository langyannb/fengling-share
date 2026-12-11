import 'package:flutter/widgets.dart';

/// 共享元素 tag：app id + 来源列表 scope。
///
/// 只传 app id 不够：shell 用 IndexedStack 同时挂着首页/分类两棵树，同一个 app
/// 会在两条列表里各有一个 Hero，HeroController 找到两个同 tag 的 Hero 就会报
/// duplicate tag。scope 让「从哪条列表点进来」决定 tag，另一边不参与飞行。
/// 同一条列表里同一 app 只出现一次，这是本方案的前提。
String appHeroTag({required String scope, required int appId}) =>
    'app-hero/$scope/$appId';

/// 首页卡片图标 ↔ 详情头图图标的 Hero。
class AppHero extends StatelessWidget {
  const AppHero({
    super.key,
    required this.scope,
    required this.appId,
    required this.child,
    this.enabled = true,
  });

  final String scope;
  final int appId;
  final Widget child;

  /// 详情页被其它入口打开（没带 scope）时不要包 Hero。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Hero(
      tag: appHeroTag(scope: scope, appId: appId),
      // 直线插值：默认的弧线会让图标横着摆一下再落位，看着像「弹」。
      createRectTween: (begin, end) => RectTween(begin: begin, end: end),
      child: child,
    );
  }
}
