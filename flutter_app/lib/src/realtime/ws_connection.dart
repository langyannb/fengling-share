import 'dart:async';
import 'dart:io';

import '../network/api_exception.dart';
import 'catchup.dart';
import 'outbox.dart';
import 'reconnect_policy.dart';
import 'ws_cursor_store.dart';
import 'ws_errors.dart';
import 'ws_protocol.dart';

/// 建立连接的注入点：默认 `dart:io` 的 [WebSocket.connect]，测试里换成假服务端。
typedef WsDial = Future<WebSocket> Function(Uri uri, String token);

enum RealtimeStatus {
  /// 没在跑（还没 start、已 stop、或在后台）。
  offline,

  /// 第一次连接中。
  connecting,

  /// 已连上并收到 hello。
  connected,

  /// 断了，等退避后重连。
  reconnecting,

  /// token 失效，已停止自动重连；重新登录后调 [WsConnection.start]。
  unauthorized,
}

class RealtimeState {
  const RealtimeState({
    required this.status,
    this.attempt = 0,
    this.nextRetry,
    this.lastError,
  });

  final RealtimeStatus status;

  /// 连续失败次数（连上后归零）。
  final int attempt;

  /// [RealtimeStatus.reconnecting] 时下一次重连的等待时长。
  final Duration? nextRetry;

  final RealtimeException? lastError;

  bool get isOnline => status == RealtimeStatus.connected;

  @override
  String toString() => 'RealtimeState(${status.name}, attempt: $attempt, '
      'next: ${nextRetry?.inMilliseconds}ms, error: $lastError)';
}

/// WebSocket 实时通道（M1b）。
///
/// 这里只做传输：连接生命周期、心跳、重连、游标补拉、outbox 补发。
/// 消息怎么展示、要不要通知由上层决定（M1 不接 UI）。
///
/// - 握手：`/ws?pm_id=&group_id=` + `Authorization: Bearer`，成功后等服务端 `hello`。
/// - 心跳：按 `hello.heartbeat_sec` 发应用层 `ping`（服务端回 `pong`）；
///   `heartbeat_sec * 3` 内一帧都没收到就判定死连接并重连。
/// - 断线：1s→30s 指数退避 + 抖动；连上后归零。
/// - 重连后先按游标 HTTP 补拉断线窗口里的消息（`/ws` 不会重放历史），再补发 outbox。
class WsConnection {
  WsConnection({
    required Uri Function() endpoint,
    required String Function() token,
    required RealtimeCursorStore cursors,
    required Outbox outbox,
    required WsDial dial,
    CatchUpSource? catchUp,
    ReconnectPolicy? reconnect,
    Future<void> Function()? verifyToken,
    this.ackTimeout = const Duration(seconds: 15),
    this.connectTimeout = const Duration(seconds: 10),
    this.heartbeatPeriodOverride,
  })  : _endpoint = endpoint,
        _token = token,
        _cursors = cursors,
        _outbox = outbox,
        _dial = dial,
        _catchUp = catchUp ?? const NoopCatchUpSource(),
        _backoff = reconnect ?? ReconnectPolicy(),
        _verifyToken = verifyToken;

  final Uri Function() _endpoint;
  final String Function() _token;
  final RealtimeCursorStore _cursors;
  final Outbox _outbox;
  final WsDial _dial;
  final CatchUpSource _catchUp;
  final ReconnectPolicy _backoff;

  /// 握手失败时用一次廉价 HTTP 调用确认 token 是否失效（`/ws` 的 401 在手握阶段
  /// 拿不到状态码，`WebSocket.connect` 只会抛一个没有状态码的异常）。
  final Future<void> Function()? _verifyToken;

  final Duration ackTimeout;
  final Duration connectTimeout;

  /// 只给测试用（把 15 秒心跳压到几十毫秒）；线上不传，按 hello 的值走。
  final Duration? heartbeatPeriodOverride;

  final _states = StreamController<RealtimeState>.broadcast();
  final _events = StreamController<RealtimeEvent>.broadcast();
  final _errors = StreamController<RealtimeException>.broadcast();

