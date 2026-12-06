import 'dart:math';

import '../network/api_client.dart';
import '../network/json_convert.dart';
import 'ws_protocol.dart';

/// 补拉结果：事件 + 本次见到的最大 id（可能包含被过滤掉的「自己发的/已撤回」消息，
/// 它们也要推进游标，否则每次重连都会重拉一遍）。
class CatchUpResult {
  const CatchUpResult({
    this.events = const [],
    this.pmMaxId = 0,
    this.groupMaxId = 0,
  });

  final List<RealtimeEvent> events;
  final int pmMaxId;
  final int groupMaxId;
}

/// 断线窗口的补齐。
///
/// `/ws` 只把**连接建立之后**入库并 fanout 的消息推给客户端，不会重放历史
/// （旧 SSE 是在 `sse_run()` 的服务端循环里按游标补的，WS 没有这段）。
/// 所以新客户端断线后的缺口只能走 HTTP 的 `after_id` 查询补。
abstract class CatchUpSource {
  Future<CatchUpResult> missing({required int pmId, required int groupId});
}

class NoopCatchUpSource implements CatchUpSource {
  const NoopCatchUpSource();

  @override
  Future<CatchUpResult> missing({required int pmId, required int groupId}) async =>
      const CatchUpResult();
}

/// 用 `pm_conversations`/`social_groups` 找出有更新的会话和群，
/// 再用 `pm_messages?after_id=` / `social_messages?after_id=` 逐页拉。
///
/// 服务端每个接口限 50 条/页；积压更多时分页拉，但单会话/单群最多
/// [maxPagesPerTarget] 页（shortcut: 积压超过 250 条时只补齐到最近 250 条，
/// 再往前的历史由聊天页按需加载）。
class HttpCatchUpSource implements CatchUpSource {
  HttpCatchUpSource(
    this._api, {
    this.pageSize = 50,
    this.maxPagesPerTarget = 5,
  });

  final ApiClient _api;
  final int pageSize;
  final int maxPagesPerTarget;

  @override
  Future<CatchUpResult> missing({
    required int pmId,
    required int groupId,
  }) async {
    final collector = _Collector();
    await _pullPrivate(collector, pmId);
    await _pullGroups(collector, groupId);
    return CatchUpResult(
      events: collector.events,
      pmMaxId: collector.pmMax,
      groupMaxId: collector.groupMax,
    );
  }

  Future<void> _pullPrivate(_Collector collector, int cursor) async {
    final conversations = _rows(await _api.call('pm_conversations'));
    for (final conv in conversations) {
      final convId = JsonConvert.intOr(conv['conv_id']);
      final lastId = _lastId(conv['last']);
      if (convId <= 0 || lastId <= cursor) continue;

      final other = JsonConvert.asMap(conv['user']);
      final otherId = JsonConvert.intOr(other?['id']);
      final nickname = JsonConvert.asString(other?['nickname']).isEmpty
          ? '用户$otherId'
          : JsonConvert.asString(other?['nickname']);
      final username = JsonConvert.asString(other?['username']);

      var after = cursor;
      for (var page = 0; page < maxPagesPerTarget; page++) {
        final rows = _rows(await _api.call('pm_messages', params: {
          'conv_id': convId,
          'after_id': after,
          'limit': pageSize,
        }));
        if (rows.isEmpty) break;
        for (final row in rows) {
          final id = JsonConvert.intOr(row['id']);
          if (id <= 0) continue;
          after = max(after, id);
          collector.pmMax = max(collector.pmMax, id);
          if (id <= cursor) continue;
          // 与 WS 推送口径一致：自己发的、已撤回的不推。
          if (JsonConvert.asBool(row['mine']) ||
              JsonConvert.asBool(row['is_recalled'])) {
            continue;
          }
          collector.events.add(PmMessageEvent(
            id: id,
            convId: JsonConvert.intOr(row['conv_id'], convId),
            fromUser: JsonConvert.intOr(row['user_id'], otherId),
            nickname: nickname,
            username: username,
            content: JsonConvert.asString(row['content']),
            image: JsonConvert.asString(row['image']),
            imageW: JsonConvert.intOr(row['image_w']),
            imageH: JsonConvert.intOr(row['image_h']),
            video: JsonConvert.asString(row['video']),
            videoW: JsonConvert.intOr(row['video_w']),
            videoH: JsonConvert.intOr(row['video_h']),
            videoDuration: JsonConvert.intOr(row['video_duration']),
            videoSize: JsonConvert.intOr(row['video_size']),
            msgType: JsonConvert.asString(row['msg_type']),
            createdAt: JsonConvert.asString(row['created_at']),
          ));
        }
        if (rows.length < pageSize) break;
      }
    }
  }

