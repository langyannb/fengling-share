import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/social/group_rules.dart';

SocialGroupMember _member({
  int id = 8,
  String role = 'member',
  int isAdmin = 0,
  int muted = 0,
  String muteLeft = '',
}) => SocialGroupMember(
  id: id,
  username: 'u$id',
  nickname: '用户$id',
  avatar: '',
  role: role,
  globalRole: isAdmin == 1 ? 'admin' : 'user',
  isAdmin: isAdmin,
  joinedAt: '2026-12-01 10:00:00',
  muted: muted,
  muteLeft: muteLeft,
  muteReason: '',
);

void main() {
  group('成员角色权限', () {
    test('群角色文案', () {
      expect(memberRoleLabel('owner'), '群主');
      expect(memberRoleLabel('admin'), '管理员');
      expect(memberRoleLabel('member'), '成员');
      expect(memberRoleLabel(''), '成员');
    });

    test('只有全站管理员能操作普通成员', () {
      final target = _member();
      expect(
        canModerateMember(isSiteAdmin: true, target: target, myId: 1),
        isTrue,
      );
      expect(
        canModerateMember(isSiteAdmin: false, target: target, myId: 1),
        isFalse,
      );
    });

    test('不能操作自己或另一个全站管理员', () {
      final self = _member(id: 1);
      expect(
        canModerateMember(isSiteAdmin: true, target: self, myId: 1),
        isFalse,
      );
      final otherAdmin = _member(id: 9, isAdmin: 1);
      expect(
        canModerateMember(isSiteAdmin: true, target: otherAdmin, myId: 1),
        isFalse,
      );
    });
  });

  group('禁言状态', () {
    test('未禁言没有文案', () {
      expect(muteStatusText(_member()), isNull);
    });

    test('禁言中带剩余时间', () {
      expect(
        muteStatusText(_member(muted: 1, muteLeft: '还剩 9 分钟')),
        '禁言中 · 还剩 9 分钟',
      );
    });

    test('永久禁言只有状态', () {
      expect(muteStatusText(_member(muted: 1)), '禁言中');
    });
  });

  group('群公告', () {
    test('空白公告显示占位', () {
      expect(noticeText(''), '暂无公告');
      expect(noticeText('   \n '), '暂无公告');
    });

    test('长公告标记为需要展开', () {
      expect(isLongNotice('短公告'), isFalse);
      expect(isLongNotice('字' * (noticePreviewLimit + 1)), isTrue);
      expect(noticeText(' 公告 '), '公告');
    });
  });

  group('视频上限', () {
    test('未超过上限返回 null', () {
      expect(videoSizeError(maxMb: 100, bytes: 100 * 1024 * 1024), isNull);
    });

    test('超过上限给明确文案', () {
      final message = videoSizeError(
        maxMb: 10,
        bytes: 12 * 1024 * 1024,
      );
      expect(message, contains('视频不能超过 10 MB'));
      expect(message, contains('12.0 MB'));
    });

    test('上限为 0 时提示未配置', () {
      expect(videoSizeError(maxMb: 0, bytes: 1), '视频大小上限未配置');
    });

    test('时长上限 60 分钟', () {
      expect(videoDurationError(0), isNull);
      expect(videoDurationError(60 * 60), isNull);
      expect(videoDurationError(60 * 60 + 1), contains('视频不能超过 60 分钟'));
    });
  });

  group('相册空态', () {
    test('空相册有标题和说明', () {
      expect(albumEmptyLabel(), '还没有图片');
      expect(albumEmptyDescription(), isNotEmpty);
    });
  });
}