  final Map<String, Completer<SendAck>> _pending = {};

  RealtimeState _state = const RealtimeState(status: RealtimeStatus.offline);
  WebSocket? _socket;
  StreamSubscription<dynamic>? _frames;
  Completer<void>? _abort;
  Timer? _heartbeat;
  HelloFrame? _hello;
  DateTime _lastInbound = DateTime.now();
  Completer<void>? _wake;

  bool _wanted = false;
  bool _active = true;
  bool _everConnected = false;
  int _generation = 0;
  RealtimeException? _lastError;
  bool _disposed = false;

  RealtimeState get state => _state;

  /// 连接状态流（broadcast，不重放；读当前值用 [state]）。
  Stream<RealtimeState> get states => _states.stream;

  /// 消息/回执流（broadcast，不重放；补拉结果按到达顺序插入）。
  Stream<RealtimeEvent> get events => _events.stream;

  /// 错误流。发送类错误同时会以异常形式抛给 `send()` 的调用方。
  Stream<RealtimeException> get errors => _errors.stream;

  /// 开始连接。重复调用是幂等的；token 失效后重新登录也用它。
  void start() {
    if (_disposed) return;
    _active = true;
    if (_wanted) return;
    _wanted = true;
    _generation++;
    unawaited(_loop(_generation));
  }

  /// 断开并停止自动重连。
  Future<void> stop() async {
    _wanted = false;
    _generation++;
    _wake?.complete();
    _wake = null;
    await _teardown();
    _setState(const RealtimeState(status: RealtimeStatus.offline));
  }

  /// 前台/后台切换。后台断开（Flutter 侧没有常驻前台服务，后台维持连接留到 M4），
  /// 回前台立刻重连并从游标补拉。
  Future<void> setAppActive(bool active) async {
    if (_active == active) return;
    _active = active;
    if (!active) {
      _generation++;
      _wake?.complete();
      _wake = null;
      await _teardown();
      _setState(const RealtimeState(status: RealtimeStatus.offline));
      return;
    }
    if (_wanted && !_disposed) {
      _generation++;
      unawaited(_loop(_generation));
    }
  }

  /// 立刻重连（网络恢复时调；不等退避）。
  Future<void> reconnectNow() async {
    if (_disposed) return;
    _generation++;
    _wake?.complete();
    _wake = null;
    await _teardown();
    if (_wanted && _active) {
      _generation++;
      unawaited(_loop(_generation));
    }
  }

  /// 发一条消息：先落 outbox，收到 `ack` 才删。
  ///
  /// 抛 [RealtimeSendException]：连接不在/写入失败/超时时消息仍在 outbox，
  /// 连上后自动补发；服务端明确拒绝时是 `server`。
  Future<SendAck> send(OutgoingSend message) async {
    if (message.clientMsgId.isEmpty) {
      throw const RealtimeSendException(
        RealtimeErrorKind.notConnected,
        'client_msg_id 不能为空',
      );
    }
    await _outbox.add(message);

    final completer = Completer<SendAck>();
    _pending[message.clientMsgId] = completer;
    if (_socket == null) {
      _pending.remove(message.clientMsgId);
      throw RealtimeSendException(
        RealtimeErrorKind.notConnected,
        '实时通道未连接，消息已排入待发队列',
        clientMsgId: message.clientMsgId,
      );
    }
    if (!_write(message.toFrame())) {
      _pending.remove(message.clientMsgId);
      throw RealtimeSendException(
        RealtimeErrorKind.writeFailed,
        '发送失败，消息已排入待发队列',
        clientMsgId: message.clientMsgId,
      );
    }
    try {
      final ack = await completer.future.timeout(ackTimeout);
      await _outbox.remove(message.clientMsgId);
      return ack;
    } on TimeoutException {
      throw RealtimeSendException(
        RealtimeErrorKind.ackTimeout,
        '服务端未确认，稍后自动补发',
        clientMsgId: message.clientMsgId,
      );
    } finally {
      if (identical(_pending[message.clientMsgId], completer)) {
        _pending.remove(message.clientMsgId);
      }
    }
  }