  Future<void> _pullGroups(_Collector collector, int cursor) async {
    final groups = _rows(await _api.call('social_groups'));
    for (final group in groups) {
      final groupId = JsonConvert.intOr(group['id']);
      final lastId = _lastId(group['last_message']);
      if (groupId <= 0 || lastId <= cursor) continue;
      // 非成员的群拿不到 WS fanout，补拉也不该造出事件。
      if (!JsonConvert.asBool(group['is_member'])) continue;

      final groupName = JsonConvert.asString(group['name']);
      final muted = JsonConvert.asBool(group['muted']);

      var after = cursor;
      for (var page = 0; page < maxPagesPerTarget; page++) {
        final data = await _api.call('social_messages', params: {
          'group_id': groupId,
          'after_id': after,
          'limit': pageSize,
        });
        final rows = _rows(data);
        if (rows.isEmpty) break;
        final myId = JsonConvert.intOr(JsonConvert.asMap(data)?['my_id']);
        for (final row in rows) {
          final id = JsonConvert.intOr(row['id']);
          if (id <= 0) continue;
          after = max(after, id);
          collector.groupMax = max(collector.groupMax, id);
          if (id <= cursor) continue;
          if (JsonConvert.intOr(row['user_id']) == myId) continue;
          if (JsonConvert.asBool(row['is_recalled'])) continue;
          final at = [
            if (row['at'] is List)
              for (final item in row['at'] as List) JsonConvert.intOr(item),
          ];
          collector.events.add(GroupMessageEvent(
            id: id,
            groupId: JsonConvert.intOr(row['group_id'], groupId),
            groupName:
                JsonConvert.asString(row['group_name'], groupName).isEmpty
                    ? groupName
                    : JsonConvert.asString(row['group_name']),
            userId: JsonConvert.intOr(row['user_id']),
            nickname: JsonConvert.asString(row['nickname']),
            content: JsonConvert.asString(row['content']),
            image: JsonConvert.asString(row['image']),
            imageW: JsonConvert.intOr(row['image_w']),
            imageH: JsonConvert.intOr(row['image_h']),
            video: JsonConvert.asString(row['video']),
            videoW: JsonConvert.intOr(row['video_w']),
            videoH: JsonConvert.intOr(row['video_h']),
            videoDuration: JsonConvert.intOr(row['video_duration']),
            videoSize: JsonConvert.intOr(row['video_size']),
            atMe: myId > 0 && at.contains(myId),
            atAll: at.contains(0),
            muted: muted,
            msgType: JsonConvert.asString(row['msg_type']),
            createdAt: JsonConvert.asString(row['created_at']),
          ));
        }
        if (rows.length < pageSize) break;
      }
    }
  }

  static int _lastId(Object? last) {
    final map = JsonConvert.asMap(last);
    return map == null ? 0 : JsonConvert.intOr(map['id']);
  }

  /// 信封 `data.list`，非数组时当空（接口返回形状不符不该把连接搞挂）。
  static List<Map<String, dynamic>> _rows(Object? data) {
    final list = JsonConvert.asMap(data)?['list'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (JsonConvert.asMap(item) case final map?) map,
    ];
  }
}

class _Collector {
  final events = <RealtimeEvent>[];
  int pmMax = 0;
  int groupMax = 0;
}
