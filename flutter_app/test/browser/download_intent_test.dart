import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/browser/browser_rules.dart';

/// 下载判定：**默认可以下**。后缀命中常见类型直接进下载中心；后缀不明的先问
/// 服务器（HEAD），只有 HTML 才算网页；问不到就当网页，顶部「下载此页」兜底。
void main() {
  group('链接意图', () {
    test('图片、压缩包、PDF 都直接进下载中心', () {
      for (final url in [
        'https://pan.example.test/a/截图.PNG',
        'https://pan.example.test/a/photo.jpeg?sign=1',
        'https://pan.example.test/a/pack.zip',
        'https://pan.example.test/a/pack.7z',
        'https://pan.example.test/a/manual.pdf',
        'https://pan.example.test/a/song.flac',
      ]) {
        expect(classifyLink(url).kind, BrowserLinkKind.download, reason: url);
      }
    });

    test('H5 播放器的地址按文件处理，不丢给 WebView 硬啃', () {
      expect(
        classifyLink('https://pan.example.test/v/index.m3u8?token=1').kind,
        BrowserLinkKind.download,
      );
      expect(
        classifyLink('https://pan.example.test/v/clip.mp4').kind,
        BrowserLinkKind.download,
      );
    });

    test('未知后缀与无后缀直链要先问服务器', () {
      expect(
        classifyLink('https://pan.example.test/dl/file.weird').kind,
        BrowserLinkKind.probe,
      );
      expect(
        classifyLink('https://pan.example.test/dl/123456?sign=abc').kind,
        BrowserLinkKind.probe,
      );
      expect(
        classifyLink('https://pan.example.test/dl/123456/f').kind,
        BrowserLinkKind.probe,
      );
    });

    test('网页后缀照旧当网页', () {
      for (final url in [
        'https://pan.example.test/index.html',
        'https://pan.example.test/s.php?id=1',
        'https://pan.example.test/about.htm',
      ]) {
        expect(classifyLink(url).kind, BrowserLinkKind.navigate, reason: url);
      }
    });

    test('APK 仍是安装包（要确认的那种）', () {
      expect(
        classifyLink('https://pan.example.test/a.apk?sign=1').kind,
        BrowserLinkKind.apk,
      );
      expect(isInstallableFile(url: 'https://pan.example.test/a.apk'), isTrue);
    });

    test('HEAD 说是安装包，也算安装包', () {
      expect(
        isInstallableFile(
          url: 'https://pan.example.test/dl/1',
          mimeType: apkMime,
        ),
        isTrue,
      );
      expect(
        isInstallableFile(
          url: 'https://pan.example.test/dl/1',
          mimeType: 'image/png',
        ),
        isFalse,
      );
    });
  });

  group('HEAD 判定', () {
    test('只有 HTML 算网页', () {
      expect(
        headIntentOf(statusCode: 200, contentType: 'text/html; charset=utf-8'),
        ProbeIntent.page,
      );
      expect(
        headIntentOf(statusCode: 200, contentType: 'application/xhtml+xml'),
        ProbeIntent.page,
      );
      for (final type in [
        'image/png',
        'image/jpeg',
        'application/pdf',
        'application/zip',
        'application/octet-stream',
        'audio/mpeg',
        'video/mp4',
        'application/vnd.android.package-archive',
      ]) {
        expect(
          headIntentOf(statusCode: 200, contentType: type),
          ProbeIntent.download,
          reason: type,
        );
      }
    });

    test('超时、4xx/5xx、没给类型都判不了，交给页面兜底', () {
      // 超时：调用方没有状态码。
      expect(headIntentOf(statusCode: null, contentType: 'text/html'), isNull);
      expect(headIntentOf(statusCode: 403, contentType: 'image/png'), isNull);
      expect(headIntentOf(statusCode: 200), isNull);
    });
  });

  group('落盘文件名', () {
    test('Content-Disposition 的 filename* 优先，中文能还原', () {
      expect(
        downloadFileNameOf(
          'https://pan.example.test/dl/1',
          disposition: "attachment; filename*=UTF-8''%E9%A3%8E%E9%93%83.zip",
        ),
        '风铃.zip',
      );
    });

    test('filename= 里的中文按 UTF-8 还原（头本身是按 latin-1 读出来的）', () {
      final mojibake = latin1.decode(utf8.encode('风铃.zip'));
      expect(
        downloadFileNameOf(
          'https://pan.example.test/dl/1',
          disposition: 'attachment; filename="$mojibake"',
        ),
        '风铃.zip',
      );
    });

    test('没有头就用 URL 末段；名字没后缀时按 MIME 补', () {
      expect(
        downloadFileNameOf('https://pan.example.test/a/%E7%85%A7%E7%89%87.png'),
        '照片.png',
      );
      expect(
        downloadFileNameOf(
          'https://pan.example.test/img?id=7',
          mimeType: 'image/jpeg',
        ),
        'img.jpg',
      );
      expect(downloadFileNameOf('https://pan.example.test/'), 'download');
      expect(downloadFileNameOf(''), 'download');
    });

    test('文件名里的路径分隔符与控制字符被清掉，跑不出下载目录', () {
      expect(
        downloadFileNameOf(
          'https://pan.example.test/dl/1',
          disposition: 'attachment; filename="../../etc/passwd"',
        ),
        'passwd',
      );
      expect(
        downloadFileNameOf(
          'https://pan.example.test/dl/1',
          disposition: 'attachment; filename="a:b*c?.bin"',
        ),
        'a_b_c_.bin',
      );
    });
  });
}
