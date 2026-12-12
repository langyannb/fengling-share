import 'dart:async';

import 'package:flutter/services.dart' show TextInputFormatter, TextInputType;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../config/server_config.dart';
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../browse/widgets/dialogs.dart' show confirmDialog, showMessage;
import '../design/components/glass_input.dart';
import '../design/components/states.dart';
import '../design/motion/format_count.dart';
import '../models/points.dart';
import '../points/points_controller.dart';
import '../points/payment_url.dart';
import '../points/points_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';
import 'invite_page.dart';
import 'payment_page.dart';
import 'tasks_page.dart';

/// 自定义金额：最多 6 位整数 + 两位小数，输入阶段就挡住非法字符。
final _amountFormatter = TextInputFormatter.withFunction((oldValue, newValue) {
  if (newValue.text.isEmpty) return newValue;
  return RegExp(r'^\d{0,6}(\.\d{0,2})?$').hasMatch(newValue.text)
      ? newValue
      : oldValue;
});

/// 游客在「我的」或积分页点入口时的统一动作：先登录，再进积分中心。
Future<void> openPointsPage(BuildContext context, WidgetRef ref) async {
  final ok = await requireSignIn(context, ref, action: '查看积分');
  if (!ok || !context.mounted) return;
  await prism.BaseNavigator.push(context, const PointsPage());
}

/// 积分中心：余额、签到、兑换 / 充值、明细分页与订单。
class PointsPage extends ConsumerStatefulWidget {
  const PointsPage({super.key});

  @override
  ConsumerState<PointsPage> createState() => _PointsPageState();
}

