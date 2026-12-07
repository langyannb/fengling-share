import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/realtime/ws_protocol.dart';

void main() {
  group('信封', () {
    test('解析 type/data', () {
      final frame = WsFrame.tryParse(
        '{"type":"hello","data":{"user_id":7}}',
      );
      expect(frame, isNotNull);
      expect(frame!.type, 'hello');
      expect(frame.data['user_id'], 7);
    });

    test('error 帧的 code/msg 在顶层，不在 data 里', () {
      final frame = WsFrame.tryParse('{"type":"error","code":403,"msg":"你已被禁言"}')!;
      expect(frame.data, isEmpty);
      expect(frame.code, 403);
      expect(frame.msg, '你已被禁言');
    });

    test('二进制帧按 UTF-8 解', () {
      final frame = WsFrame.tryParse(utf8.encode('{"type":"pong","data":{}}'));
      expect(frame?.type, 'pong');
    });

    test('非 JSON / 缺 type 返回 null', () {
      expect(WsFrame.tryParse('not json'), isNull);
      expect(WsFrame.tryParse('{"data":{}}'), isNull);
      expect(WsFrame.tryParse('[1,2]'), isNull);
    });
  });

  group('hello（HelloData）', () {
    test('字段与 ws/protocol.go 对齐', () {
      final hello = HelloFrame.fromData({
        'user_id': 7,
        'server_time': 1700000000,
        'heartbeat_sec': 15,
        'cursor': {'pm_id': 11, 'group_id': 22},
        'features': ['send_ack', 'read', 'typing'],
      });
      expect(hello.userId, 7);
      expect(hello.serverTime, 1700000000);
      expect(hello.heartbeatSec, 15);
      expect(hello.cursor.pmId, 11);
      expect(hello.cursor.groupId, 22);
      expect(hello.features, containsAll(['send_ack', 'read', 'typing']));
    });

    test('heartbeat_sec 缺失/为 0 时用服务端常量 15', () {
      expect(HelloFrame.fromData({}).heartbeatSec, 15);
      expect(HelloFrame.fromData({'heartbeat_sec': 0}).heartbeatSec, 15);
    });
  });

  test('ack（AckData）支持 conv_id/group_id omitempty', () {
    final pm = SendAck.fromData({
      'client_msg_id': 'c1',
      'id': 42,
      'conv_id': 3,
      'created_at': '2026-12-06 10:00:00',
    });
    expect(pm.clientMsgId, 'c1');
    expect(pm.id, 42);
    expect(pm.convId, 3);
    expect(pm.groupId, 0);

    final group = SendAck.fromData({
      'client_msg_id': 'c2',
      'id': 43,
      'group_id': 9,
      'created_at': '',
    });
    expect(group.groupId, 9);
    expect(group.convId, 0);
  });

  group('推来的消息（PmMsg/GroupMsg）', () {
    test('pm 字段', () {
      final event = PmMessageEvent.fromData({
        'id': 5,
        'conv_id': 3,
        'from_user': 9,
        'nickname': '阿三',
        'username': 'san',
        'content': '在吗',
        'image': '',
        'image_w': 0,
        'image_h': 0,
        'video': '',
        'video_w': 0,
        'video_h': 0,
        'video_duration': 0,
        'video_size': 0,
        'msg_type': '',
        'created_at': '2026-12-06 10:00:00',
        'client_msg_id': 'x1',
      });
      expect(event.id, 5);
      expect(event.convId, 3);
      expect(event.fromUser, 9);
      expect(event.nickname, '阿三');
      expect(event.clientMsgId, 'x1');
    });

    test('group 的 at_me/at_all/muted 按 0/1 解析成 bool', () {
      final event = GroupMessageEvent.fromData({
        'id': 20,
        'group_id': 7,
        'group_name': '群',
        'user_id': 9,
        'nickname': '阿三',
        'content': '@你',
        'at_me': 1,
        'at_all': 0,
        'muted': 1,
      });
      expect(event.atMe, isTrue);
      expect(event.atAll, isFalse);
      expect(event.muted, isTrue);
      expect(event.groupName, '群');
    });

    test('read/typing 字段', () {
      final read = ReadEvent.fromData({
        'conv_id': 3,
        'user_id': 9,
        'last_read_id': 18,
      });
      expect(read.convId, 3);
      expect(read.groupId, 0);
      expect(read.lastReadId, 18);
      expect(ReadEvent.fromData({'group_id': 7, 'user_id': 9, 'last_read_id': 1}).groupId, 7);

      final typing = TypingEvent.fromData({'group_id': 7, 'user_id': 9});
      expect(typing.groupId, 7);
      expect(typing.userId, 9);

      final recall = RecallEvent.fromData({
        'message_id': 6,
        'group_id': 1,
        'user_id': 2,
      });
      expect(recall.messageId, 6);
      expect(recall.groupId, 1);
      expect(recall.convId, 0);
      expect(recall.userId, 2);

      final pmRecall = RecallEvent.fromData({
        'message_id': 3,
        'conv_id': 1,
        'user_id': 3,
      });
      expect(pmRecall.messageId, 3);
      expect(pmRecall.convId, 1);
      expect(pmRecall.groupId, 0);
    });
  });

  group('发出的帧', () {
    test('send 的 data key 与 SendData 的 json tag 完全一致', () {
      const send = OutgoingSend(clientMsgId: 'c1', toUser: 2, content: 'hi');
      // 字段名来自 fengling-server/ws/protocol.go 的 SendData：
      // client_msg_id,to_user,conv_id,group_id,content,image,image_w,image_h,
      // video,video_w,video_h,video_duration,video_size,msg_type,at,at_all,quote_id
      expect(send.toData().keys.toSet(), {
        'client_msg_id',
        'to_user',
        'conv_id',
        'group_id',
        'content',
        'image',
        'image_w',
        'image_h',
        'video',
        'video_w',
        'video_h',
        'video_duration',
        'video_size',
        'msg_type',
        'at',
        'at_all',
        'quote_id',
      });
      final frame = jsonDecode(send.toFrame()) as Map<String, dynamic>;
      expect(frame['type'], 'send');
      expect((frame['data'] as Map)['at_all'], 0);
      expect((frame['data'] as Map)['at'], isEmpty);
    });

    test('at_all 为 true 时发 1（服务端 SendData.AtAll 是 int）', () {
      const send = OutgoingSend(
        clientMsgId: 'c1',
        groupId: 7,
        content: '@所有人',
        at: [1, 2],
        atAll: true,
        quoteId: 3,
      );
      final data = jsonDecode(send.toFrame())['data'] as Map<String, dynamic>;
      expect(data['at'], [1, 2]);
      expect(data['at_all'], 1);
      expect(data['quote_id'], 3);
      expect(data['group_id'], 7);
    });

    test('read / typing / ping 帧', () {
      expect(
        jsonDecode(encodeReadFrame(convId: 3, lastReadId: 55)),
        {
          'type': 'read',
          'data': {'conv_id': 3, 'group_id': 0, 'last_read_id': 55},
        },
      );
      expect(
        jsonDecode(encodeTypingFrame(groupId: 7)),
        {
          'type': 'typing',
          'data': {'conv_id': 0, 'group_id': 7},
        },
      );
      expect(jsonDecode(encodePingFrame()), {'type': 'ping'});
    });
  });
}
