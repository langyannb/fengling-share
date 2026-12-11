import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/config/notice.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('HTML 去标签，段落保留换行', () {
    final text = plainNoticeText(
      '<p>第一段</p><p>第二段<br/>下一行</p><ul><li>条目</li></ul>',
    );
    expect(text, '第一段\n第二段\n下一行\n• 条目');
  });

  test('纯文本原样保留，多余空白收紧但不跨行合并', () {
    expect(plainNoticeText('  第一行\n\n第二行  '), '第一行\n\n第二行');
    expect(plainNoticeText('&-不是实体 &amp; 才是'), '&-不是实体 & 才是');
  });

  test('频率：once 同内容只弹一次，换内容再弹', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    const notice = StartupNotice(content: '公告', mode: NoticeMode.once);

    expect(await takeNoticeSlot(notice, prefs), isTrue);
    expect(await takeNoticeSlot(notice, prefs), isFalse);
    expect(
      await takeNoticeSlot(
        const StartupNotice(content: '新公告', mode: NoticeMode.once),
        prefs,
      ),
      isTrue,
    );
  });

  test('频率：daily 同一天只弹一次', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    const notice = StartupNotice(content: '公告', mode: NoticeMode.daily);

    expect(await takeNoticeSlot(notice, prefs), isTrue);
    expect(await takeNoticeSlot(notice, prefs), isFalse);
  });

  test('频率：every 每次都弹，不写已读', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    const notice = StartupNotice(content: '公告', mode: NoticeMode.every);

    expect(await takeNoticeSlot(notice, prefs), isTrue);
    expect(await takeNoticeSlot(notice, prefs), isTrue);
    expect(prefs.getString(noticeOnceKey), isNull);
    expect(prefs.getString(noticeDailyKey), isNull);
  });

  test('mode 未知值按 daily', () {
    expect(noticeModeOf('EVERY'), NoticeMode.every);
    expect(noticeModeOf('once'), NoticeMode.once);
    expect(noticeModeOf(''), NoticeMode.daily);
    expect(noticeModeOf('weekly'), NoticeMode.daily);
  });
}
