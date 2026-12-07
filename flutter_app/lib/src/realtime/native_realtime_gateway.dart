import 'dart:async';

import 'package:flutter/services.dart';

import '../network/json_convert.dart';
import 'catchup.dart';
import 'native_bridge.dart';
import 'outbox.dart';
import 'realtime_gateway.dart';
import 'realtime_state.dart';
import 'ws_errors.dart';
import 'ws_protocol.dart';

/// 原生桥版实时通道（M4-1，设计 §3.1 方案 C）。
///
/// 连接、退避、心跳、游标、前台服务全在原生；这里只做三件事：
/// 1. 把 EventChannel 的原始帧交给 M1b 的解析器（不新增 schema）；
/// 2. 管 Dart 的 outbox 与「发送 → 等 ack」（outbox 的唯一写者仍是 Dart）；
/// 3. 连上后按原生游标补拉断线窗口（复用 M1b 的 [CatchUpSource]），再补发 outbox。
///
/// 前后台不由 Dart 决定：原生用 Activity 生命周期计数，`setAppActive` 因此是空操作。
class NativeRealtimeGateway implements RealtimeGateway {
  NativeRealtimeGateway({
    required NativeBridge bridge,
    required String Function() token,
    required int Function() userId,
    required Uri Function() endpoint,
    required Outbox outbox,
    CatchUpSource? catchUp,
    this.ackTimeout = const Duration(seconds: 15),
  })  : _bridge = bridge,
        _token = token,
        _userId = userId,
        _endpoint = endpoint,
        _outbox = outbox,
        _catchUp = catchUp ?? const NoopCatchUpSource() {
    _frames = _bridge.frames.listen(_onFrame, onError: _onFrameError);
  }

  final NativeBridge _bridge;
  final String Function() _token;
  final int Function() _userId;
  final Uri Function() _endpoint;
  final Outbox _outbox;
  final CatchUpSource _catchUp;
  final Duration ackTimeout;

  final _states = StreamController<RealtimeState>.broadcast();
  final _events = StreamController<RealtimeEvent>.broadcast();
  final _errors = StreamController<RealtimeException>.broadcast();
  final Map<String, Completer<SendAck>> _pending = {};

  late final StreamSubscription<dynamic> _frames;

  RealtimeState _state = const RealtimeState(status: RealtimeStatus.offline);
  Set<String> _features = const {};
  bool _wanted = false;
  bool _disposed = false;

  @override
  RealtimeState get state => _state;

  @override
  Stream<RealtimeState> get states => _states.stream;

  @override
  Stream<RealtimeEvent> get events => _events.stream;

  @override
  Stream<RealtimeException> get errors => _errors.stream;

  // ------------------------------------------------------------------ 生命周期

  @override
  void start() {
    if (_disposed) return;
    _wanted = true;
    _setState(const RealtimeState(status: RealtimeStatus.connecting));
    unawaited(_pushStart());
  }

  Future<void> _pushStart() async {
    final token = _token();
    if (token.isEmpty) {
      _setState(const RealtimeState(status: RealtimeStatus.offline));
      return;
    }
    try {
      await _bridge.start(
        token: token,
        userId: _userId(),
        endpoint: _endpoint().toString(),
      );
    } catch (error) {
      _report(RealtimeException(
        RealtimeErrorKind.handshake,
        '原生实时层启动失败: $error',
      ));
      _setState(const RealtimeState(status: RealtimeStatus.offline));
    }
  }

  @override
  Future<void> stop() async {
    _wanted = false;
    _failPending(const RealtimeSendException(
      RealtimeErrorKind.notConnected,
      '连接已断开',
    ));
    try {
      await _bridge.stop();
    } catch (_) {
      // 原生层不在（或正在退出）时停不掉连接也无所谓：状态是 offline
    }
    _setState(const RealtimeState(status: RealtimeStatus.offline));
  }

  /// 原生模式下前台/后台由原生判定（Activity 生命周期计数），这里什么都不做。
  @override
  Future<void> setAppActive(bool active) async {}

