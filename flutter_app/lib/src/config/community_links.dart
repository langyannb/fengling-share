// 关于页社区入口的纯函数：归一化链接、构造 QQ 群目标。
// 拆出来只为单测——页面本身没法在测试里拉起系统浏览器。

/// 补 scheme：服务端常只填域名。
String normalizeLink(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.contains('://')) return text;
  return text.contains('.') ? 'https://$text' : text;
}

/// 只放行 http/https，其余 scheme 交给专门的构造逻辑。
Uri? webTarget(String raw) {
  final uri = Uri.tryParse(normalizeLink(raw));
  return uri != null && (uri.isScheme('http') || uri.isScheme('https'))
      ? uri
      : null;
}

/// QQ 群：服务端配了加群链接就直接打开，否则用群号拼 mqqapi 加群卡片。
///
/// 群号可能带「群」等文字，只取数字给 uin；两者都没有返回 null（入口隐藏）。
Uri? qqGroupTarget(String link, String group) {
  final direct = webTarget(link);
  if (direct != null) return direct;
  final uin = group.replaceAll(RegExp(r'[^0-9]'), '');
  if (uin.isEmpty) return null;
  return Uri.parse(
    'mqqapi://card/show_pslcard?src_type=internal&version=1'
    '&uin=$uin&card_type=group&source=qrcode',
  );
}