  /// 已读回执，fire-and-forget。
  bool sendRead({int convId = 0, int groupId = 0, required int lastReadId}) =>
      _write(encodeReadFrame(
        convId: convId,
        groupId: groupId,
        lastReadId: lastReadId,
      ));

  /// 输入中，fire-and-forget。
  bool sendTyping({int convId = 0, int groupId = 0}) =>
      _write(encodeTypingFrame(convId: convId, groupId: groupId));

  Future<void> dispose() async {
    if (_disposed) return;
    await stop();
    _disposed = true;
    await _states.close();
    await _events.close();
    await _errors.close();
  }

  // ---------------------------------------------------------------- 连接循环

  bool _alive(int generation) =>
      !_disposed && _wanted && _active && generation == _generation;

  Future<void> _loop(int generation) async {
    while (_alive(generation)) {
      _setState(RealtimeState(
        status:
            _everConnected ? RealtimeStatus.reconnecting : RealtimeStatus.connecting,
        attempt: _backoff.attempt,
      ));

      WebSocket socket;
      try {
        socket = await _dial(_connectUri(), _token());
      } catch (error) {
        if (!_alive(generation)) return;
        final failure = await _classifyDialFailure(error);
        _report(failure);
        _lastError = failure;
        if (failure.isUnauthorized) {
          _wanted = false;
          _setState(RealtimeState(
            status: RealtimeStatus.unauthorized,
            lastError: failure,
          ));
          return;
        }
        if (!await _waitBeforeRetry(generation, failure)) return;
        continue;
      }
      if (!_alive(generation)) {
        await _closeQuietly(socket);
        return;
      }
      await _serve(socket, generation);
      if (!_alive(generation)) return;
      if (!await _waitBeforeRetry(generation, _lastError)) return;
    }
  }

  Future<void> _serve(WebSocket socket, int generation) async {
    _socket = socket;
    _hello = null;
    _lastInbound = DateTime.now();
    final hello = Completer<HelloFrame>();
    final abort = Completer<void>();
    final closed = Completer<void>();
    _abort = abort;

    final subscription = socket.listen(
      (message) {
        _lastInbound = DateTime.now();
        _onFrame(message, hello);
      },
      onError: (Object error, StackTrace stack) {
        if (!hello.isCompleted) hello.completeError(_transport(error));
        if (!closed.isCompleted) closed.complete();
      },
      onDone: () {
        if (!hello.isCompleted) {
          hello.completeError(const RealtimeException(
            RealtimeErrorKind.handshake,
            '连接在 hello 之前关闭',
          ));
        }
        if (!closed.isCompleted) closed.complete();
      },
      cancelOnError: false,
    );
    _frames = subscription;

    try {
      final helloFrame = await hello.future.timeout(connectTimeout);
      if (!_alive(generation)) return;
      _hello = helloFrame;
      _backoff.reset();
      _everConnected = true;
      _lastError = null;
      _setState(const RealtimeState(status: RealtimeStatus.connected));
      _startHeartbeat();
      // 补拉和补发在后台跑，不挡住收帧。
      unawaited(_afterConnect(helloFrame));
      await Future.any([closed.future, abort.future]);
    } on TimeoutException {
      final failure = RealtimeException(
        RealtimeErrorKind.handshake,
        '连接 ${connectTimeout.inSeconds}s 内没有收到 hello',
      );
      _report(failure);
      _lastError = failure;
    } catch (error) {
      final failure = error is RealtimeException ? error : _transport(error);
      _report(failure);
      _lastError = failure;
    } finally {
      _stopHeartbeat();
      if (identical(_abort, abort)) _abort = null;
      if (identical(_socket, socket)) _socket = null;
      _failPending(const RealtimeSendException(
        RealtimeErrorKind.notConnected,
        '连接已断开',
      ));
      await subscription.cancel();
      if (identical(_frames, subscription)) _frames = null;
      await _closeQuietly(socket);
    }
  }

