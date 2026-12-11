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

SocialMessage _message({
  required int id,
  required String content,
  bool recalled = false,
  String nickname = '用户',
}) => SocialMessage(
  id: id,
  groupId: 1,
  userId: 1,
  nickname: nickname,
  avatar: '',
  msgType: 'text',
  content: content,
  image: '',
  imageW: 0,
  imageH: 0,
  video: '',
  videoW: 0,
  videoH: 0,
  videoDuration: 0,
  at: const [],
  quoteId: 0,
  quoteNickname: '',
  quoteContent: '',
  isRecalled: recalled,
  createdAt: '2026-12-01 10:00:00',
  timeText: '10:00',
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

  group('公告编辑权限', () {
    test('只有全站管理员能改公告', () {
      expect(canEditNotice(isSiteAdmin: true), isTrue);
      expect(canEditNotice(isSiteAdmin: false), isFalse);
    });
  });

  group('群资料页操作集', () {
    test('成员：免打扰/置顶/查找/相册/退出', () {
      expect(groupActionsFor(joined: true, isSiteAdmin: false), [
        GroupAction.mute,
        GroupAction.pin,
        GroupAction.search,
        GroupAction.album,
        GroupAction.leave,
      ]);
    });

    test('非成员：只能查找/看相册/加入', () {
      expect(groupActionsFor(joined: false, isSiteAdmin: false), [
        GroupAction.search,
        GroupAction.album,
        GroupAction.join,
      ]);
    });

    test('全站管理员多一个全体禁言', () {
      expect(groupActionsFor(joined: true, isSiteAdmin: true), [
        GroupAction.mute,
        GroupAction.pin,
        GroupAction.search,
        GroupAction.album,
        GroupAction.allMute,
        GroupAction.leave,
      ]);
    });

    test('退出后动作集翻成非成员（列表由服务端重拉）', () {
      final after = groupActionsFor(joined: false, isSiteAdmin: true);
      expect(after, isNot(contains(GroupAction.leave)));
      expect(after, isNot(contains(GroupAction.mute)));
      expect(after, contains(GroupAction.join));
    });
  });

  group('成员分组', () {
    test('群主/管理员/成员顺序，组内保持服务端顺序', () {
      final sections = groupMemberSections([
        _member(id: 4),
        _member(id: 2, role: 'admin'),
        _member(id: 1, role: 'owner'),
        _member(id: 3),
      ]);
      expect(sections.map((section) => section.role), [
        'owner',
        'admin',
        'member',
      ]);
      expect(sections.map((section) => section.label), ['群主', '管理员', '成员']);
      expect(sections[0].members.map((member) => member.id), [1]);
      expect(sections[1].members.map((member) => member.id), [2]);
      expect(sections[2].members.map((member) => member.id), [4, 3]);
    });

    test('没有的角色不出现空分组', () {
      final sections = groupMemberSections([_member(id: 5)]);
      expect(sections, hasLength(1));
      expect(sections.single.role, 'member');
    });

    test('未知角色归到成员', () {
      final sections = groupMemberSections([_member(id: 6, role: 'vip')]);
      expect(sections.single.role, 'member');
      expect(sections.single.members.single.id, 6);
    });
  });

  group('查找聊天记录', () {
    test('按正文匹配、忽略大小写，最新在前', () {
      final results = searchGroupMessages([
        _message(id: 1, content: 'Hello 世界'),
        _message(id: 2, content: 'world'),
        _message(id: 3, content: 'hello world'),
      ], 'HELLO');
      expect(results.map((message) => message.id), [3, 1]);
    });

    test('空关键词与撤回消息不返回', () {
      final messages = [
        _message(id: 1, content: '要撤回的'),
        _message(id: 2, content: '保留的'),
      ];
      expect(searchGroupMessages(messages, '   '), isEmpty);
      expect(
        searchGroupMessages([
          _message(id: 3, content: '撤回的', recalled: true),
        ], '撤回'),
        isEmpty,
      );
    });
  });
}
