import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/remote_image.dart';
import '../design/motion/format_count.dart';
import '../models/points.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 内置扫码支付页：展示服务端返回的支付宝二维码，页面自己在 3s×30 内轮询。
///
/// 关闭页面不会丢单：调用方在 `push` 返回后继续轮询，paid 再刷新余额/订单。
class PaymentPage extends StatefulWidget {
  const PaymentPage({
    super.key,
    required this.order,
    required this.checkStatus,
  });

  final PayOrder order;

  /// 由积分页传入，返回 `pending` / `paid`；网络失败返回 null。
  final Future<String?> Function(String orderNo) checkStatus;

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  static const _pollEvery = Duration(seconds: 3);
  static const _maxPolls = 30;

  late final DateTime _deadline;
  Timer? _countdown;
  Timer? _poller;
  int _remaining = 0;
  int _polls = 0;
  bool _checking = false;
  bool _paid = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.order.expiresInSeconds <= 0
        ? 300
        : widget.order.expiresInSeconds;
    _deadline = DateTime.now().add(Duration(seconds: _remaining));
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final left = _deadline.difference(DateTime.now()).inSeconds;
      final next = left < 0 ? 0 : left;
      if (next != _remaining) setState(() => _remaining = next);
      if (next == 0) _countdown?.cancel();
    });
    _poller = Timer.periodic(_pollEvery, (_) {
      if (!mounted || _paid) return;
      _polls++;
      if (_polls > _maxPolls) {
        _poller?.cancel();
        _banner('如已支付请稍后刷新', level: prism.BannerLevel.warning);
        return;
      }
      unawaited(_check());
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _poller?.cancel();
    super.dispose();
  }

  void _banner(String text, {prism.BannerLevel level = prism.BannerLevel.info}) {
    prism.BannerHost.maybeOf(context)?.show(text, level: level);
  }

  Future<void> _check({bool manual = false}) async {
    if (_checking || _paid) return;
    _checking = true;
    if (manual) setState(() {});
    final status = await widget.checkStatus(widget.order.orderNo);
    if (!mounted) return;
    _checking = false;
    if (status == 'paid') {
      _paid = true;
      _poller?.cancel();
      _countdown?.cancel();
      Navigator.of(context).pop(true);
      return;
    }
    if (manual) {
      setState(() {});
      _banner('还没有收到支付结果，请稍后再试', level: prism.BannerLevel.warning);
    }
  }

  String get _countdownLabel {
    if (_remaining <= 0) return '二维码已过期，请重新下单';
    final minutes = (_remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remaining % 60).toString().padLeft(2, '0');
    return '剩余 $minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final order = widget.order;
    return prism.PrismScaffold(
      bar: PageBar(title: '支付', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.md,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            GlassSurface(
              layer: AppGlassLayer.glass,
              radius: AppRadii.card,
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '支付金额',
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    order.moneyLabel,
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.display
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.primary),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    '${formatCount(order.points)} 积分',
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.callout
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Center(
                    child: prism.Card(
                      inert: true,
                      fill: const Color(0xFFFFFFFF),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: RemoteImage(
                        url: order.qr,
                        width: 220,
                        height: 220,
                        radius: AppRadii.md,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '可截图保存二维码，打开支付宝「扫一扫」完成支付。',
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _countdownLabel,
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.caption1.of(context).copyWith(
                      color: _remaining <= 0
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  prism.FilledButton(
                    onPressed: _checking ? null : () => _check(manual: true),
                    child: Text(_checking ? '查询中…' : '我已完成支付'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