  /// 连上后：补拉断线窗口 -> 补发 outbox。都失败也不影响连接本身。
  Future<void> _afterConnect(HelloFrame hello) async {
    final hadHistory = _cursors.pmId > 0 || _cursors.groupId > 0;
    // 游标还是 0 的那一维采用服务端基线（= 该表 MAX(id)，语义「从现在开始」）。
    await _cursors.adoptBaseline(
      pmId: hello.cursor.pmId,
      groupId: hello.cursor.groupId,
    );
    if (hadHistory) {
      try {
        final result = await _catchUp.missing(
          pmId: _cursors.pmId,
          groupId: _cursors.groupId,
        );
        for (final event in result.events) {
          _emit(event);
        }
        // 被过滤掉的（自己发的/已撤回）也要推进游标，否则每次重连都重拉。
        await _cursors.markPm(result.pmMaxId);
        await _cursors.markGroup(result.groupMaxId);
      } catch (error) {
        _report(RealtimeException(
          RealtimeErrorKind.catchUp,
          '断线补拉失败: $error',
        ));
      }
    }
    await _flushOutbox();
  }

  Future<void> _flushOutbox() async {
    for (final entry in await _outbox.all()) {
      if (_socket == null) return;
      try {
        await send(entry);
      } on RealtimeException {
        return; // 一条失败就停，等下一次连接
      }
    }
  }

  Future<bool> _waitBeforeRetry(
    int generation,
    RealtimeException? error,
  ) async {
    final wait = _backoff.next();
    _setState(RealtimeState(
      status: RealtimeStatus.reconnecting,
      attempt: _backoff.attempt,
      nextRetry: wait,
      lastError: error,
    ));
    final wake = Completer<void>();
    _wake = wake;
    await Future.any([Future<void>.delayed(wait), wake.future]);
    if (identical(_wake, wake)) _wake = null;
    return _alive(generation);
  }

  Future<RealtimeException> _classifyDialFailure(Object error) async {
    final verify = _verifyToken;
    // 没登录 / 探测本身超时就别当 token 失效，按普通连接失败继续退避。
    if (verify != null && _token().isNotEmpty) {
      try {
        await verify().timeout(const Duration(seconds: 5));
      } on UnauthorizedException catch (e) {
        return RealtimeUnauthorizedException(e.message);
      } catch (_) {
        // 网络本身有问题：不是 token 的锅。
      }
    }
    return _transport(error);
  }

  Uri _connectUri() {
    final base = _endpoint();
    return base.replace(queryParameters: {
      ...base.queryParameters,
      'pm_id': '${_cursors.pmId}',
      'group_id': '${_cursors.groupId}',
    });
  }

  // ------------------------------------------------------------------ 收帧

  void _onFrame(Object? raw, Completer<HelloFrame> hello) {
    final frame = WsFrame.tryParse(raw);
    if (frame == null) {
      _report(const RealtimeException(
        RealtimeErrorKind.protocol,
        '忽略了一条无法解析的帧',
      ));
      return;
    }
    switch (frame.type) {
      case 'hello':
        if (!hello.isCompleted) {
          hello.complete(HelloFrame.fromData(frame.data));
        }
        break;
      case 'ack':
        final ack = SendAck.fromData(frame.data);
        if (ack.clientMsgId.isEmpty) break;
        // 不在这里推进游标：游标表示「已处理到的最大 id」，自己发出去的消息 id
        // 可能大于一条还没送达的来消息，跳过去就会把那条永久漏掉。
        // （补拉时会再次看到自己发的这条，按 mine 过滤后仍会推进游标。）
        _pending.remove(ack.clientMsgId)?.complete(ack);
        break;
      case 'pm':
        final pmEvent = PmMessageEvent.fromData(frame.data);
        if (pmEvent.id <= 0) break;
        unawaited(_cursors.markPm(pmEvent.id));
        _emit(pmEvent);
        break;
      case 'group':
        final groupEvent = GroupMessageEvent.fromData(frame.data);
        if (groupEvent.id <= 0) break;
        unawaited(_cursors.markGroup(groupEvent.id));
        _emit(groupEvent);
        break;
      case 'read':
        _emit(ReadEvent.fromData(frame.data));
        break;
      case 'typing':
        _emit(TypingEvent.fromData(frame.data));
        break;
      case 'recall':
        // 服务端没在 hello.features 里声明 recall 时静默忽略（路由还没切过来）。
        if (_hello?.features.contains('recall') != true) break;
        final recall = RecallEvent.fromData(frame.data);
        if (recall.messageId <= 0) break;
        _emit(recall);
        break;
      case 'pong':
        break;
      case 'error':
        _handleErrorFrame(frame);
        break;
      default:
        break; // 未知帧忽略，向前兼容
    }
  }

