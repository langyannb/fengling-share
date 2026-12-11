import 'dart:convert';

import '../network/json_convert.dart';

/// 线上唯一的信封（`fengling-server/ws/protocol.go` 的 `Frame`）：
/// `{"type":"...","data":{...}}`。
///
/// 错误帧是例外：`errorFrame()` 把 `code`/`msg` 放在**顶层**，没有 `data`。
/// 所以 `code`/`msg` 只能从信封上读，不能从 `data` 里读。
class WsFrame {
  const WsFrame({
    required this.type,
    this.data = const {},
    this.code,
    this.msg,
  });

  final String type;
  final Map<String, dynamic> data;
  final int? code;
  final String? msg;

  static WsFrame? tryParse(Object? raw) {
    Object? decoded = raw;
    if (raw is String) {
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        return null;
      }
    } else if (raw is List<int>) {
      try {
        decoded = jsonDecode(utf8.decode(raw));
      } on FormatException {
        return null;
      }
    }
    final map = JsonConvert.asMap(decoded);
    if (map == null) return null;
    final type = JsonConvert.asString(map['type']).trim();
    if (type.isEmpty) return null;
    return WsFrame(
      type: type,
      data: JsonConvert.asMap(map['data']) ?? const {},
      code: JsonConvert.asInt(map['code']),
      msg: JsonConvert.asStringOrNull(map['msg']),
    );
  }
}

/// 服务端 `Cursor`（`ws/protocol.go`）。
class WsCursor {
  const WsCursor({this.pmId = 0, this.groupId = 0});

  final int pmId;
  final int groupId;

  factory WsCursor.fromJson(Map<String, dynamic>? json) => WsCursor(
        pmId: JsonConvert.intOr(json?['pm_id']),
        groupId: JsonConvert.intOr(json?['group_id']),
      );
}

/// `hello` 帧（`HelloData`）。
///
/// `cursor` 是服务端为**这条连接**定的基线：客户端传 `pm_id=0` 时它是该表的
/// `MAX(id)`；传了非零值时它只是把客户端的值回显。别拿它覆盖已有游标。
class HelloFrame {
  const HelloFrame({
    required this.userId,
    required this.serverTime,
    required this.heartbeatSec,
    required this.cursor,
    this.features = const [],
  });

  /// `heartbeatSec` 缺省时按服务端常量 `heartbeatSec = 15` 兜底。
  static const fallbackHeartbeatSec = 15;

  final int userId;
  final int serverTime;
  final int heartbeatSec;
  final WsCursor cursor;
  final List<String> features;

  factory HelloFrame.fromData(Map<String, dynamic> data) {
    final heartbeat = JsonConvert.intOr(data['heartbeat_sec']);
    return HelloFrame(
      userId: JsonConvert.intOr(data['user_id']),
      serverTime: JsonConvert.intOr(data['server_time']),
      heartbeatSec: heartbeat > 0 ? heartbeat : fallbackHeartbeatSec,
      cursor: WsCursor.fromJson(JsonConvert.asMap(data['cursor'])),
      features: JsonConvert.asStringList(data['features']),
    );
  }
}

/// `ack` 帧（`AckData`）。`conv_id`/`group_id` 在 Go 里带 `omitempty`。
class SendAck {
  const SendAck({
    required this.clientMsgId,
    required this.id,
    this.convId = 0,
    this.groupId = 0,
    this.createdAt = '',
  });

  final String clientMsgId;
  final int id;
  final int convId;
  final int groupId;
  final String createdAt;

  factory SendAck.fromData(Map<String, dynamic> data) => SendAck(
        clientMsgId: JsonConvert.asString(data['client_msg_id']),
        id: JsonConvert.intOr(data['id']),
        convId: JsonConvert.intOr(data['conv_id']),
        groupId: JsonConvert.intOr(data['group_id']),
        createdAt: JsonConvert.asString(data['created_at']),
      );
}

/// 服务端推来的实时事件。顺序即到达顺序；补拉结果按 id 升序插入。
sealed class RealtimeEvent {
  const RealtimeEvent();
}

/// `pm` 帧（`PmMsg`）。`to_user` 在 Go 里是 `json:"-"`，线上没有这个字段。
class PmMessageEvent extends RealtimeEvent {
  const PmMessageEvent({
    required this.id,
    required this.convId,
    required this.fromUser,
    required this.nickname,
    this.username = '',
    this.content = '',
    this.image = '',
    this.imageW = 0,
    this.imageH = 0,
    this.video = '',
    this.videoW = 0,
    this.videoH = 0,
    this.videoDuration = 0,
    this.videoSize = 0,
    this.msgType = '',
    this.createdAt = '',
    this.clientMsgId = '',
  });

  final int id;
  final int convId;
  final int fromUser;
  final String nickname;
  final String username;
  final String content;
  final String image;
  final int imageW;
  final int imageH;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final int videoSize;
  final String msgType;
  final String createdAt;
  final String clientMsgId;