class _PointsPageState extends ConsumerState<PointsPage>
    with WidgetsBindingObserver {
  static const _payAttempts = 30;
  static const _payPollDelay = Duration(seconds: 3);

  int _tab = 0;
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();

  /// 从系统浏览器切回 App 后才开始轮询的待支付订单。
  String? _pendingOrderNo;
  bool _awaitingPayReturn = false;
  bool _leftForPay = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCatalog();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_awaitingPayReturn) return;
    if (state != AppLifecycleState.resumed) {
      _leftForPay = true;
      return;
    }
    if (!_leftForPay) return;
    _awaitingPayReturn = false;
    _leftForPay = false;
    final orderNo = _pendingOrderNo;
    _pendingOrderNo = null;
    if (orderNo != null) unawaited(_onReturnedFromPay(orderNo));
  }

  Future<void> _onReturnedFromPay(String orderNo) async {
    final controller = ref.read(pointsProvider);
    await controller.loadOrders(refresh: true);
    if (!mounted) return;
    await _pollOrder(controller, orderNo);
  }

  void _loadCatalog() {
    if (!ref.read(authSessionProvider).isSignedIn) return;
    final controller = ref.read(pointsProvider);
    if (controller.products.isEmpty && !controller.productsLoading) {
      controller.loadProducts();
    }
    // 每次进页面都刷新订单：刚创建的 pending 单不能因为缓存里有旧单就被跳过。
    if (!controller.ordersLoading) controller.loadOrders(refresh: true);
  }

  void _banner(
    String text, {
    prism.BannerLevel level = prism.BannerLevel.info,
  }) {
    final host = prism.BannerHost.maybeOf(context);
    if (host != null) host.show(text, level: level);
  }

  Future<void> _exchange(
    PointsController controller,
    PointsProduct product,
  ) async {
    final ok = await confirmDialog(
      context,
      title: '兑换 ${product.quota} 次抽奖？',
      message: '将消耗 ${formatCount(product.points)} 积分，兑换后不可撤回。',
      confirmLabel: '兑换',
    );
    if (!ok || !mounted) return;
    final error = await controller.exchange(product);
    if (!mounted) return;
    if (error != null) {
      await showMessage(context, title: '兑换失败', message: error);
      return;
    }
    _banner(
      '已兑换 ${product.quota} 次抽奖',
      level: prism.BannerLevel.success,
    );
  }

  Future<String?> _pickPayType(String summary) {
    final methods = ServerConfig.config.payment.methods;
    String labelOf(String method) => switch (method) {
      'alipay' => '支付宝',
      'wxpay' => '微信',
      _ => method,
    };
    return prism.showFloatingDialog<String>(
      context: context,
      child: prism.AlertDialog(
        title: '选择支付方式',
        // prism 的 AlertDialog 约定：第一个是取消（放在最下面），
        // 最后一个是默认动作（填主色）。取消不能当默认动作。
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          for (final method in methods)
            prism.TextButton(
              onPressed: () => Navigator.of(context).pop(method),
              child: Text(labelOf(method)),
            ),
        ],
        child: Text(summary),
      ),
    );
  }

  Future<void> _checkout(
    PointsController controller, {
    int? productId,
    int? amountCents,
    required String summary,
  }) async {
    final payType = await _pickPayType(summary);
    if (payType == null || !mounted) return;

    final result = await controller.createOrder(
      productId: productId,
      amountCents: amountCents,
      payType: payType,
    );
    if (!mounted) return;
    final order = result.order;
    if (result.error != null || order == null) {
      await showMessage(
        context,
        title: '创建订单失败',
        message: result.error ?? '服务端没有返回订单',
      );
      return;
    }
    if (order.mode == 'api') {
      if (order.qr.trim().isEmpty) {
        await showMessage(
          context,
          title: '创建订单失败',
          message: '服务端没有返回支付二维码',
        );
        return;
      }
      _awaitingPayReturn = false;
      _pendingOrderNo = null;
      final paid = await prism.BaseNavigator.push<bool>(
        context,
        PaymentPage(order: order, checkStatus: controller.orderStatus),
      );
      if (!mounted) return;
      if (paid == true) {
        await controller.load();
        await controller.loadOrders(refresh: true);
        if (!mounted) return;
        _banner('支付成功，积分已到账', level: prism.BannerLevel.success);
        return;
      }
      // 用户从支付页返回但还没 paid：继续在后台轮询。
      await controller.loadOrders(refresh: true);
      if (!mounted) return;
      await _pollOrder(controller, order.orderNo);
      return;
    }

    if (order.payUrl.trim().isEmpty) {
      await showMessage(
        context,
        title: '创建订单失败',
        message: '服务端没有返回支付地址',
      );
      return;
    }
    final uri = buildPaymentUrl(order.payUrl, order.params);
    _pendingOrderNo = order.orderNo;
    _awaitingPayReturn = true;
    _leftForPay = false;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      _awaitingPayReturn = false;
      _pendingOrderNo = null;
      if (!mounted) return;
      await showMessage(
        context,
        title: '打不开支付页',
        message: '请检查是否安装了浏览器。',
      );
      return;
    }
    if (!mounted) return;
    // 订单已创建，先刷新一次「我的订单」；支付状态等浏览器切回后再轮询。
    await controller.loadOrders(refresh: true);
  }

  Future<void> _buy(PointsController controller, PointsProduct product) =>
      _checkout(
        controller,
        productId: product.id,
        summary:
            '购买 ${formatCount(product.points)} 积分 · ${product.priceLabel}',
      );

  Future<void> _buyCustom(PointsController controller, int amountCents) =>
      _checkout(
        controller,
        amountCents: amountCents,
        summary: '充值 ¥${(amountCents / 100).toStringAsFixed(2)}',
      );

  /// 从浏览器切回后只轮询服务端订单状态；3s × 30 次，超时不替用户判断支付结果。
  Future<void> _pollOrder(PointsController controller, String orderNo) async {
    for (var i = 0; i < _payAttempts; i++) {
      await Future<void>.delayed(_payPollDelay);
      if (!mounted) return;
      final status = await controller.orderStatus(orderNo);
      if (!mounted) return;
      if (status == 'paid') {
        await controller.load();
        await controller.loadOrders(refresh: true);
        if (!mounted) return;
        _banner('支付成功，积分已到账', level: prism.BannerLevel.success);
        return;
      }
      if (status == 'closed' || status == 'cancelled' || status == 'failed') {
        break;
      }
    }
    if (!mounted) return;
    _banner('如已支付请稍后刷新', level: prism.BannerLevel.warning);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authSessionProvider).isSignedIn;
    final controller = ref.watch(pointsProvider);
    ref.listen(authSessionProvider, (previous, next) {
      if (next.isSignedIn) _loadCatalog();
    });
    return prism.PrismScaffold(
      bar: PageBar(title: '积分中心', leading: PageBar.back(context)),
      body: PageBody(
        child: !signedIn
            ? ListView(
                padding: const EdgeInsets.all(AppSpacing.page),
                children: const [
                  SignInHint(
                    message: '登录后查看积分余额、签到和明细。',
                    action: '查看积分',
                  ),
                ],
              )
            : _PointsBody(
                controller: controller,
                paymentEnabled: ServerConfig.config.payment.enabled,
                tab: _tab,
                onTabChanged: (value) => setState(() => _tab = value),
                amountController: _amount,
                amountFocus: _amountFocus,
                onExchange: (product) => _exchange(controller, product),
                onBuy: (product) => _buy(controller, product),
                onCustomBuy: (cents) => _buyCustom(controller, cents),
                onTasks: () => openTasksPage(context, ref),
                onInvite: () => openInvitePage(context, ref),
              ),
      ),
    );
  }
}

