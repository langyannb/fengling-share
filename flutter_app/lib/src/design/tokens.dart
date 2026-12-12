import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// 尺寸 token。演示页只用这里的值，不再写裸的 dp。
///
/// 旧版 `AdaptivePadding.kt` 只有 16dp 固定边距，其余 1169 处是硬编码；
/// 新页面统一从这组 4dp 网格取值。迁移旧页面时按语义挑最近的档位，不要逐值换算。
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// 页面左右边距，对齐旧版 AdaptivePadding 的 16dp。
  static const double page = md;

  /// 三档节奏：卡片之间 12、区块之间 24，页面边距沿用 [page]。
  static const double card = sm;
  static const double section = lg;

  static const List<double> scale = [xxs, xs, sm, md, lg, xl, xxl];
}

abstract final class AppRadii {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;

  /// 语义档位：小图标/小控件、内容卡片、底部面板与头图。
  static const double small = 8;
  static const double card = 18;
  static const double sheet = xl;

  /// 胶囊（分类、徽标）用全圆角，不参与上面的档位比较。
  static const double pill = 999;

  static BorderRadius circular(double value) => BorderRadius.circular(value);
}

/// 高程只表达层级，不表达具体视觉：0 平面、1 卡片、2 浮层。
abstract final class AppElevation {
  static const List<BoxShadow> flat = [];

  static const List<BoxShadow> level1 = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> level2 = [
    BoxShadow(color: Color(0x29000000), blurRadius: 24, offset: Offset(0, 8)),
  ];

  static const List<BoxShadow> card = level1;
  static const List<BoxShadow> overlay = level2;

  static const List<double> levels = [0, 8, 24];
}

/// 动效参数。曲线只用 prism_ui 的 dropletSpring / motion.dart 常量，
/// 不在页面里随手写 `Curves.ease`。
abstract final class AppMotion {
  /// 进场（淡入、交叉淡入、结果切换）：FlClash 的 AnimatedSwitcher 都用
  /// `context.motionDuration(commonDuration)`，即 prism 的 300ms。
  static const Duration enter = prism.commonDuration;

  /// 出场比进场快，避免退场拖住下一屏。
  static const Duration exit = Duration(milliseconds: 160);

  /// 按压下沉。
  static const Duration press = Duration(milliseconds: 120);

  /// 松手回弹（与 [settle] 的 0.45s 对齐）。
  static const Duration release = Duration(milliseconds: 450);

  /// 数字滚动。
  static const Duration count = Duration(milliseconds: 600);

  /// prism motion.dart 的淡入淡出曲线（不是 Curves.ease）。
  static const Curve fade = prism.fadeTabCurve;

  /// 回弹：dropletSpring 在 0.45s 内走完，剩余量线性收尾。
  static final Curve settle = prism.SpringCurve(
    prism.dropletSpring,
    seconds: 0.45,
  );

  /// 长按消息 → 操作面板（prism `ContextMenuRegion` → `AnchoredPopupRoute`）。
  ///
  /// 面板从触点长出来、内容从模糊到清晰，缩回时整块缩到 [messageActionDismissScale]
  /// 再淡出。菜单卡自己再展开一次（[unfoldSpring]），手指划过的行会跟着变大，
  /// 每换一行给一次 selection 触觉。数值取自 prism_ui/lib/popup.dart。
  static const Duration messageActionIn = Duration(milliseconds: 450);
  static const Duration messageActionOut = Duration(milliseconds: 200);
  static const double messageActionDismissScale = 0.8;

  /// 面板展开的弹簧：刚度 400、阻尼比 0.754，0.45s 走完。
  static final Curve messageActionSpring = prism.SpringCurve(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 400, ratio: 0.754),
    seconds: 0.45,
  );

  /// 按压/长按/按钮的统一弹簧：照 prism `ElasticPress` 的 `_pressSpring`
  /// （刚度 311、阻尼比 0.593），FlClash 的按钮按压就是它。
  static final SpringDescription pressSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 311, ratio: 0.593);

  /// 短距离回弹（拖拽返回松手）：300ms、回弹 0.15。
  static final SpringDescription releaseSpring =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 300),
        bounce: 0.15,
      );

  /// 操作面板里菜单卡展开：420ms、回弹 0.15；收回用 340ms 同回弹。
  static final SpringDescription unfoldSpring =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 420),
        bounce: 0.15,
      );
}

/// 玻璃层级：只有「浮在内容之上的层」才要玻璃（底栏、浮动按钮、弹窗），
/// 内容本身一律实心——照片/网页上的**按钮**算浮层，照片自己的**说明条**算内容。
///
/// 设备能不能给玻璃由 [GlassModeScope] 决定；无 shader 时玻璃退到
/// GlassSurface 内部的 frosted，组件只声明意图，看不到第三档。
enum AppGlassLayer { solid, glass }

/// 无障碍「减少动效」开关；没有 MediaQuery 时按未开启处理（测试环境）。
bool disableAnimationsOf(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;
