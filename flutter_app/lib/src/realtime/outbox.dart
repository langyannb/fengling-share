import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../network/json_convert.dart';
import 'ws_protocol.dart';

/// 待确认发送队列。
///
/// 发出前先落盘，收到 `ack` 才删；断线/超时时条目留在里面，下次连上按顺序重发。
/// 服务端用 `UNIQUE(user_id, client_msg_id)` + `LookupClientMsg` 保证重复提交只会
/// 得到同一个消息 id，所以补发不会产生重复消息。
class Outbox {
  Outbox(this._prefs);

  static const key = 'ws_outbox';

  final SharedPreferences _prefs;

  Future<List<OutgoingSend>> all() async {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (JsonConvert.asMap(item) case final map?)
            OutgoingSend.fromData(map),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// 同 `client_msg_id` 覆盖：补发时不会在队列里叠出两份。
  ///
  /// shortcut: 读-改-写没有加锁，两条并发 ack 可能把已确认的条目写回去；
  /// 服务端按 `client_msg_id` 幂等，重发的代价只是多一次 ack，后续会再被删掉。
  Future<void> add(OutgoingSend send) async {
    if (send.clientMsgId.isEmpty) return;
    final list = await all();
    final next = <OutgoingSend>[];
    var replaced = false;
    for (final item in list) {
      if (item.clientMsgId == send.clientMsgId) {
        next.add(send); // 原地替换，保持入队顺序（重发时先发最早的那条）
        replaced = true;
      } else {
        next.add(item);
      }
    }
    if (!replaced) next.add(send);
    await _save(next);
  }

  Future<void> remove(String clientMsgId) async {
    final list = await all();
    if (!list.any((item) => item.clientMsgId == clientMsgId)) return;
    await _save([
      for (final item in list)
        if (item.clientMsgId != clientMsgId) item,
    ]);
  }

  Future<void> clear() => _prefs.remove(key);

  Future<void> _save(List<OutgoingSend> list) => _prefs.setString(
        key,
        jsonEncode([for (final item in list) item.toData()]),
      );
}