  void _handleErrorFrame(WsFrame frame) {
    // error 帧不带 client_msg_id，无法一一对应到某条待确认消息，
    // 只能按「本轮所有在途发送都被拒」处理（旧版也是这么做的）。
    final failure = RealtimeSendException(
      RealtimeErrorKind.server,
      frame.msg == null || frame.msg!.isEmpty ? '实时通道返回错误' : frame.msg!,
      code: frame.code,
    );
    _report(failure);
    _lastError = failure;
    _failPending(failure);
    if (frame.code == 401) _kill();
  }

  void _failPending(RealtimeException failure) {
    for (final completer in _pending.values.toList()) {
      if (!completer.isCompleted) completer.completeError(failure);
    }
    _pending.clear();
  }

  // ------------------------------------------------------------------ 心跳

  void _startHeartbeat() {
    _stopHeartbeat();
    final period = heartbeatPeriodOverride ??
        Duration(seconds: _hello?.heartbeatSec ?? HelloFrame.fallbackHeartbeatSec);
    if (period <= Duration.zero) return;
    _heartbeat = Timer.periodic(period, (_) {
      if (_socket == null) return;
      if (DateTime.now().difference(_lastInbound) >= period * 3) {
        _report(RealtimeException(
          RealtimeErrorKind.heartbeatTimeout,
          '${period.inMilliseconds}ms × 3 没有收到任何帧，判定死连接',
        ));
        _kill();
        return;
      }
      if (!_write(encodePingFrame())) _kill();
    });
  }

  void _stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  /// 结束当前连接（心跳超时/服务端 401）。会让 `_serve` 返回，外层接着退避重连。
  void _kill() {
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    final subscription = _frames;
    // 半开连接上 close() 可能永远等不到对端，这里直接取消订阅，socket 由 finally 关。
    unawaited(subscription?.cancel());
  }

  bool _write(String frame) {
    final socket = _socket;
    if (socket == null) return false;
    try {
      socket.add(frame);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _teardown() async {
    _stopHeartbeat();
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _abort = null;
    final subscription = _frames;
    _frames = null;
    final socket = _socket;
    _socket = null;
    await subscription?.cancel();
    if (socket != null) await _closeQuietly(socket);
    _failPending(const RealtimeSendException(
      RealtimeErrorKind.notConnected,
      '连接已断开',
    ));
  }

  Future<void> _closeQuietly(WebSocket socket) async {
    try {
      await socket.close(WebSocketStatus.normalClosure).timeout(
            const Duration(seconds: 2),
          );
    } catch (_) {
      // 已经断了，或者半开连接等不到对端。
    }
  }

  RealtimeException _transport(Object error) => RealtimeException(
        RealtimeErrorKind.handshake,
        '实时通道连接失败: $error',
      );

  void _report(RealtimeException failure) {
    if (_disposed) return;
    _errors.add(failure);
  }

  void _emit(RealtimeEvent event) {
    if (_disposed) return;
    _events.add(event);
  }

  void _setState(RealtimeState next) {
    _state = next;
    if (!_disposed) _states.add(next);
  }
}
