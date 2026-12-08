import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/app_download_action.dart';
import 'package:fengling_share/src/models/pan_link.dart';

PanLink _link(int id, String url) => PanLink(
  id: id,
  panType: 'direct',
  label: '链接 $id',
  url: url,
  password: '',
);

void main() {
  group('preferredApkLink', () {
    test('优先挑本身就是 .apk 的那条，跳过网盘页', () {
      final links = [
        _link(1, 'https://pan.example.test/s/abc'),
        _link(2, 'https://cdn.example.test/app.apk'),
        _link(3, 'https://cdn.example.test/other.apk'),
      ];
      expect(preferredApkLink(links)?.id, 2);
    });

    test('没有直链时拿第一条去解析（中转地址靠 link_click）', () {
      final links = [
        _link(4, 'https://pan.example.test/s/abc'),
        _link(5, 'https://pan.example.test/s/def'),
      ];
      expect(preferredApkLink(links)?.id, 4);
    });

    test('没有链接就没有可解析的目标', () {
      expect(preferredApkLink(const []), isNull);
    });
  });
}