  factory PmMessageEvent.fromData(Map<String, dynamic> data) => PmMessageEvent(
        id: JsonConvert.intOr(data['id']),
        convId: JsonConvert.intOr(data['conv_id']),
        fromUser: JsonConvert.intOr(data['from_user']),
        nickname: JsonConvert.asString(data['nickname']),
        username: JsonConvert.asString(data['username']),
        content: JsonConvert.asString(data['content']),
        image: JsonConvert.asString(data['image']),
        imageW: JsonConvert.intOr(data['image_w']),
        imageH: JsonConvert.intOr(data['image_h']),
        video: JsonConvert.asString(data['video']),
        videoW: JsonConvert.intOr(data['video_w']),
        videoH: JsonConvert.intOr(data['video_h']),
        videoDuration: JsonConvert.intOr(data['video_duration']),
        videoSize: JsonConvert.intOr(data['video_size']),
        msgType: JsonConvert.asString(data['msg_type']),
        createdAt: JsonConvert.asString(data['created_at']),
        clientMsgId: JsonConvert.asString(data['client_msg_id']),
      );
}

/// `group` 帧（`GroupMsg`）。`at_me`/`at_all`/`muted` 是逐接收人算的。
class GroupMessageEvent extends RealtimeEvent {
  const GroupMessageEvent({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.userId,
    required this.nickname,
    this.username = '',
    this.content = '',
    this.image = '',
    this.imageW = 0,
    this.imageH = 0,
    this.video = '',
    this.videoW = 0,
    this.videoH = 0,
    this.videoDuration = 0,
    this.videoSize = 0,
    this.atMe = false,
    this.atAll = false,
    this.muted = false,
    this.msgType = '',
    this.createdAt = '',
  });

  final int id;
  final int groupId;
  final String groupName;
  final int userId;
  final String nickname;
  final String username;
  final String content;
  final String image;
  final int imageW;
  final int imageH;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final int videoSize;
  final bool atMe;
  final bool atAll;
  final bool muted;
  final String msgType;
  final String createdAt;

  factory GroupMessageEvent.fromData(Map<String, dynamic> data) =>
      GroupMessageEvent(
        id: JsonConvert.intOr(data['id']),
        groupId: JsonConvert.intOr(data['group_id']),
        groupName: JsonConvert.asString(data['group_name']),
        userId: JsonConvert.intOr(data['user_id']),
        nickname: JsonConvert.asString(data['nickname']),
        username: JsonConvert.asString(data['username']),
        content: JsonConvert.asString(data['content']),
        image: JsonConvert.asString(data['image']),
        imageW: JsonConvert.intOr(data['image_w']),
        imageH: JsonConvert.intOr(data['image_h']),
        video: JsonConvert.asString(data['video']),
        videoW: JsonConvert.intOr(data['video_w']),
        videoH: JsonConvert.intOr(data['video_h']),
        videoDuration: JsonConvert.intOr(data['video_duration']),
        videoSize: JsonConvert.intOr(data['video_size']),
        atMe: JsonConvert.asBool(data['at_me']),
        atAll: JsonConvert.asBool(data['at_all']),
        muted: JsonConvert.asBool(data['muted']),
        msgType: JsonConvert.asString(data['msg_type']),
        createdAt: JsonConvert.asString(data['created_at']),
      );
}

/// `read` 帧（`ReadEvent`）。
class ReadEvent extends RealtimeEvent {
  const ReadEvent({
    this.convId = 0,
    this.groupId = 0,
    required this.userId,
    required this.lastReadId,
  });

  final int convId;
  final int groupId;
  final int userId;
  final int lastReadId;

  factory ReadEvent.fromData(Map<String, dynamic> data) => ReadEvent(
        convId: JsonConvert.intOr(data['conv_id']),
        groupId: JsonConvert.intOr(data['group_id']),
        userId: JsonConvert.intOr(data['user_id']),
        lastReadId: JsonConvert.intOr(data['last_read_id']),
      );
}

/// `typing` 帧（`TypingEvent`）。
class TypingEvent extends RealtimeEvent {
  const TypingEvent({this.convId = 0, this.groupId = 0, required this.userId});

  final int convId;
  final int groupId;
  final int userId;

  factory TypingEvent.fromData(Map<String, dynamic> data) => TypingEvent(
        convId: JsonConvert.intOr(data['conv_id']),
        groupId: JsonConvert.intOr(data['group_id']),
        userId: JsonConvert.intOr(data['user_id']),
      );
}

/// `recall` 帧：消息被撤回。`group_id` / `conv_id` 只有对应会话带。
class RecallEvent extends RealtimeEvent {
  const RecallEvent({
    required this.messageId,
    this.groupId = 0,
    this.convId = 0,
    this.userId = 0,
  });

