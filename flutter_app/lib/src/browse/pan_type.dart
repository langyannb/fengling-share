import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// 网盘类型的展示名 / 配色。契约只给了 `pan_type` 字符串（如 `uc`），
/// 没有品牌图资源，所以用「名称首字 + 主题色块」当图标，不新引入图片依赖。
const Map<String, String> _panNames = {
  'baidu': '百度网盘',
  'quark': '夸克网盘',
  'aliyun': '阿里云盘',
  'ali': '阿里云盘',
  'lanzou': '蓝奏云',
  'lanzouyun': '蓝奏云',
  'xunlei': '迅雷网盘',
  'thunder': '迅雷网盘',
  'uc': 'UC 网盘',
  '115': '115 网盘',
  '123': '123 网盘',
  '123pan': '123 网盘',
  'tianyi': '天翼云盘',
  'ctyun': '天翼云盘',
  'mobile': '移动云盘',
  'weiyun': '微云',
  'onedrive': 'OneDrive',
  'googledrive': 'Google Drive',
  'mega': 'MEGA',
};

String panDisplayName(String panType, String label) {
  if (label.trim().isNotEmpty) return label.trim();
  final key = panType.trim().toLowerCase();
  return _panNames[key] ?? (key.isEmpty ? '网盘链接' : key.toUpperCase());
}

/// 每个网盘一个稳定的色位；没登记的循环用主题色。
Color panAccent(prism.ColorScheme scheme, String panType) {
  return switch (panType.trim().toLowerCase()) {
    'baidu' => const Color(0xFF2B6BE4),
    'quark' => const Color(0xFF5B45F5),
    'aliyun' || 'ali' => const Color(0xFFFF6A00),
    'lanzou' || 'lanzouyun' => const Color(0xFF4CA0FF),
    'xunlei' || 'thunder' => const Color(0xFF00A5FF),
    'uc' => const Color(0xFFFF7A00),
    '115' => const Color(0xFF2E7BFF),
    '123' || '123pan' => const Color(0xFF3C7EFF),
    _ => scheme.primary,
  };
}

/// 网盘图标占位字：契约没有品牌图，用类型首字配 [panAccent] 的色块。
String panBadge(String panType) {
  final key = panType.trim().toLowerCase();
  final named = switch (key) {
    'baidu' => '百',
    'quark' => '夸',
    'aliyun' || 'ali' => '阿',
    'lanzou' || 'lanzouyun' => '蓝',
    'xunlei' || 'thunder' => '迅',
    'uc' => 'UC',
    '115' => '115',
    '123' || '123pan' => '123',
    'tianyi' || 'ctyun' => '天',
    'mobile' => '移',
    'weiyun' => '微',
    'onedrive' => 'OD',
    'googledrive' => 'GD',
    'mega' => 'M',
    _ => null,
  };
  if (named != null) return named;
  final name = panDisplayName(panType, '');
  return name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
}
