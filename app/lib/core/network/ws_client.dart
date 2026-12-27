/// WebSocket signaling client with silent exponential-backoff reconnect,
/// NTP-like clock offset estimator, and typed helpers matching
/// `contracts/ws-signaling.md`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/models.dart';
import 'api_client.dart';

enum WsConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

/// Rolling 5-sample median NTP offset estimator (`serverNowMs - localNowMs`).
class ClockOffsetEstimator {
  ClockOffsetEstimator({this.windowSize = 5});

  final int windowSize;
  final List<int> _offsetSamples = <int>[];
  final List<int> _rttSamples = <int>[];

  int _offsetMs = 0;
  int _rttMs = 0;

  int get offsetMs => _offsetMs;
  int get rttMs => _rttMs;
  bool get hasSamples => _offsetSamples.isNotEmpty;

  int serverNowMs([int? localNowMs]) {
    final now = localNowMs ?? DateTime.now().millisecondsSinceEpoch;
    return now + _offsetMs;
  }

  void recordPong(ClockPongPayload pong, {int? clientRecvMs}) {
    final t0 = pong.clientSendMs;
    final t1 = pong.serverRecvMs;
    final t2 = pong.serverSendMs;
    final t3 = clientRecvMs ?? DateTime.now().millisecondsSinceEpoch;

    final rtt = ((t3 - t0) - (t2 - t1)).clamp(0, 30000);
    final offset = (((t1 - t0) + (t2 - t3)) / 2).round();

    _rttSamples.add(rtt);
    if (_rttSamples.length > windowSize) {
      _rttSamples.removeAt(0);
    }
    _offsetSamples.add(offset);
    if (_offsetSamples.length > windowSize) {
      _offsetSamples.removeAt(0);
    }

    _rttMs = _median(_rttSamples);
    _offsetMs = _median(_offsetSamples);
  }

  void reset() {
    _offsetSamples.clear();
    _rttSamples.clear();
    _offsetMs = 0;
    _rttMs = 0;
  }

  static int _median(List<int> values) {
    final sorted = List<int>.from(values)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return ((sorted[mid - 1] + sorted[mid]) / 2).round();
  }
}

class WsClient {
  WsClient({
    required ApiClient apiClient,
  }) : _api = apiClient;

  final ApiClient _api;
  final ClockOffsetEstimator clock = ClockOffsetEstimator();

  final ValueNotifier<WsConnectionStatus> status =
      ValueNotifier<WsConnectionStatus>(WsConnectionStatus.disconnected);
  final ValueNotifier<int> rttMs = ValueNotifier<int>(0);
  final ValueNotifier<StateSnapshotPayload?> lastSnapshot =
      ValueNotifier<StateSnapshotPayload?>(null);

  final StreamController<WsEnvelope> _eventsController =
      StreamController<WsEnvelope>.broadcast();

  Stream<WsEnvelope> get events => _eventsController.stream;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _clockPingTimer;

  bool _intentionalClose = false;
  bool _disposed = false;
  int _reconnectAttempt = 0;
  int _reqCounter = 0;
  String? _deviceId;
  bool _telemetrySubscribed = false;

  bool get isConnected => status.value == WsConnectionStatus.connected;

  Future<void> connect({required String deviceId}) async {
    _deviceId = deviceId;
    _intentionalClose = false;
    _reconnectTimer?.cancel();
    await _openSocket(isReconnect: false);
  }

  Future<void> disconnect() async {
    _intentionalClose = true;
    _reconnectTimer?.cancel();
    _clockPingTimer?.cancel();
    await _closeCurrentChannel();
    if (!_disposed) {
      status.value = WsConnectionStatus.disconnected;
    }
  }

  /// Sends a raw v1 WS envelope. Returns correlation id if generated.
  String send(
    String type,
    Map<String, dynamic> payload, {
    String? id,
  }) {
    final reqId = id ?? 'c_${++_reqCounter}_${DateTime.now().millisecondsSinceEpoch}';
    final env = WsEnvelope(
      v: 1,
      type: type,
      id: reqId,
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );
    final ch = _channel;
    if (ch != null && isConnected) {
      try {
        ch.sink.add(jsonEncode(env.toJson()));
      } catch (_) {
        // Trigger reconnect on broken pipe
        _handleSocketClosed();
      }
    }
    return reqId;
  }

  // ---------------------------------------------------------------------------
  // Typed outbound helpers aligned with `contracts/ws-signaling.md`
  // ---------------------------------------------------------------------------

