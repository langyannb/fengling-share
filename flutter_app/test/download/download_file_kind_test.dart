import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/download_file_kind.dart';

void main() {
  DownloadFileKind kind(String mimeType, String fileName) =>
      downloadFileKindOf(mimeType: mimeType, fileName: fileName);

  test('MIME 优先于后缀', () {
    expect(kind('image/png', 'x.zip'), DownloadFileKind.image);
    expect(kind('video/mp4', 'x.txt'), DownloadFileKind.video);
    expect(kind('application/zip', 'x.jpg'), DownloadFileKind.archive);
    expect(
      kind('application/vnd.android.package-archive', 'x.zip'),
      DownloadFileKind.apk,
    );
  });

  test('MIME 带参数也能认', () {
    expect(kind('text/plain; charset=utf-8', 'x'), DownloadFileKind.document);
  });

  test('octet-stream / 空 MIME 按后缀推', () {
    expect(
      kind('application/octet-stream', '相册.JPG'),
      DownloadFileKind.image,
    );
    expect(kind('', '电影.mkv'), DownloadFileKind.video);
    expect(kind('', '包.7z'), DownloadFileKind.archive);
    expect(kind('', '说明书.pdf'), DownloadFileKind.document);
    expect(kind('', 'app.apk'), DownloadFileKind.apk);
    expect(kind('', '神秘文件'), DownloadFileKind.other);
  });

  test('打开时给的 MIME：Content-Type 优先，否则按后缀', () {
    expect(
      openMimeTypeOf(mimeType: 'application/x-rar-compressed', fileName: 'a.zip'),
      'application/x-rar-compressed',
    );
    expect(
      openMimeTypeOf(mimeType: 'application/octet-stream', fileName: 'a.png'),
      'image/png',
    );
    expect(
      openMimeTypeOf(mimeType: '', fileName: 'a.mkv'),
      'video/x-matroska',
    );
    expect(openMimeTypeOf(mimeType: '', fileName: 'a.unknownext'), '*/*');
  });
}
