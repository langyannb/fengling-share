import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// prism_ui 自己会显示的字（搜索框、弹窗按钮、空态、复制菜单…）。
///
/// 必须由 App 注册：prism 组件里 `UiLocalizations.of(context)` 直接 `!` 取值，
/// 没注册就是 `Null check operator used on a null value`，SearchField 整页崩。
class AppUiLocalizations implements prism.UiLocalizations {
  const AppUiLocalizations();

  static const delegate = _AppUiLocalizationsDelegate();

  @override
  String get back => '返回';

  @override
  String get cancel => '取消';

  @override
  String get clearSearch => '清空搜索';

  @override
  String get close => '关闭';

  @override
  String get copy => '复制';

  @override
  String get cut => '剪切';

  @override
  String get dialog => '对话框';

  @override
  String get hidePassword => '隐藏密码';

  @override
  String get more => '更多';

  @override
  String get noSearchResults => '没有搜索结果';

  @override
  String get paste => '粘贴';

  @override
  String get reset => '重置';

  @override
  String get search => '搜索';

  @override
  String get select => '选择';

  @override
  String get selectAll => '全选';

  @override
  String get showLess => '收起';

  @override
  String get showMore => '展开';

  @override
  String get showPassword => '显示密码';

  @override
  String get sort => '排序';

  @override
  String get submit => '提交';
}

class _AppUiLocalizationsDelegate
    extends LocalizationsDelegate<prism.UiLocalizations> {
  const _AppUiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<prism.UiLocalizations> load(Locale locale) =>
      Future.value(const AppUiLocalizations());

  @override
  bool shouldReload(
    covariant LocalizationsDelegate<prism.UiLocalizations> old,
  ) =>
      false;
}