  void sendClockPing() {
    send(WsEventTypes.clockPing, {
      'client_send_ms': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void sendPresenceUpdate({
    required String statusPreset,
    required String statusText,
  }) {
    send(WsEventTypes.presenceUpdate, {
      'status_preset': statusPreset,
      'status_text': statusText,
    });
  }

  void sendNudge({String kind = 'kangen', String message = 'Kangen nih~ ♡'}) {
    send(WsEventTypes.nudgeSend, {'kind': kind, 'message': message});
  }

  void sendNobarReaction({required int senderId, required String emoji}) {
    send(WsEventTypes.nobarReaction, {'sender_id': senderId, 'emoji': emoji});
  }

  void sendRoomJoin({
    String callMode = 'voice',
    bool muted = false,
    bool camOn = false,
    bool sleepMode = false,
  }) {
    send(WsEventTypes.roomJoin, {
      'call_mode': callMode,
      'muted': muted,
      'cam_on': camOn,
      'sleep_mode': sleepMode,
    });
  }

  void sendRoomLeave({String reason = 'user_left'}) {
    send(WsEventTypes.roomLeave, {'reason': reason});
  }

  void sendRoomMediaState({
    required bool muted,
    required bool deafened,
    required bool camOn,
    required bool screenOn,
    required bool sleepMode,
    required AudioPreset audioPreset,
  }) {
    send(WsEventTypes.roomMediaState, {
      'muted': muted,
      'deafened': deafened,
      'cam_on': camOn,
      'screen_on': screenOn,
      'sleep_mode': sleepMode,
      'audio_preset': audioPreset.wireValue,
    });
  }

  void sendCallRing({String callMode = 'voice'}) {
    send(WsEventTypes.callRing, {'call_mode': callMode});
  }

  void sendCallAccept({required String callId, bool camOn = false}) {
    send(WsEventTypes.callAccept, {'call_id': callId, 'cam_on': camOn});
  }

  void sendCallReject({required String callId, String reason = 'busy'}) {
    send(WsEventTypes.callReject, {'call_id': callId, 'reason': reason});
  }

  void sendCallCancel({required String callId}) {
    send(WsEventTypes.callCancel, {'call_id': callId});
  }

  void sendCallHangup({required String callEpoch}) {
    send(WsEventTypes.callHangup, {'call_epoch': callEpoch});
  }

  void sendRtcDescription(RtcDescriptionPayload payload) {
    send(WsEventTypes.rtcDescription, payload.toJson());
  }

  void sendRtcIceCandidate(RtcIceCandidatePayload payload) {
    send(WsEventTypes.rtcIceCandidate, payload.toJson());
  }

  void sendRtcTrackMeta(RtcTrackMetaPayload payload) {
    send(WsEventTypes.rtcTrackMeta, payload.toJson());
  }

  void sendRtcIceRestart({
    required String callEpoch,
    String reason = 'network_change',
  }) {
    send(WsEventTypes.rtcIceRestart, {
      'call_epoch': callEpoch,
      'reason': reason,
    });
  }

  void requestIceConfig() {
    send(WsEventTypes.rtcIceConfigRequest, const <String, dynamic>{});
  }

  void sendSyncLoad({
    required String opId,
    required String sourceType,
    required String mediaId,
    required String title,
    SyncFileMeta? fileMeta,
  }) {
    send(WsEventTypes.syncLoad, {
      'op_id': opId,
      'source_type': sourceType,
      'media_id': mediaId,
      'title': title,
      if (fileMeta != null) 'file_meta': fileMeta.toJson(),
    });
  }

  void sendSyncReady({
    required String sessionId,
    required bool ready,
    SyncFileMeta? fileMeta,
  }) {
    send(WsEventTypes.syncReady, {
      'session_id': sessionId,
      'ready': ready,
      if (fileMeta != null) 'file_meta': fileMeta.toJson(),
    });
  }

  void sendSyncPlay({
    required String opId,
    required String sessionId,
    required int positionMs,
  }) {
    send(WsEventTypes.syncPlay, {
      'op_id': opId,
      'session_id': sessionId,
      'position_ms': positionMs,
    });
  }

  void sendSyncPause({
    required String opId,
    required String sessionId,
    required int positionMs,
  }) {
    send(WsEventTypes.syncPause, {
      'op_id': opId,
      'session_id': sessionId,
      'position_ms': positionMs,
    });
  }

  void sendSyncSeek({
    required String opId,
    required String sessionId,
    required int positionMs,
  }) {
    send(WsEventTypes.syncSeek, {
      'op_id': opId,
      'session_id': sessionId,
      'position_ms': positionMs,
    });
  }

  void sendSyncRate({
    required String opId,
    required String sessionId,
    required double playbackRate,
  }) {
    send(WsEventTypes.syncRate, {
      'op_id': opId,
      'session_id': sessionId,
      'playback_rate': playbackRate,
    });
  }

  void sendSyncBuffer({
    required String sessionId,
    required bool buffering,
    required int positionMs,
  }) {
    send(WsEventTypes.syncBuffer, {
      'session_id': sessionId,
      'buffering': buffering,
      'position_ms': positionMs,
    });
  }

  void sendSyncClose({required String sessionId}) {
    send(WsEventTypes.syncClose, {'session_id': sessionId});
  }

  void sendChatTyping({
    required String channelId,
    required int userId,
    required bool isTyping,
  }) {
    send(WsEventTypes.chatTyping, {
      'channel_id': channelId,
      'user_id': userId,
      'is_typing': isTyping,
    });
  }

  void sendChatRead({
    required String channelId,
    required int userId,
    required int lastMessageId,
  }) {
    send(WsEventTypes.chatRead, {
      'channel_id': channelId,
      'user_id': userId,
      'last_message_id': lastMessageId,
    });
  }

  void setTelemetrySubscribed(bool enabled) {
    _telemetrySubscribed = enabled;
    if (isConnected) {
      send(WsEventTypes.telemetrySubscribe, {'enabled': enabled});
    }
  }

  /// Runs a rapid burst of 5 clock pings to seed median NTP offset quickly.
  Future<void> calibrateClock() async {
    if (!isConnected) return;
    for (var i = 0; i < 5; i++) {
      if (!isConnected || _disposed) break;
      sendClockPing();
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _eventsController.close();
    status.dispose();
    rttMs.dispose();
    lastSnapshot.dispose();
  }

  // ---------------------------------------------------------------------------
  // Connection lifecycle
  // ---------------------------------------------------------------------------

  Future<void> _openSocket({required bool isReconnect}) async {
    if (_disposed || _intentionalClose) return;
    await _closeCurrentChannel();

    status.value =
        isReconnect ? WsConnectionStatus.reconnecting : WsConnectionStatus.connecting;

    final wsUri = _buildWsUri();
    final headers = _api.authHeaders();
    try {
      final channel = IOWebSocketChannel.connect(
        wsUri,
        headers: headers,
        pingInterval: const Duration(seconds: 15),
        connectTimeout: const Duration(seconds: 12),
      );
      await channel.ready;
      if (_disposed || _intentionalClose) {
        await channel.sink.close();
        return;
      }

      _channel = channel;
      _reconnectAttempt = 0;
      status.value = WsConnectionStatus.connected;

      _sub = channel.stream.listen(
        _onRawMessage,
        onError: (_) => _handleSocketClosed(),
        onDone: _handleSocketClosed,
        cancelOnError: false,
      );

      if (_deviceId != null) {
        send(WsEventTypes.sessionResume, {'device_id': _deviceId});
      }
      if (_telemetrySubscribed) {
        send(WsEventTypes.telemetrySubscribe, {'enabled': true});
      }

      _startClockPingLoop();
      unawaited(calibrateClock());
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onRawMessage(dynamic raw) {
    if (_disposed || raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final env = WsEnvelope.fromJson(decoded);

      if (env.type == WsEventTypes.clockPong) {
        final pong = ClockPongPayload.fromJson(env.payload);
        clock.recordPong(pong);
        rttMs.value = clock.rttMs;
      } else if (env.type == WsEventTypes.stateSnapshot) {
        lastSnapshot.value = StateSnapshotPayload.fromJson(env.payload);
      } else if (env.type == WsEventTypes.systemShutdown) {
        final delayMs = (env.payload['reconnect_after_ms'] as num?)?.toInt() ?? 2000;
        _scheduleReconnect(overrideDelay: Duration(milliseconds: delayMs));
      }

      if (!_eventsController.isClosed) {
        _eventsController.add(env);
      }
    } catch (_) {
      // Ignore malformed frame safely
    }
  }

  void _handleSocketClosed() {
    if (_disposed || _intentionalClose) return;
    _clockPingTimer?.cancel();
    status.value = WsConnectionStatus.reconnecting;
    _scheduleReconnect();
  }

  void _scheduleReconnect({Duration? overrideDelay}) {
    if (_disposed || _intentionalClose) return;
    _reconnectTimer?.cancel();

    final backoffSec = math.min(15, 1 << math.min(_reconnectAttempt, 4));
    _reconnectAttempt++;
    final delay = overrideDelay ?? Duration(seconds: backoffSec);

    status.value = WsConnectionStatus.reconnecting;
    _reconnectTimer = Timer(delay, () {
      if (!_disposed && !_intentionalClose) {
        unawaited(_openSocket(isReconnect: true));
      }
    });
  }

  void _startClockPingLoop() {
    _clockPingTimer?.cancel();
    _clockPingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (isConnected) {
        sendClockPing();
      }
    });
  }

  Future<void> _closeCurrentChannel() async {
    _clockPingTimer?.cancel();
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
    final ch = _channel;
    _channel = null;
    try {
      await ch?.sink.close();
    } catch (_) {}
  }

  Uri _buildWsUri() {
    final httpUri = Uri.parse(_api.baseUrl);
    final scheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(
      scheme: scheme,
      path: '/ws',
      queryParameters: null,
    );
  }
}