class _PointsBody extends StatelessWidget {
  const _PointsBody({
    required this.controller,
    required this.paymentEnabled,
    required this.tab,
    required this.amountController,
    required this.amountFocus,
    required this.onTabChanged,
    required this.onExchange,
    required this.onBuy,
    required this.onCustomBuy,
    required this.onTasks,
    required this.onInvite,
  });

  final PointsController controller;
  final bool paymentEnabled;
  final int tab;
  final TextEditingController amountController;
  final FocusNode amountFocus;
  final ValueChanged<int> onTabChanged;
  final ValueChanged<PointsProduct> onExchange;
  final ValueChanged<PointsProduct> onBuy;
  final ValueChanged<int> onCustomBuy;
  final VoidCallback onTasks;
  final VoidCallback onInvite;

  @override
  Widget build(BuildContext context) {
    final summary = controller.summary;
    if (summary == null) {
      if (controller.loading || controller.loadError == null) {
        return const _PointsSkeleton();
      }
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.page),
        children: [
          SizedBox(
            height: 320,
            child: ErrorState(
              message: controller.loadError!,
              onRetry: controller.load,
            ),
          ),
        ],
      );
    }
    final activeTab = paymentEnabled ? tab : 0;
    final payment = ServerConfig.config.payment;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        128,
      ),
      children: [
        _BalanceCard(controller: controller, summary: summary),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: prism.TonalButton(
                label: '任务',
                onPressed: onTasks,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: prism.TonalButton(
                label: '邀请好友',
                onPressed: onInvite,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        prism.SegmentedControl<int>(
          segments: paymentEnabled
              ? const <(int, String)>[(0, '兑换'), (1, '充值')]
              : const <(int, String)>[(0, '兑换')],
          value: activeTab,
          onChanged: onTabChanged,
          size: prism.TonalButtonSize.compact,
          stretches: true,
        ),
        const SizedBox(height: AppSpacing.md),
        if (activeTab == 1 && payment.allowCustomAmount) ...[
          _CustomAmountCard(
            controller: amountController,
            focusNode: amountFocus,
            onBuy: onCustomBuy,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _ProductSection(
          controller: controller,
          tab: activeTab,
          balance: summary.balance,
          onExchange: onExchange,
          onBuy: onBuy,
        ),
        const SizedBox(height: AppSpacing.section),
        SectionTitle(
          '积分明细',
          trailing: controller.logs.isEmpty
              ? null
              : '共 ${controller.logs.length} 条',
        ),
        _Logs(controller: controller),
        const SizedBox(height: AppSpacing.section),
        SectionTitle(
          '我的订单',
          trailing: controller.orders.isEmpty
              ? null
              : '共 ${controller.orders.length} 条',
        ),
        _Orders(controller: controller),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '积分由签到和活动发放，明细以服务端记录为准。',
          textAlign: TextAlign.center,
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: prism.Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _CustomAmountCard extends StatelessWidget {
  const _CustomAmountCard({
    required this.controller,
    required this.focusNode,
    required this.onBuy,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<int> onBuy;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final payment = ServerConfig.config.payment;
    final minYuan = payment.minAmountCents / 100;
    final maxYuan = payment.maxAmountCents / 100;
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '自定义金额',
            style: prism.AppTextStyle.headline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            '最低 ${minYuan.toStringAsFixed(2)} 元，最多 ${maxYuan.toStringAsFixed(2)} 元',
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: GlassInputShell(
                  focusNode: focusNode,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    child: prism.TextField(
                      controller: controller,
                      focusNode: focusNode,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [_amountFormatter],
                      style: prism.AppTextStyle.body
                          .of(context)
                          .copyWith(color: scheme.onSurface, height: 1.3),
                      strutStyle: const StrutStyle(
                        height: 1.3,
                        forceStrutHeight: true,
                      ),
                      decoration: const prism.InputDecoration(
                        hintText: '1.00',
                        prefixText: '¥ ',
                        isDense: true,
                        filled: false,
                        border: prism.NoInputBorder(),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              prism.FilledButton(
                onPressed: () {
                  final text = controller.text.trim();
                  final amount = double.tryParse(text);
                  if (amount == null ||
                      amount < minYuan ||
                      amount > maxYuan ||
                      (text.contains('.') &&
                          text.split('.').last.length > 2)) {
                    showMessage(
                      context,
                      title: '金额不对',
                      message:
                          '请输入 ${minYuan.toStringAsFixed(2)}–${maxYuan.toStringAsFixed(2)} 元，最多两位小数。',
                    );
                    return;
                  }
                  onBuy((amount * 100).round());
                },
                child: const Text('去支付'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductSection extends StatelessWidget {
  const _ProductSection({
    required this.controller,
    required this.tab,
    required this.balance,
    required this.onExchange,
    required this.onBuy,
  });

  final PointsController controller;
  final int tab;
  final int balance;
  final ValueChanged<PointsProduct> onExchange;
  final ValueChanged<PointsProduct> onBuy;

  @override
  Widget build(BuildContext context) {
    if (controller.productsLoading && controller.products.isEmpty) {
      return const _ProductSkeleton();
    }
    if (controller.productsError != null && controller.products.isEmpty) {
      return SizedBox(
        height: 220,
        child: ErrorState(
          message: controller.productsError!,
          onRetry: () => controller.loadProducts(),
        ),
      );
    }
    final products = [
      for (final product in controller.products)
        if (tab == 0 ? product.isExchange : product.isPack) product,
    ];
    if (products.isEmpty) {
      return SizedBox(
        height: 220,
        child: EmptyState(
          label: tab == 0 ? '暂无可兑换商品' : '暂无充值商品',
          description: tab == 0
              ? '管理员上架后会出现在这里。'
              : '稍后再来看看，或者先做签到攒积分。',
        ),
      );
    }
    return prism.FadeThroughBox(
      child: KeyedSubtree(
        key: ValueKey(tab),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final product in products)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _ProductCard(
                  product: product,
                  balance: balance,
                  busy: controller.exchangingId == product.id,
                  onPressed: () => tab == 0
                      ? onExchange(product)
                      : onBuy(product),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.balance,
    required this.busy,
    required this.onPressed,
  });

  final PointsProduct product;
  final int balance;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final insufficient = product.isExchange && balance < product.points;
    final short = product.isExchange
        ? (balance < product.points ? '积分不足' : '需 ${formatCount(product.points)} 积分')
        : '${formatCount(product.points)} 积分 · ${product.priceLabel}';
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name.trim().isEmpty ? product.kind : product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                if (product.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    product.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  short,
                  style: prism.AppTextStyle.caption1.of(context).copyWith(
                    color: product.isExchange && balance < product.points
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          prism.FilledButton(
            onPressed: busy || insufficient ? null : onPressed,
            child: Text(
              busy
                  ? '处理中…'
                  : product.isExchange
                  ? '兑换'
                  : '购买',
            ),
          ),
        ],
      ),
    );
  }
}

class _BalanceCard extends ConsumerWidget {
  const _BalanceCard({required this.controller, required this.summary});

  final PointsController controller;
  final PointsSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    final earned = controller.lastEarned;
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '当前积分',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _AnimatedPoints(
                  value: summary.balance,
                  style: prism.AppTextStyle.display
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.primary),
                ),
              ),
              AnimatedSwitcher(
                duration: AppMotion.release,
                switchInCurve: AppMotion.settle,
                switchOutCurve: AppMotion.fade,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.85,
                      end: 1,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: earned == null
                    ? const SizedBox(key: ValueKey('no-earned'))
                    : Container(
                        key: ValueKey(earned),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: 2,
                        ),
                        decoration: ShapeDecoration(
                          color: scheme.primaryContainer,
                          shape: prism.AppShape.all(AppRadii.sm),
                        ),
                        child: Text(
                          '+${formatCount(earned)}',
                          style: prism.AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  label: '今日可得',
                  value: '+${formatCount(summary.todayPoints)}',
                ),
              ),
              Expanded(
                child: _Stat(
                  label: '连续签到',
                  value: '${summary.streak} 天',
                ),
              ),
            ],
          ),
          if (summary.rules.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            for (final rule in summary.rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '·',
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        rule,
                        style: prism.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: prism.FilledButton(
              onPressed: summary.checked || controller.checking
                  ? null
                  : () async {
                      final error = await controller.checkin();
                      if (error == null || !context.mounted) return;
                      await showMessage(
                        context,
                        title: '签到失败',
                        message: error,
                      );
                    },
              child: Text(
                controller.checking
                    ? '签到中…'
                    : summary.checked
                    ? '已签到'
                    : '签到',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedPoints extends StatelessWidget {
  const _AnimatedPoints({required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: AppMotion.count,
      curve: AppMotion.fade,
      builder: (context, current, _) => Text(
        formatCount(current.round()),
        style: style,
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: prism.AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurface),
        ),
      ],
    );
  }
}

class _Logs extends StatelessWidget {
  const _Logs({required this.controller});

  final PointsController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.logsLoading && controller.logs.isEmpty) {
      return const _LogSkeleton();
    }
    if (controller.logsError != null && controller.logs.isEmpty) {
      return SizedBox(
        height: 220,
        child: ErrorState(
          message: controller.logsError!,
          onRetry: () => controller.loadLogs(),
        ),
      );
    }
    if (controller.logs.isEmpty) {
      return SizedBox(
        height: 200,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '还没有积分记录',
                style: prism.AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(
                      color: prism.Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                '签到、任务和邀请奖励会显示在这里。',
                style: prism.AppTextStyle.caption1.of(context).copyWith(
                  color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prism.generateGroup([
          for (final log in controller.logs) _LogRow(log: log),
        ]),
        if (controller.hasMoreLogs)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: prism.TonalButton(
                label: controller.logsLoadingMore ? '加载中…' : '加载更多',
                size: prism.TonalButtonSize.compact,
                onPressed: controller.logsLoadingMore
                    ? null
                    : () => controller.loadLogs(refresh: false),
              ),
            ),
          ),
        if (controller.logsError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              controller.logsError!,
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption1.of(context).copyWith(
                color: prism.Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.log});

  final PointsLog log;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final positive = log.amount >= 0;
    return prism.DecorationListItem(
      title: Text(log.title),
      subtitle: Text(log.createdAt),
      trailing: Text(
        '${positive ? '+' : ''}${formatCount(log.amount)}',
        style: prism.AppTextStyle.body
            .of(context, emphasized: true)
            .copyWith(color: positive ? scheme.primary : scheme.error),
      ),
    );
  }
}

class _Orders extends StatelessWidget {
  const _Orders({required this.controller});

  final PointsController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.ordersLoading && controller.orders.isEmpty) {
      return const _OrderSkeleton();
    }
    if (controller.ordersError != null && controller.orders.isEmpty) {
      return SizedBox(
        height: 220,
        child: ErrorState(
          message: controller.ordersError!,
          onRetry: () => controller.loadOrders(),
        ),
      );
    }
    if (controller.orders.isEmpty) {
      return const SizedBox(
        height: 220,
        child: EmptyState(
          label: '还没有订单',
          description: '充值积分后会显示在这里。',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prism.generateGroup([
          for (final order in controller.orders) _OrderRow(order: order),
        ]),
        if (controller.hasMoreOrders)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: prism.TonalButton(
                label: controller.ordersLoadingMore ? '加载中…' : '加载更多',
                size: prism.TonalButtonSize.compact,
                onPressed: controller.ordersLoadingMore
                    ? null
                    : () => controller.loadOrders(refresh: false),
              ),
            ),
          ),
        if (controller.ordersError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              controller.ordersError!,
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption1.of(context).copyWith(
                color: prism.Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final PointsOrder order;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final paid = order.status == 'paid';
    return prism.DecorationListItem(
      title: Text(
        order.orderNo.trim().isEmpty ? '订单' : order.orderNo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${order.createdAt} · ${formatCount(order.points)} 积分',
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '¥${order.money.toStringAsFixed(2)}',
            style: prism.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          Text(
            order.statusLabel,
            style: prism.AppTextStyle.caption2.of(context).copyWith(
              color: paid ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PointsSkeleton extends StatelessWidget {
  const _PointsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: const [
        prism.Card(
          inert: true,
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              prism.SkeletonText(width: 80),
              SizedBox(height: AppSpacing.sm),
              prism.SkeletonPill(width: 160, height: 40),
              SizedBox(height: AppSpacing.md),
              prism.SkeletonText(width: 220),
              SizedBox(height: AppSpacing.lg),
              prism.SkeletonPill(width: 320, height: 40),
            ],
          ),
        ),
        SizedBox(height: AppSpacing.lg),
        _LogSkeleton(),
      ],
    );
  }
}

class _ProductSkeleton extends StatelessWidget {
  const _ProductSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 2; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: prism.Card(
              inert: true,
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(child: prism.SkeletonText(width: 180)),
                  prism.SkeletonPill(width: 72, height: 36),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LogSkeleton extends StatelessWidget {
  const _LogSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: prism.Card(
              inert: true,
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(child: prism.SkeletonText(width: 140)),
                  prism.SkeletonText(width: 48),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _OrderSkeleton extends StatelessWidget {
  const _OrderSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 2; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: prism.Card(
              inert: true,
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(child: prism.SkeletonText(width: 180)),
                  prism.SkeletonText(width: 64),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
