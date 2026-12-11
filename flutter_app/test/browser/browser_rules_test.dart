import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/browser/browser_rules.dart';

void main() {
  group('地址栏', () {
    test('https 显示去掉 www. 的域名并带锁', () {
      final address = BrowserAddress.of(
        'https://www.lanzou.com/s/abc?sign=1#top',
      );
      expect(address.host, 'lanzou.com');
      expect(address.secure, isTrue);
      expect(address.label, 'lanzou.com');
    });

    test('http 不带锁，子域名原样保留', () {
      final address = BrowserAddress.of('http://pan.example.test/a.zip');
      expect(address.host, 'pan.example.test');
      expect(address.secure, isFalse);
    });

    test('没有域名时退回整条 URL，空 URL 是加载中', () {
      expect(BrowserAddress.of('about:blank').label, 'about:blank');
      expect(BrowserAddress.of('').label, '加载中…');
      expect(displayHostOf(''), '');
      expect(displayHostOf('not a url'), '');
    });
  });

  group('链接意图', () {
    test('http(s) 网页后缀自己加载', () {
      expect(
        classifyLink('https://pan.example.test/home.html').kind,
        BrowserLinkKind.navigate,
      );
    });

    test('APK 直链进下载中心，忽略 query', () {
      final link = classifyLink('https://example.test/a.apk?sign=1&t=2');
      expect(link.kind, BrowserLinkKind.apk);
    });

    test('常见文件后缀直接进下载中心', () {
      for (final url in [
        'https://example.test/a.zip',
        'https://example.test/a.7Z?x=1',
        'https://example.test/a.exe',
        'https://example.test/a.torrent',
        'https://example.test/a.xapk',
      ]) {
        expect(classifyLink(url).kind, BrowserLinkKind.download, reason: url);
      }
    });

    test('页面内联内容不弹确认', () {
      for (final url in [
        'blob:https://example.test/1234',
        'data:text/html,<b>x</b>',
        'javascript:void(0)',
        'about:blank',
      ]) {
        expect(classifyLink(url).kind, BrowserLinkKind.navigate, reason: url);
      }
    });

    test('外链 scheme 给出应用名', () {
      expect(classifyLink('weixin://dl/business').appName, '微信');
      expect(classifyLink('mqqapi://card/show').appName, 'QQ');
      expect(classifyLink('alipays://platformapi').appName, '支付宝');
      expect(classifyLink('mailto:a@b.test').appName, '电子邮件');
      expect(classifyLink('tel:10086').appName, '电话');
    });

    test('不认识的非 http(s) 交系统处理', () {
      expect(classifyLink('ftp://example.test/a').kind, BrowserLinkKind.otherScheme);
      expect(
        classifyLink('intent://scan/#Intent;scheme=zxing;end').kind,
        BrowserLinkKind.otherScheme,
      );
      expect(classifyLink('').kind, BrowserLinkKind.navigate);
      expect(classifyLink('not a url').kind, BrowserLinkKind.navigate);
    });

    test('下载判断只看 path 后缀', () {
      expect(isDownloadLink('https://example.test/dl/a.ZIP?x=1'), isTrue);
      expect(isDownloadLink('https://example.test/s/abc?file=a.zip'), isFalse);
      expect(isDownloadLink('https://example.test/s/abc'), isFalse);
    });

    test('落盘文件名取 URL 末段并去掉非法字符', () {
      expect(
        downloadFileNameOf('https://example.test/dl/%E9%A3%8E.zip?sign=1'),
        '风.zip',
      );
      expect(downloadFileNameOf('https://example.test/'), 'download');
      expect(downloadFileNameOf(''), 'download');
      expect(
        downloadFileNameOf('https://example.test/a.apk', fallback: 'x.apk'),
        'a.apk',
      );
    });
  });

  group('外链应用与安装引导', () {
    test('UC 的 scheme 全归 UC 浏览器，且都能引导下载', () {
      for (final url in [
        'uclink://router?url=x',
        'uclink2://router?url=x',
        'ucbrowser://x',
        'ucweb://x',
        'uc://x',
      ]) {
        expect(classifyLink(url).kind, BrowserLinkKind.externalApp, reason: url);
        expect(classifyLink(url).appName, 'UC 浏览器', reason: url);
        expect(
          installGuideFor(url)?.packages,
          contains('com.UCMobile'),
          reason: url,
        );
      }
    });

    test('安装引导用官方 302 入口，跟随到当前最新 APK', () {
      final guide = installGuideFor('uclink://x');
      expect(guide, isNotNull);
      expect(guide!.apkUrl, startsWith('https://download.uc.cn/'));
      expect(guide.apkUrl, contains('ucbrowser'));
      expect(guide.fileName, endsWith('.apk'));
      // 国内版 + 国际版任一装了就算有。
      expect(guide.packages, containsAll(['com.UCMobile', 'com.UCMobile.intl']));
    });

    test('没确认过包名的 scheme 不做安装检测', () {
      expect(installGuideFor('weixin://dl/business'), isNull);
      expect(installGuideFor('https://example.test/a'), isNull);
      expect(installGuideFor(''), isNull);
    });

    test('外链先真拉一次：拉起来了就结束，不再走「未下载」', () {
      // 这条是「装了 UC 却提示未下载」的回归：包名查不到（installed=false）
      // 也不该影响已经拉起来的链接。
      expect(
        externalOpenActionOf(
          launched: true,
          hasInstallGuide: true,
          installed: false,
        ),
        ExternalOpenAction.opened,
      );
      expect(
        externalOpenActionOf(
          launched: true,
          hasInstallGuide: true,
          installed: true,
        ),
        ExternalOpenAction.opened,
      );
    });

    test('拉不起来且确实没装才引导下载', () {
      expect(
        externalOpenActionOf(
          launched: false,
          hasInstallGuide: true,
          installed: false,
        ),
        ExternalOpenAction.installGuide,
      );
    });

    test('拉不起来但没有「没装」的证据：只提示没有应用', () {
      // 装了的 App 拉不起来（旧版本不认这个 scheme）不该被当成没装。
      expect(
        externalOpenActionOf(
          launched: false,
          hasInstallGuide: true,
          installed: true,
        ),
        ExternalOpenAction.noApp,
      );
      expect(
        externalOpenActionOf(
          launched: false,
          hasInstallGuide: false,
          installed: false,
        ),
        ExternalOpenAction.noApp,
      );
    });

    test('弹窗地址只显示真域名，自定义 scheme 的 authority 不算', () {
      expect(externalLinkHost('https://www.pan.example.test/s/x'), 'pan.example.test');
      expect(externalLinkHost('http://pan.example.test/s/x'), 'pan.example.test');
      expect(externalLinkHost('uclink://router?url=x'), '');
      expect(externalLinkHost('weixin://dl/business'), '');
      expect(externalLinkHost(''), '');
    });

    test('schemeOf 统一小写，空串不会被本地别名截断', () {
      expect(schemeOf('UCLink://x'), 'uclink');
      expect(schemeOf('  weixin://dl  '), 'weixin');
      expect(schemeOf(''), '');
      expect(schemeOf('not a url'), '');
    });
  });

  group('返回', () {
    test('有网页历史时系统返回退网页', () {
      expect(
        backActionOf(canGoBack: true, failed: false),
        BrowserBackAction.goBackInPage,
      );
      // 工具栏的后退按钮看的是同一份历史。
      const chrome = BrowserChrome(progress: 100, canGoBack: true);
      expect(chrome.canGoBackInPage, isTrue);
    });

    test('没有历史、失败时返回关浏览器', () {
      expect(
        backActionOf(canGoBack: false, failed: false),
        BrowserBackAction.closeBrowser,
      );
      // 错误页还能后退时也不退网页：退回去是上一张错误页，不如直接关。
      expect(
        backActionOf(canGoBack: true, failed: true),
        BrowserBackAction.closeBrowser,
      );
    });
  });

  group('进度与外壳', () {
    test('进度决定加载态与首屏态', () {
      const start = BrowserChrome();
      expect(start.loading, isTrue);
      expect(start.booting, isTrue);
      expect(start.fraction, 0);

      const midway = BrowserChrome(progress: 40);
      expect(midway.loading, isTrue);
      expect(midway.booting, isFalse);
      expect(midway.fraction, 0.4);

      const done = BrowserChrome(progress: 100);
      expect(done.loading, isFalse);
      expect(done.booting, isFalse);
      expect(done.fraction, 1);
    });

    test('进度越界钳在 0..1', () {
      expect(const BrowserChrome(progress: 120).fraction, 1);
      expect(const BrowserChrome(progress: -5).fraction, 0);
    });

    test('工具栏只在能后退/前进或页面可滚时出现', () {
      expect(const BrowserChrome(progress: 100).showToolbar, isFalse);
      expect(
        const BrowserChrome(progress: 100, canGoBack: true).showToolbar,
        isTrue,
      );
      expect(
        const BrowserChrome(progress: 100, canGoForward: true).showToolbar,
        isTrue,
      );
      expect(
        const BrowserChrome(progress: 100, scrollable: true).showToolbar,
        isTrue,
      );
    });

    test('失败收尾进度并顶掉工具栏', () {
      const failed = BrowserChrome(progress: 40, canGoBack: true);
      final next = failed.withError('打不开这个页面（-2）');
      expect(next.failed, isTrue);
      expect(next.error, '打不开这个页面（-2）');
      expect(next.loading, isFalse);
      expect(next.booting, isFalse);
      expect(next.showToolbar, isFalse);
      expect(next.canGoBackInPage, isFalse);
      expect(next.canGoBack, isTrue, reason: '历史还在，重试后还能用');
    });

    test('重新加载清掉错误，保留历史', () {
      final restarted = const BrowserChrome(
        error: '服务器返回 502',
        canGoBack: true,
      ).restarted();
      expect(restarted.failed, isFalse);
      expect(restarted.loading, isTrue);
      expect(restarted.booting, isTrue);
      expect(restarted.canGoBack, isTrue);
    });

    test('copyWith 保留错误，只改给出的字段', () {
      const chrome = BrowserChrome(progress: 30, error: 'x');
      final next = chrome.copyWith(canGoForward: true);
      expect(next.error, 'x');
      expect(next.canGoForward, isTrue);
      expect(next.progress, 30);
    });
  });

  test('滚动探测结果各平台都认', () {
    expect(scrollableFromProbe(true), isTrue);
    expect(scrollableFromProbe(1), isTrue);
    expect(scrollableFromProbe('"true"'), isTrue);
    expect(scrollableFromProbe('true'), isTrue);
    expect(scrollableFromProbe(false), isFalse);
    expect(scrollableFromProbe(0), isFalse);
    expect(scrollableFromProbe('false'), isFalse);
    expect(scrollableFromProbe(null), isFalse);
  });

  test('空白页探针只认真空白，不误伤塌陷页', () {
    // 蓝奏云空白页：正文 0 字、HTML 也短。
    expect(blankFromProbe('[0, 679, 679, 40]'), isTrue);
    // 正常页（哪怕很短）：正文有字。
    expect(blankFromProbe('[34, 679, 679, 10496]'), isFalse);
    // 布局塌陷：DOM 有内容、正文非空，只是高度 0。
    expect(blankFromProbe('[1200, 0, 679, 40000]'), isFalse);
    // 探针没跑起来 / 平台返回别的形状。
    expect(blankFromProbe(null), isFalse);
    expect(blankFromProbe('null'), isFalse);
  });

  test('UA 去掉 WebView 标记且 Mobile 只出现一次', () {
    const webviewUa =
        'Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Version/4.0 Chrome/120.0.0.0 Mobile Safari/537.36';
    final ua = browserUserAgentOf(webviewUa);
    expect(ua.contains('; wv'), isFalse);
    expect(ua.contains('Version/4.0'), isFalse);
    expect('Mobile'.allMatches(ua).length, 1);

    final tablet = browserUserAgentOf('Mozilla/5.0 (Linux; Android 14) Chrome/120');
    expect(tablet.endsWith(' Mobile'), isTrue);
  });
}