  final int messageId;
  final int groupId;
  final int convId;
  final int userId;

  factory RecallEvent.fromData(Map<String, dynamic> data) => RecallEvent(
        messageId: JsonConvert.intOr(data['message_id']),
        groupId: JsonConvert.intOr(data['group_id']),
        convId: JsonConvert.intOr(data['conv_id']),
        userId: JsonConvert.intOr(data['user_id']),
      );
}

/// `notify_tap` 帧：原生在点通知进入时补发一次导航目标（不是服务端帧）。
///
/// 冷启动由 `consumeLaunchIntent` 取，热启动由原生立刻推这一帧；两条路径最终都落到
/// `NotificationTapHost`，由它决定跳私聊还是群。
class NotifyTapEvent extends RealtimeEvent {
  const NotifyTapEvent({this.pmConvId = 0, this.groupId = 0});

  final int pmConvId;
  final int groupId;

  factory NotifyTapEvent.fromData(Map<String, dynamic> data) => NotifyTapEvent(
        pmConvId: JsonConvert.intOr(data['pmConvId']),
        groupId: JsonConvert.intOr(data['groupId']),
      );
}

/// 客户端 `send` 帧的负载（`SendData`，字段名逐个对齐 Go 的 json tag）。
///
/// 服务端校验：必须有 `client_msg_id`（≤64 字符）、`group_id`/`to_user`/`conv_id`
/// 三者之一、以及 `content`/`image`/`video` 之一。
class OutgoingSend {
  const OutgoingSend({
    required this.clientMsgId,
    this.toUser = 0,
    this.convId = 0,
    this.groupId = 0,
    this.content = '',
    this.image = '',
    this.imageW = 0,
    this.imageH = 0,
    this.video = '',
    this.videoW = 0,
    this.videoH = 0,
    this.videoDuration = 0,
    this.videoSize = 0,
    this.msgType = '',
    this.at = const [],
    this.atAll = false,
    this.quoteId = 0,
  });

  final String clientMsgId;
  final int toUser;
  final int convId;
  final int groupId;
  final String content;
  final String image;
  final int imageW;
  final int imageH;
  final String video;
  final int videoW;
  final int videoH;
  final int videoDuration;
  final int videoSize;
  final String msgType;
  final List<int> at;
  final bool atAll;
  final int quoteId;

  Map<String, dynamic> toData() => {
        'client_msg_id': clientMsgId,
        'to_user': toUser,
        'conv_id': convId,
        'group_id': groupId,
        'content': content,
        'image': image,
        'image_w': imageW,
        'image_h': imageH,
        'video': video,
        'video_w': videoW,
        'video_h': videoH,
        'video_duration': videoDuration,
        'video_size': videoSize,
        'msg_type': msgType,
        'at': at,
        'at_all': atAll ? 1 : 0,
        'quote_id': quoteId,
      };

  /// 完整帧：`{"type":"send","data":{...}}`。
  String toFrame() => jsonEncode({'type': 'send', 'data': toData()});

  factory OutgoingSend.fromData(Map<String, dynamic> data) => OutgoingSend(
        clientMsgId: JsonConvert.asString(data['client_msg_id']),
        toUser: JsonConvert.intOr(data['to_user']),
        convId: JsonConvert.intOr(data['conv_id']),
        groupId: JsonConvert.intOr(data['group_id']),
        content: JsonConvert.asString(data['content']),
        image: JsonConvert.asString(data['image']),
        imageW: JsonConvert.intOr(data['image_w']),
        imageH: JsonConvert.intOr(data['image_h']),
        video: JsonConvert.asString(data['video']),
        videoW: JsonConvert.intOr(data['video_w']),
        videoH: JsonConvert.intOr(data['video_h']),
        videoDuration: JsonConvert.intOr(data['video_duration']),
        videoSize: JsonConvert.intOr(data['video_size']),
        msgType: JsonConvert.asString(data['msg_type']),
        at: [
          if (data['at'] is List)
            for (final item in data['at'] as List) JsonConvert.intOr(item),
        ],
        atAll: JsonConvert.asBool(data['at_all']),
        quoteId: JsonConvert.intOr(data['quote_id']),
      );
}

String encodeReadFrame({
  int convId = 0,
  int groupId = 0,
  required int lastReadId,
}) =>
    jsonEncode({
      'type': 'read',
      'data': {
        'conv_id': convId,
        'group_id': groupId,
        'last_read_id': lastReadId,
      },
    });

String encodeTypingFrame({int convId = 0, int groupId = 0}) => jsonEncode({
      'type': 'typing',
      'data': {'conv_id': convId, 'group_id': groupId},
    });

/// 应用层心跳：服务端 `handleFrame` 收到 `ping` 回 `pong`。
/// WebSocket 控制帧的 ping/pong 由 dart:io 内部处理，暴露不出来，所以自己发。
String encodePingFrame() => '{"type":"ping"}';