  @override
  Future<void> reconnectNow() async {
    if (_disposed) return;
    try {
      await _bridge.requestReconnect('dart');
    } catch (error) {
      _report(RealtimeException(
        RealtimeErrorKind.handshake,
        '重连请求失败: $error',
      ));
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _wanted = false;
    await _frames.cancel();
    await _states.close();
    await _events.close();
    await _errors.close();
  }

  // ------------------------------------------------------------------ 发送

  @override
  Future<SendAck> send(OutgoingSend message) async {
    if (message.clientMsgId.isEmpty) {
      throw const RealtimeSendException(
        RealtimeErrorKind.notConnected,
        'client_msg_id 不能为空',
      );
    }
    await _outbox.add(message);

    if (!_state.isOnline) {
      throw RealtimeSendException(
        RealtimeErrorKind.notConnected,
        '实时通道未连接，消息已排入待发队列',
        clientMsgId: message.clientMsgId,
      );
    }

    final completer = Completer<SendAck>();
    _pending[message.clientMsgId] = completer;
    try {
      await _bridge.send(message.toData());
    } catch (error) {
      _pending.remove(message.clientMsgId);
      throw RealtimeSendException(
        error is PlatformException && error.code == 'not_connected'
            ? RealtimeErrorKind.notConnected
            : RealtimeErrorKind.writeFailed,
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

  @override
  bool sendRead({int convId = 0, int groupId = 0, required int lastReadId}) {
    if (!_state.isOnline) return false;
    unawaited(
      _bridge
          .read(convId: convId, groupId: groupId, lastReadId: lastReadId)
          .catchError((Object _) {}),
    );
    return true;
  }

  @override
  bool sendTyping({int convId = 0, int groupId = 0}) {
    if (!_state.isOnline) return false;
    unawaited(
      _bridge
          .typing(convId: convId, groupId: groupId)
          .catchError((Object _) {}),
    );
    return true;
  }

  // ------------------------------------------------------------------ 收帧

  void _onFrame(dynamic raw) {
    final frame = WsFrame.tryParse(raw);
    if (frame == null) {
      _report(const RealtimeException(
        RealtimeErrorKind.protocol,
        '忽略了一条无法解析的帧',
      ));
      return;
    }
    switch (frame.type) {
      case 'state':
        _onState(frame.data);
        break;
      case 'hello':
        _features = HelloFrame.fromData(frame.data).features.toSet();
        break;
      case 'ack':
        final ack = SendAck.fromData(frame.data);
        if (ack.clientMsgId.isEmpty) break;
        _pending.remove(ack.clientMsgId)?.complete(ack);
        break;
      case 'pm':
        final pmEvent = PmMessageEvent.fromData(frame.data);
        if (pmEvent.id <= 0) break;
        // 游标由原生推进；这里只负责把事件交给 UI。
        _emit(pmEvent);
        break;
      case 'group':
        final groupEvent = GroupMessageEvent.fromData(frame.data);
        if (groupEvent.id <= 0) break;
        _emit(groupEvent);
        break;
      case 'read':
        _emit(ReadEvent.fromData(frame.data));
        break;
      case 'typing':
        _emit(TypingEvent.fromData(frame.data));
        break;
      case 'recall':
        if (!_features.contains('recall')) break;
        final recall = RecallEvent.fromData(frame.data);
        if (recall.messageId <= 0) break;
        _emit(recall);
        break;
      case 'notify_tap':
        _emit(NotifyTapEvent.fromData(frame.data));
        break;
      case 'pong':
        break;
      case 'error':
        _onErrorFrame(frame);
        break;
      default:
        break; // 未知帧忽略，向前兼容
    }
  }

  void _onFrameError(Object error) {
    _report(RealtimeException(
      RealtimeErrorKind.handshake,
      '原生事件流中断: $error',
    ));
  }

  void _onState(Map<String, dynamic> data) {
    final name = JsonConvert.asString(data['status']).trim();
    final previous = _state;
    final attempt = JsonConvert.intOr(data['attempt']);
    final nextMs = JsonConvert.asInt(data['next_retry_ms']);
    final reason = JsonConvert.asStringOrNull(data['reason']);
    final status = switch (name) {
      'connecting' => RealtimeStatus.connecting,
      'connected' => RealtimeStatus.connected,
      'reconnecting' => RealtimeStatus.reconnecting,
      'unauthorized' => RealtimeStatus.unauthorized,
      _ => RealtimeStatus.offline,
    };
    _setState(RealtimeState(
      status: status,
      attempt: attempt,
      nextRetry: nextMs == null ? null : Duration(milliseconds: nextMs),
      lastError: _stateError(status, reason),
    ));
    if (previous.isOnline && status != RealtimeStatus.connected) {
      _failPending(const RealtimeSendException(
        RealtimeErrorKind.notConnected,
        '连接已断开',
      ));
    }
    if (!previous.isOnline && status == RealtimeStatus.connected) {
      unawaited(_afterConnect());
    }
  }

  RealtimeException? _stateError(RealtimeStatus status, String? reason) {
    if (status == RealtimeStatus.unauthorized) {
      return const RealtimeUnauthorizedException();
    }
    if (reason == 'fgs_timeout') {
      return const RealtimeException(
        RealtimeErrorKind.keepalive,
        '后台实时连接已暂停（系统前台服务时长达上限），打开 App 后恢复',
      );
    }
    if (reason == 'stopped') return null;
    return null;
  }

  void _onErrorFrame(WsFrame frame) {
    // error 帧不带 client_msg_id，只能按「本轮所有在途发送都被拒」处理（旧版也是这么做的）
    final failure = RealtimeSendException(
      RealtimeErrorKind.server,
      frame.msg == null || frame.msg!.isEmpty ? '实时通道返回错误' : frame.msg!,
      code: frame.code,
    );
    _report(failure);
    _failPending(failure);
  }

  /// 连上后：按原生游标补拉断线窗口，再把补拉后的最大 id 交回原生，最后补发 outbox。
  Future<void> _afterConnect() async {
    if (!_wanted || _disposed) return;
    ({int pmId, int groupId}) cursor;
    try {
      cursor = await _bridge.cursor();
    } catch (error) {
      _report(RealtimeException(
        RealtimeErrorKind.catchUp,
        '读取原生游标失败: $error',
      ));
      await _flushOutbox();
      return;
    }
    // 游标全是 0 = 首次安装 / 刚换账号：语义「从现在开始」，不重放历史
    if (cursor.pmId > 0 || cursor.groupId > 0) {
      try {
        final result = await _catchUp.missing(
          pmId: cursor.pmId,
          groupId: cursor.groupId,
        );
        for (final event in result.events) {
          _emit(event);
        }
        // 被过滤掉的（自己发的/已撤回）也要推进，否则每次重连都重拉
        await _bridge.setCursor(
          pmId: result.pmMaxId,
          groupId: result.groupMaxId,
        );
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
      if (!_state.isOnline) return;
      try {
        await send(entry);
      } on RealtimeException {
        return; // 一条失败就停，等下一次连接
      }
    }
  }

  // ------------------------------------------------------------------ 内部

  void _failPending(RealtimeException failure) {
    for (final completer in _pending.values.toList()) {
      if (!completer.isCompleted) completer.completeError(failure);
    }
    _pending.clear();
  }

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
