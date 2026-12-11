import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 极简 WS 服务端替身：只实现 `/ws` 的握手和「读帧/写帧」。
///
/// 用它跑传输层测试，不依赖真实服务端（线上 `/internal/publish` 默认关闭，
/// 也联调不到真实推送）。
class FakeWsServer {
  FakeWsServer._(this._http);

  final HttpServer _http;
  final List<FakeWsSession> _sessions = [];
  final List<FakeWsSession> _queue = [];
  Completer<void>? _waiter;
  bool _closed = false;

  static Future<FakeWsServer> start() async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final server = FakeWsServer._(http);
    http.listen((request) async {
      if (request.uri.path != '/ws') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        final session = FakeWsSession(socket, request);
        server._sessions.add(session);
        server._queue.add(session);
        server._waiter?.complete();
        server._waiter = null;
      } catch (_) {
        // 客户端在握手途中跑了：测试不关心。
      }
    });
    return server;
  }

  Uri get uri => Uri.parse('ws://127.0.0.1:${_http.port}/ws');

  int get port => _http.port;

  List<FakeWsSession> get sessions => List.unmodifiable(_sessions);

  /// 按连接顺序取下一个会话；没有就等。
  Future<FakeWsSession> next() async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (_queue.isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        throw StateError('等待新的 WS 连接超时');
      }
      _waiter ??= Completer<void>();
      await _waiter!.future;
    }
    return _queue.removeAt(0);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final session in _sessions) {
      await session.close();
    }
    await _http.close(force: true);
  }
}

class FakeWsSession {
  FakeWsSession(this.socket, this.request) {
    socket.listen(
      (message) {
        final text =
            message is String ? message : utf8.decode(message as List<int>);
        _incoming.add(text);
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map<String, dynamic>) {
            receivedFrames.add(decoded);
            if (respondToPing && decoded['type'] == 'ping') {
              send({'type': 'pong', 'data': {'t': 0}});
            }
          }
        } on FormatException {
          // 测试里不会发非 JSON。
        }
      },
      onDone: () {
        if (!_closed.isCompleted) _closed.complete();
      },
      onError: (Object _) {
        if (!_closed.isCompleted) _closed.complete();
      },
    );
  }

  final WebSocket socket;
  final HttpRequest request;
  final List<Map<String, dynamic>> receivedFrames = [];
  final StreamController<String> _incoming = StreamController.broadcast();
  final Completer<void> _closed = Completer<void>();

  /// 收到 `ping` 是否回 `pong`（测心跳超时时置 false）。
  bool respondToPing = true;

  Stream<String> get incoming => _incoming.stream;

  Map<String, String> get queryParameters => request.uri.queryParameters;

  String? get authorization => request.headers.value('authorization');

  void send(Map<String, dynamic> frame) => socket.add(jsonEncode(frame));

  void sendHello({
    int userId = 7,
    int heartbeatSec = 30,
    int pmCursor = 0,
    int groupCursor = 0,
    List<String> features = const ['send_ack', 'read', 'typing'],
  }) =>
      send({
        'type': 'hello',
        'data': {
          'user_id': userId,
          'server_time': 1700000000,
          'heartbeat_sec': heartbeatSec,
          'cursor': {'pm_id': pmCursor, 'group_id': groupCursor},
          'features': features,
        },
      });

  void sendAck(
    String clientMsgId, {
    int id = 1,
    int convId = 0,
    int groupId = 0,
  }) =>
      send({
        'type': 'ack',
        'data': {
          'client_msg_id': clientMsgId,
          'id': id,
          if (convId > 0) 'conv_id': convId,
          if (groupId > 0) 'group_id': groupId,
          'created_at': '2026-12-06 10:00:00',
        },
      });

  /// 等一条指定 type 的帧（从上次读到的位置往后找）。
  Future<Map<String, dynamic>> nextFrame(
    String type, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      while (_readIndex < receivedFrames.length) {
        final frame = receivedFrames[_readIndex++];
        if (frame['type'] == type) return frame;
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    throw StateError('等待 $type 帧超时');
  }

  int _readIndex = 0;

  Future<void> close([int code = WebSocketStatus.normalClosure]) async {
    if (!_closed.isCompleted) _closed.complete();
    await socket.close(code);
  }
}
