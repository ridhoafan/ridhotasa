/// WebRTC Perfect Negotiation engine with:
/// - Multi-track architecture (Voice Normal/Whisper, Camera, 1080p60 Screen Share,
///   optional Screen/System Audio)
/// - H.264 -> VP8 + Opus codec preference ordering
/// - Adaptive TURN Bitrate Cap (2.8 Mbps + Windows SDP `b=AS` fallback)
/// - Isolated `ValueNotifier` state & `RtcTelemetryCollector`
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../audio/audio.dart';
import '../models/models.dart';
import '../network/network.dart';
import 'screen_share_service_port.dart';
import 'telemetry_collector.dart';

enum RtcConnectionPhase {
  idle,
  joining,
  connecting,
  connected,
  reconnecting,
  failed,
}

class RtcCallState {
  const RtcCallState({
    this.phase = RtcConnectionPhase.idle,
    this.inRoom = false,
    this.callEpoch = '',
    this.polite = false,
    this.muted = false,
    this.deafened = false,
    this.camOn = false,
    this.isFrontCamera = true,
    this.screenOn = false,
    this.sleepMode = false,
    this.audioPreset = AudioPreset.normal,
    this.screenPreset = ScreenShareQualityPreset.motion1080p60,
    this.localScreenAudioCaptured = false,
    this.localVideoAspectRatio = 0.5625,
    this.remoteVideoAspectRatio = 1.7777,
    this.remoteCameraActive = false,
    this.remoteScreenActive = false,
    this.remoteScreenAudioActive = false,
    this.partnerInRoom = false,
    this.roomState = RoomStatePayload.empty,
    this.statusHint,
  });

  final RtcConnectionPhase phase;
  final bool inRoom;
  final String callEpoch;
  final bool polite;
  final bool muted;
  final bool deafened;
  final bool camOn;
  final bool isFrontCamera;
  final bool screenOn;
  final bool sleepMode;
  final AudioPreset audioPreset;
  final ScreenShareQualityPreset screenPreset;
  final bool localScreenAudioCaptured;

  /// Dynamic aspect ratio of local self-camera (defaults to 9:16 on mobile, 16:9 on desktop).
  final double localVideoAspectRatio;

  /// Dynamic aspect ratio of remote partner camera.
  final double remoteVideoAspectRatio;

  final bool remoteCameraActive;
  final bool remoteScreenActive;
  final bool remoteScreenAudioActive;
  final bool partnerInRoom;
  final RoomStatePayload roomState;
  final String? statusHint;

  RtcCallState copyWith({
    RtcConnectionPhase? phase,
    bool? inRoom,
    String? callEpoch,
    bool? polite,
    bool? muted,
    bool? deafened,
    bool? camOn,
    bool? isFrontCamera,
    bool? screenOn,
    bool? sleepMode,
    AudioPreset? audioPreset,
    ScreenShareQualityPreset? screenPreset,
    bool? localScreenAudioCaptured,
    double? localVideoAspectRatio,
    double? remoteVideoAspectRatio,
    bool? remoteCameraActive,
    bool? remoteScreenActive,
    bool? remoteScreenAudioActive,
    bool? partnerInRoom,
    RoomStatePayload? roomState,
    Object? statusHint = _unset,
  }) {
    return RtcCallState(
      phase: phase ?? this.phase,
      inRoom: inRoom ?? this.inRoom,
      callEpoch: callEpoch ?? this.callEpoch,
      polite: polite ?? this.polite,
      muted: muted ?? this.muted,
      deafened: deafened ?? this.deafened,
      camOn: camOn ?? this.camOn,
      isFrontCamera: isFrontCamera ?? this.isFrontCamera,
      screenOn: screenOn ?? this.screenOn,
      sleepMode: sleepMode ?? this.sleepMode,
      audioPreset: audioPreset ?? this.audioPreset,
      screenPreset: screenPreset ?? this.screenPreset,
      localScreenAudioCaptured:
          localScreenAudioCaptured ?? this.localScreenAudioCaptured,
      localVideoAspectRatio:
          localVideoAspectRatio ?? this.localVideoAspectRatio,
      remoteVideoAspectRatio:
          remoteVideoAspectRatio ?? this.remoteVideoAspectRatio,
      remoteCameraActive: remoteCameraActive ?? this.remoteCameraActive,
      remoteScreenActive: remoteScreenActive ?? this.remoteScreenActive,
      remoteScreenAudioActive:
          remoteScreenAudioActive ?? this.remoteScreenAudioActive,
      partnerInRoom: partnerInRoom ?? this.partnerInRoom,
      roomState: roomState ?? this.roomState,
      statusHint: identical(statusHint, _unset)
          ? this.statusHint
          : statusHint as String?,
    );
  }
}

const Object _unset = Object();

class RtcEngine {
  RtcEngine({
    required WsClient wsClient,
    required ApiClient apiClient,
    required this.audioMixer,
    AudioRoutePort? audioRoutePort,
    ScreenShareServicePort? screenShareService,
    CallForegroundServicePort? callForegroundService,
  })  : _ws = wsClient,
        _api = apiClient,
        audioRoute = audioRoutePort ?? WebRtcAudioRoutePort(),
        _screenShareService =
            screenShareService ?? const NoopScreenShareServicePort(),
        _callForegroundService =
            callForegroundService ?? const NoopCallForegroundServicePort() {
    telemetry = RtcTelemetryCollector(
      onRelayStateChanged: _handleRelayStateChanged,
      onAudioLevelSample: (partnerLevel, localLevel) {
        audioMixer.ingestAudioLevels(
          partnerVoiceLevel: partnerLevel,
          localMicLevel: localLevel,
        );
      },
    );
    _wsSub = _ws.events.listen(_handleWsEvent);
  }

  static const int turnRelayScreenMaxBitrateBps = 2800000;
  static const int turnRelayScreenMaxBitrateKbps = 2800;

  final WsClient _ws;
  final ApiClient _api;
  final DualAudioMixer audioMixer;
  final AudioRoutePort audioRoute;
  final ScreenShareServicePort _screenShareService;
  final CallForegroundServicePort _callForegroundService;

  late final RtcTelemetryCollector telemetry;

  final ValueNotifier<RtcCallState> state = ValueNotifier<RtcCallState>(
    RtcCallState(
      localVideoAspectRatio: _defaultLocalAspectRatio(),
    ),
  );

  static double _defaultLocalAspectRatio() {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return 9.0 / 16.0; // 0.5625 portrait default on mobile
    }
    return 16.0 / 9.0; // 1.7777 landscape default on desktop
  }

  // Dedicated video renderers owned strictly by RtcEngine (wrap in RepaintBoundary in UI).
  final RTCVideoRenderer localCameraRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteCameraRenderer = RTCVideoRenderer();
  final RTCVideoRenderer localScreenRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteScreenRenderer = RTCVideoRenderer();

  StreamSubscription<WsEnvelope>? _wsSub;
  RTCPeerConnection? _pc;
  RtcIceConfigResponse? _iceConfig;

  int _selfUserId = 1;
  String _partnerName = 'Pasangan';
  bool _renderersInitialized = false;
  bool _disposed = false;

  // Local media streams & senders
  MediaStream? _localVoiceStream;
  MediaStream? _localCameraStream;
  MediaStream? _localScreenStream;

  RTCRtpSender? _voiceSender;
  RTCRtpSender? _cameraSender;
  RTCRtpSender? _screenVideoSender;
  RTCRtpSender? _screenAudioSender;

  // Remote track routing metadata (trackId -> purpose)
  final Map<String, RtcTrackMetaPayload> _remoteTrackMeta =
      <String, RtcTrackMetaPayload>{};
  final Map<String, MediaStreamTrack> _remoteTracksById =
      <String, MediaStreamTrack>{};
  MediaStream? _remoteVoiceStream;
  MediaStream? _remoteCameraStream;
  MediaStream? _remoteScreenStream;

  // MDN Perfect Negotiation state
  bool _makingOffer = false;
  bool _ignoreOffer = false;
  bool _isSettingRemoteAnswerPending = false;
  final List<RTCIceCandidate> _pendingRemoteCandidates = <RTCIceCandidate>[];
  bool _hasRemoteDescription = false;

  // Adaptive TURN Bitrate Cap tracking
  bool _turnCapApplied = false;
  int _windowsCapViolationCount = 0;
  bool _forceSdpBandwidthCap = false;

  Future<void> initialize() async {
    if (_renderersInitialized) return;
    await Future.wait([
      localCameraRenderer.initialize(),
      remoteCameraRenderer.initialize(),
      localScreenRenderer.initialize(),
      remoteScreenRenderer.initialize(),
    ]);
    localCameraRenderer.onResize = _syncLocalVideoAspectRatio;
    remoteCameraRenderer.onResize = _syncRemoteVideoAspectRatio;
    _renderersInitialized = true;
    await audioRoute.refreshDevices();
  }

  void _syncLocalVideoAspectRatio() {
    if (_disposed) return;
    final val = localCameraRenderer.value;
    if (val.width > 0 && val.height > 0) {
      final ar = val.aspectRatio.clamp(0.35, 2.5);
      if ((ar - state.value.localVideoAspectRatio).abs() > 0.01) {
        state.value = state.value.copyWith(localVideoAspectRatio: ar);
      }
    }
  }

  void _syncRemoteVideoAspectRatio() {
    if (_disposed) return;
    final val = remoteCameraRenderer.value;
    if (val.width > 0 && val.height > 0) {
      final ar = val.aspectRatio.clamp(0.35, 2.5);
      if ((ar - state.value.remoteVideoAspectRatio).abs() > 0.01) {
        state.value = state.value.copyWith(remoteVideoAspectRatio: ar);
      }
    }
  }

  void configureIdentity({
    required int selfUserId,
    required String partnerName,
    RtcIceConfigResponse? iceConfig,
  }) {
    _selfUserId = selfUserId;
    _partnerName = partnerName;
    if (iceConfig != null) {
      _iceConfig = iceConfig;
      state.value = state.value.copyWith(polite: iceConfig.polite);
    } else {
      state.value = state.value.copyWith(polite: selfUserId == 2);
    }
  }

  void setTechInspectorOpen(bool open) {
    telemetry.setInspectorOpen(open);
    _ws.setTelemetrySubscribed(open);
  }

  /// Joins permanent Ruang Berdua voice/video room (audio-first by default).
  /// Supports Sleep Video Call (`withCamera: true, sleepMode: true`).
  Future<void> joinRoom({
    String callMode = 'voice',
    bool withCamera = false,
    bool sleepMode = false,
  }) async {
    await initialize();
    if (state.value.inRoom) return;

    final preset = sleepMode ? AudioPreset.whisper : state.value.audioPreset;
    audioMixer.setAudioPreset(preset);

    state.value = state.value.copyWith(
      phase: RtcConnectionPhase.joining,
      inRoom: true,
      camOn: false,
      sleepMode: sleepMode,
      audioPreset: preset,
      statusHint: 'Nyambungin suara kalian...',
    );

    await _ensureIceConfig();
    await _callForegroundService.startCallService(
      partnerName: _partnerName,
      isSleepMode: sleepMode,
    );

    await _acquireVoiceTrack(preset: preset);
    if (withCamera) {
      final camOk = await _acquireCameraTrack(batteryFriendly: sleepMode);
      state.value = state.value.copyWith(camOn: camOk);
    }

    _ws.sendRoomJoin(
      callMode: callMode,
      muted: state.value.muted,
      camOn: state.value.camOn,
      sleepMode: sleepMode,
    );

    await _ensurePeerConnection();
    await _attachLocalTracksToPeer();
  }

  Future<void> leaveRoom({String reason = 'user_left'}) async {
    if (!state.value.inRoom && _pc == null) return;
    final epoch = state.value.callEpoch;
    _ws.sendRoomLeave(reason: reason);
    if (epoch.isNotEmpty && reason == 'hangup') {
      _ws.sendCallHangup(callEpoch: epoch);
    }
    await _teardownMediaAndPeer();
    await _callForegroundService.stopCallService();
    state.value = state.value.copyWith(
      phase: RtcConnectionPhase.idle,
      inRoom: false,
      callEpoch: '',
      camOn: false,
      screenOn: false,
      sleepMode: false,
      localScreenAudioCaptured: false,
      remoteCameraActive: false,
      remoteScreenActive: false,
      remoteScreenAudioActive: false,
      statusHint: null,
    );
  }

  // ---------------------------------------------------------------------------
  // Voice, Preset, Sleep Mode & Camera Controls
  // ---------------------------------------------------------------------------

  Future<void> toggleMute([bool? muted]) async {
    final next = muted ?? !state.value.muted;
    for (final track in _localVoiceStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !next;
    }
    state.value = state.value.copyWith(muted: next);
    _syncRoomMediaState();
    await _callForegroundService.updateCallService(
      partnerName: _partnerName,
      muted: next,
      isSleepMode: state.value.sleepMode,
    );
  }

  Future<void> toggleDeafen([bool? deafened]) async {
    final next = deafened ?? !state.value.deafened;
    audioMixer.toggleVoiceMute(next);
    state.value = state.value.copyWith(deafened: next);
    _syncRoomMediaState();
  }

  /// Switches between Normal (AEC+NS+AGC) and Sleep/Whisper (NS OFF so soft
  /// breathing/whispers aren't clipped) live without dropping the call.
  Future<void> setAudioPreset(AudioPreset preset) async {
    if (state.value.audioPreset == preset) return;
    audioMixer.setAudioPreset(preset);
    state.value = state.value.copyWith(audioPreset: preset);
    if (state.value.inRoom) {
      await _acquireVoiceTrack(preset: preset, replaceExisting: true);
      _syncRoomMediaState();
    }
  }

  /// Enables/disables OLED Sleep Mode (`Lampu Mati`).
  /// v1.1.0 Sleep Video Call: NEVER forcibly kills the camera! Camera stays
  /// live and freely toggleable while audio switches to Whisper preset and
  /// camera bitrate gently lowers to battery-friendly 480p20 when sleeping.
  Future<void> setSleepMode(bool enabled) async {
    if (state.value.sleepMode == enabled) return;
    final nextPreset = enabled ? AudioPreset.whisper : AudioPreset.normal;
    if (enabled && state.value.screenOn) {
      await stopScreenShare();
    }
    state.value = state.value.copyWith(sleepMode: enabled);
    await setAudioPreset(nextPreset);
    if (state.value.camOn) {
      await _applyCameraSenderBitrateCap(batteryFriendly: enabled);
    }
    _syncRoomMediaState();
    await _callForegroundService.updateCallService(
      partnerName: _partnerName,
      muted: state.value.muted,
      isSleepMode: enabled,
    );
  }

  Future<void> toggleCamera([bool? enabled]) async {
    final next = enabled ?? !state.value.camOn;
    if (next == state.value.camOn) return;
    if (next) {
      await initialize();
      final acquired = await _acquireCameraTrack(
        batteryFriendly: state.value.sleepMode,
      );
      if (!acquired) {
        state.value = state.value.copyWith(
          camOn: false,
          statusHint: 'Izin kamera belum diberikan — aktifkan di pengaturan ya.',
        );
        return;
      }
      // Show self-camera preview immediately even when solo (no remote peer yet).
      state.value = state.value.copyWith(camOn: true, statusHint: null);
      await _attachCameraTrackToPeer();
      if (state.value.sleepMode) {
        await _applyCameraSenderBitrateCap(batteryFriendly: true);
      }
    } else {
      await _stopLocalCamera();
      state.value = state.value.copyWith(camOn: false);
    }
    _syncRoomMediaState();
  }

  Future<void> switchCamera() async {
    final tracks = _localCameraStream?.getVideoTracks();
    if (tracks == null || tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
      state.value = state.value.copyWith(
        isFrontCamera: !state.value.isFrontCamera,
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 1080p 60fps Screen Share (Windows & Android SDK 35)
  // ---------------------------------------------------------------------------

  /// Lists selectable Windows desktop screens/windows for the UI picker.
  Future<List<DesktopCapturerSource>> listDesktopCaptureSources() async {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return const [];
    }
    try {
      return await desktopCapturer.getSources(
        types: [SourceType.Screen, SourceType.Window],
      );
    } catch (_) {
      return const [];
    }
  }

  Future<bool> startScreenShare({
    ScreenShareQualityPreset preset = ScreenShareQualityPreset.motion1080p60,
    String? desktopSourceId,
    bool captureSystemAudio = true,
  }) async {
    if (!state.value.inRoom) return false;
    await initialize();

    try {
      // Strict Android 14/15 (SDK 35) sequence:
      // 1) Request consent token -> 2) Start MediaProjection FGS -> 3) getDisplayMedia
      if (!kIsWeb && Platform.isAndroid) {
        final granted = await Helper.requestCapturePermission();
        if (!granted) return false;
        await _screenShareService.startForegroundService();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      final Map<String, dynamic> videoConstraints;
      if (!kIsWeb && Platform.isWindows && desktopSourceId != null) {
        videoConstraints = {
          'deviceId': {'exact': desktopSourceId},
          'mandatory': {
            'maxWidth': preset.maxWidth,
            'maxHeight': preset.maxHeight,
            'maxFrameRate': preset.maxFramerate,
          },
        };
      } else if (!kIsWeb && Platform.isAndroid) {
        videoConstraints = {
          'mediaSource': 'screen',
          'width': {'ideal': preset.maxWidth},
          'height': {'ideal': preset.maxHeight},
          'frameRate': {'ideal': preset.maxFramerate},
        };
      } else {
        videoConstraints = {
          'width': {'ideal': preset.maxWidth},
          'height': {'ideal': preset.maxHeight},
          'frameRate': {'ideal': preset.maxFramerate},
        };
      }

      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': videoConstraints,
        'audio': captureSystemAudio,
      });

      final videoTracks = stream.getVideoTracks();
      if (videoTracks.isEmpty) {
        await stream.dispose();
        await _screenShareService.stopForegroundService();
        return false;
      }

      final screenVideoTrack = videoTracks.first;
      // Note: `contentHint` is propagated to the peer via `rtc.track_meta`
      // (`motion` vs `detail`) and applied via encoder degradation preference.
      screenVideoTrack.onEnded = () {
        unawaited(stopScreenShare());
      };

      final audioTracks = stream.getAudioTracks();
      final hasSystemAudio = audioTracks.isNotEmpty;

      _localScreenStream = stream;
      localScreenRenderer.srcObject = stream;

      await _attachScreenStreamToPeer(stream, preset: preset);

      telemetry.setScreenSharingActive(true);
      state.value = state.value.copyWith(
        screenOn: true,
        screenPreset: preset,
        localScreenAudioCaptured: hasSystemAudio,
        statusHint: (!hasSystemAudio && captureSystemAudio && !kIsWeb && Platform.isWindows)
            ? 'Layar dibagikan 1080p60 (audio sistem tidak tersedia — pakai Nobar Sync untuk audio film)'
            : null,
      );

      // Apply Adaptive TURN cap immediately if we are already relayed.
      if (telemetry.relayAdvisory.value.isRelayed) {
        await _applyScreenBitrateCap(relayed: true);
      }
      _syncRoomMediaState();
      return true;
    } catch (_) {
      await _screenShareService.stopForegroundService();
      return false;
    }
  }

  Future<void> stopScreenShare() async {
    if (!state.value.screenOn && _localScreenStream == null) return;
    telemetry.setScreenSharingActive(false);

    final pc = _pc;
    if (pc != null) {
      if (_screenVideoSender != null) {
        try {
          await pc.removeTrack(_screenVideoSender!);
        } catch (_) {}
        _screenVideoSender = null;
      }
      if (_screenAudioSender != null) {
        try {
          await pc.removeTrack(_screenAudioSender!);
        } catch (_) {}
        _screenAudioSender = null;
      }
    }

    final stream = _localScreenStream;
    _localScreenStream = null;
    localScreenRenderer.srcObject = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        await t.stop();
      }
      await stream.dispose();
    }

    await _screenShareService.stopForegroundService();
    _turnCapApplied = false;
    _forceSdpBandwidthCap = false;
    _windowsCapViolationCount = 0;
    telemetry.setTurnCapActive(false);

    state.value = state.value.copyWith(
      screenOn: false,
      localScreenAudioCaptured: false,
      statusHint: null,
    );
    _syncRoomMediaState();
  }

  Future<void> triggerIceRestart({String reason = 'manual_retry'}) async {
    final pc = _pc;
    if (pc == null || !state.value.inRoom) return;
    state.value = state.value.copyWith(
      phase: RtcConnectionPhase.reconnecting,
      statusHint: 'Sinyal lagi goyang, nyambungin ulang pelan-pelan...',
    );
    await _ensureIceConfig(forceRefresh: true);
    _ws.sendRtcIceRestart(callEpoch: state.value.callEpoch, reason: reason);
    await _createAndSendOffer(iceRestart: true);
  }

  Future<void> dispose() async {
    _disposed = true;
    await _wsSub?.cancel();
    await _teardownMediaAndPeer();
    telemetry.dispose();
    await audioRoute.dispose();
    if (_renderersInitialized) {
      await Future.wait([
        localCameraRenderer.dispose(),
        remoteCameraRenderer.dispose(),
        localScreenRenderer.dispose(),
        remoteScreenRenderer.dispose(),
      ]);
    }
    state.dispose();
  }

  // ---------------------------------------------------------------------------
  // WebSocket Signaling & MDN Perfect Negotiation
  // ---------------------------------------------------------------------------

  void _handleWsEvent(WsEnvelope env) {
    if (_disposed) return;
    switch (env.type) {
      case WsEventTypes.stateSnapshot:
        final snap = StateSnapshotPayload.fromJson(env.payload);
        configureIdentity(
          selfUserId: snap.self.id,
          partnerName: snap.partner.displayName,
          iceConfig: snap.iceConfig,
        );
        _handleRoomState(snap.room);
      case WsEventTypes.rtcIceConfig:
        final cfg = RtcIceConfigResponse.fromJson(env.payload);
        _iceConfig = cfg;
        state.value = state.value.copyWith(polite: cfg.polite);
      case WsEventTypes.roomState:
        _handleRoomState(RoomStatePayload.fromJson(env.payload));
      case WsEventTypes.rtcTrackMeta:
        final meta = RtcTrackMetaPayload.fromJson(env.payload);
        if (_isStaleEpoch(meta.callEpoch)) return;
        _remoteTrackMeta[meta.trackId] = meta;
        final existing = _remoteTracksById[meta.trackId];
        if (existing != null) {
          unawaited(_routeRemoteTrack(existing, meta));
        }
      case WsEventTypes.rtcDescription:
        final desc = RtcDescriptionPayload.fromJson(env.payload);
        if (_isStaleEpoch(desc.callEpoch) || desc.fromUserId == _selfUserId) {
          return;
        }
        unawaited(_onRemoteDescription(desc));
      case WsEventTypes.rtcIceCandidate:
        final cand = RtcIceCandidatePayload.fromJson(env.payload);
        if (_isStaleEpoch(cand.callEpoch) || cand.fromUserId == _selfUserId) {
          return;
        }
        unawaited(_onRemoteIceCandidate(cand));
      case WsEventTypes.rtcIceRestart:
        if (!state.value.inRoom) return;
        if (!state.value.polite) {
          unawaited(_createAndSendOffer(iceRestart: true));
        }
      case WsEventTypes.telemetryServerStats:
        telemetry.updateServerStats(ServerTelemetryStats.fromJson(env.payload));
      default:
        break;
    }
  }

  void _handleRoomState(RoomStatePayload room) {
    final partner =
        room.participants.where((p) => p.userId != _selfUserId).firstOrNull;
    final partnerPresent = partner != null;
    final wasPartnerPresent = state.value.partnerInRoom;
    final selfPresent = room.participants.any((p) => p.userId == _selfUserId);
    final epochChanged =
        room.callEpoch.isNotEmpty && room.callEpoch != state.value.callEpoch;

    // Persistent Call Auto-Rejoin (v1.4.1): if we are locally inRoom but server
    // dropped our slot after a network switch / WS reconnect, immediately rejoin!
    if (state.value.inRoom && !selfPresent) {
      _ws.sendRoomJoin(
        callMode: state.value.camOn ? 'video' : 'voice',
        muted: state.value.muted,
        camOn: state.value.camOn,
        sleepMode: state.value.sleepMode,
      );
      if (state.value.screenOn) {
        _syncRoomMediaState();
      }
      return;
    }

    var nextRemoteScreenActive = state.value.remoteScreenActive;
    var nextRemoteScreenAudio = state.value.remoteScreenAudioActive;
    var nextRemoteCameraActive = state.value.remoteCameraActive;

    // P0 FIX (v1.4.0/v1.4.1): WebRTC replaceTrack(null)/removeTrack often does not fire
    // remote track.onEnded immediately. Authoritatively sync remote screen & cam
    // flags from room.state so stopping Share Screen or turning off camera NEVER freezes!
    if (partner != null && !partner.screenOn &&
        (nextRemoteScreenActive || _remoteScreenStream != null)) {
      remoteScreenRenderer.srcObject = null;
      _remoteScreenStream = null;
      nextRemoteScreenActive = false;
      nextRemoteScreenAudio = false;
      _remoteTrackMeta.removeWhere((_, m) =>
          m.purpose == 'screen_video' || m.purpose == 'screen_audio');
    }
    if (partner != null && !partner.camOn &&
        (nextRemoteCameraActive || _remoteCameraStream != null)) {
      remoteCameraRenderer.srcObject = null;
      _remoteCameraStream = null;
      nextRemoteCameraActive = false;
      _remoteTrackMeta.removeWhere((_, m) => m.purpose == 'camera');
    }

    state.value = state.value.copyWith(
      roomState: room,
      callEpoch: room.callEpoch.isNotEmpty ? room.callEpoch : state.value.callEpoch,
      partnerInRoom: partnerPresent,
      remoteScreenActive: nextRemoteScreenActive,
      remoteScreenAudioActive: nextRemoteScreenAudio,
      remoteCameraActive: nextRemoteCameraActive,
    );

    if (state.value.inRoom && selfPresent && partnerPresent) {
      if (_pc == null || epochChanged || !wasPartnerPresent) {
        // Fix Rejoin Split-Brain (v1.4.1): always tear down stale PeerConnection
        // before fresh negotiation when partner rejoins or epoch changes!
        unawaited(_resetAndNegotiateForEpoch(room.callEpoch));
      } else if (!state.value.polite &&
          state.value.phase == RtcConnectionPhase.joining) {
        unawaited(_createAndSendOffer());
      }
    } else if (state.value.inRoom && !partnerPresent) {
      // Never kick the remaining partner (persistent call survival)!
      // Reset stale PeerConnection cleanly so partner's future rejoin connects immediately.
      if (_pc != null) {
        unawaited(_resetPeerConnectionOnly());
      } else {
        remoteCameraRenderer.srcObject = null;
        remoteScreenRenderer.srcObject = null;
        _remoteCameraStream = null;
        _remoteScreenStream = null;
      }
      state.value = state.value.copyWith(
        phase: RtcConnectionPhase.joining,
        remoteCameraActive: false,
        remoteScreenActive: false,
        remoteScreenAudioActive: false,
        statusHint: 'Menunggu $_partnerName masuk ke Ruang Berdua...',
      );
    }
  }

  Future<void> _resetAndNegotiateForEpoch(String epoch) async {
    await _resetPeerConnectionOnly();
    if (_disposed || !state.value.inRoom) return;
    await _startNegotiationForEpoch(epoch);
  }

  /// Closes only the RTCPeerConnection & remote renderers while keeping local
  /// mic, camera, screen share, and foreground service 100% alive!
  Future<void> _resetPeerConnectionOnly() async {
    telemetry.attachPeerConnection(null);
    audioMixer.attachPartnerVoiceTrack(null);
    audioMixer.attachRemoteScreenAudioTrack(null);
    audioMixer.resetDucking();

    final pc = _pc;
    _pc = null;
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
    }

    _voiceSender = null;
    _cameraSender = null;
    _screenVideoSender = null;
    _screenAudioSender = null;
    _remoteVoiceStream = null;
    _remoteCameraStream = null;
    _remoteScreenStream = null;
    _remoteTrackMeta.clear();
    _remoteTracksById.clear();
    _pendingRemoteCandidates.clear();
    _hasRemoteDescription = false;
    _makingOffer = false;
    _ignoreOffer = false;
    _isSettingRemoteAnswerPending = false;
    _turnCapApplied = false;
    _forceSdpBandwidthCap = false;
    _windowsCapViolationCount = 0;

    if (_renderersInitialized) {
      remoteCameraRenderer.srcObject = null;
      remoteScreenRenderer.srcObject = null;
    }
  }

  Future<void> _startNegotiationForEpoch(String epoch) async {
    await _ensurePeerConnection();
    await _attachLocalTracksToPeer();
    if (!state.value.polite) {
      await _createAndSendOffer();
    }
  }

  Future<void> _ensurePeerConnection() async {
    if (_pc != null) return;
    await _ensureIceConfig();
    final iceServers = (_iceConfig?.iceServers ?? const <IceServerEntry>[])
        .map((e) => e.toWebRtcMap())
        .toList(growable: false);

    final pc = await createPeerConnection({
      'iceServers': iceServers.isNotEmpty
          ? iceServers
          : [
              {'urls': 'stun:stun.l.google.com:19302'},
            ],
      'sdpSemantics': 'unified-plan',
      'iceCandidatePoolSize': 4,
    });

    _pc = pc;
    _hasRemoteDescription = false;
    _pendingRemoteCandidates.clear();

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      _ws.sendRtcIceCandidate(
        RtcIceCandidatePayload(
          callEpoch: state.value.callEpoch,
          fromUserId: _selfUserId,
          candidate: candidate.candidate!,
          sdpMid: candidate.sdpMid,
          sdpMlineIndex: candidate.sdpMLineIndex,
        ),
      );
    };

    pc.onRenegotiationNeeded = () {
      if (!state.value.inRoom || !state.value.partnerInRoom) return;
      unawaited(_createAndSendOffer());
    };

    pc.onIceConnectionState = (iceState) {
      final label = iceState.name;
      telemetry.updateIceConnectionState(label);
      switch (iceState) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          state.value = state.value.copyWith(
            phase: RtcConnectionPhase.connected,
            statusHint: null,
          );
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          state.value = state.value.copyWith(
            phase: RtcConnectionPhase.reconnecting,
            statusHint: 'Sinyal lagi goyang, nyambungin ulang pelan-pelan...',
          );
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          state.value = state.value.copyWith(
            phase: RtcConnectionPhase.reconnecting,
            statusHint: 'Sinyal lagi goyang, nyambungin ulang pelan-pelan...',
          );
          if (!state.value.polite) {
            unawaited(triggerIceRestart(reason: 'ice_failed'));
          }
        case RTCIceConnectionState.RTCIceConnectionStateChecking:
          state.value = state.value.copyWith(
            phase: RtcConnectionPhase.connecting,
          );
        default:
          break;
      }
    };

    pc.onTrack = (event) {
      final track = event.track;
      final trackId = track.id ?? '';
      if (trackId.isNotEmpty) {
        _remoteTracksById[trackId] = track;
      }
      final meta = _remoteTrackMeta[trackId];
      unawaited(_routeRemoteTrack(track, meta, streams: event.streams));
    };

    telemetry.attachPeerConnection(pc);
  }

  Future<void> _createAndSendOffer({bool iceRestart = false}) async {
    final pc = _pc;
    if (pc == null || _makingOffer || _disposed) return;
    _makingOffer = true;
    try {
      await _applyCodecPreferences(pc);
      var offer = await pc.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': true,
        if (iceRestart) 'iceRestart': true,
      });

      if (_forceSdpBandwidthCap && state.value.screenOn) {
        offer = RTCSessionDescription(
          _injectVideoBandwidthCapSdp(offer.sdp ?? '', turnRelayScreenMaxBitrateKbps),
          offer.type,
        );
      }

      await pc.setLocalDescription(offer);
      final localDesc = await pc.getLocalDescription() ?? offer;
      _ws.sendRtcDescription(
        RtcDescriptionPayload(
          callEpoch: state.value.callEpoch,
          fromUserId: _selfUserId,
          sdpType: localDesc.type ?? 'offer',
          sdp: localDesc.sdp ?? '',
        ),
      );
    } catch (_) {
      // Safe guard against concurrent teardown
    } finally {
      _makingOffer = false;
    }
  }

  Future<void> _onRemoteDescription(RtcDescriptionPayload desc) async {
    await _ensurePeerConnection();
    final pc = _pc;
    if (pc == null || _disposed) return;

    final isOffer = desc.sdpType == 'offer';
    final sigState = pc.signalingState;
    final readyForOffer = !_makingOffer &&
        (sigState == RTCSignalingState.RTCSignalingStateStable ||
            _isSettingRemoteAnswerPending);
    final offerCollision = isOffer && !readyForOffer;

    _ignoreOffer = !state.value.polite && offerCollision;
    if (_ignoreOffer) {
      return;
    }

    _isSettingRemoteAnswerPending = desc.sdpType == 'answer';
    try {
      if (offerCollision && state.value.polite) {
        await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
      }
      await pc.setRemoteDescription(
        RTCSessionDescription(desc.sdp, desc.sdpType),
      );
      _hasRemoteDescription = true;
      await _flushPendingIceCandidates();

      if (isOffer) {
        await _applyCodecPreferences(pc);
        var answer = await pc.createAnswer();
        if (_forceSdpBandwidthCap && state.value.screenOn) {
          answer = RTCSessionDescription(
            _injectVideoBandwidthCapSdp(
              answer.sdp ?? '',
              turnRelayScreenMaxBitrateKbps,
            ),
            answer.type,
          );
        }
        await pc.setLocalDescription(answer);
        final localDesc = await pc.getLocalDescription() ?? answer;
        _ws.sendRtcDescription(
          RtcDescriptionPayload(
            callEpoch: state.value.callEpoch,
            fromUserId: _selfUserId,
            sdpType: localDesc.type ?? 'answer',
            sdp: localDesc.sdp ?? '',
          ),
        );
      }
    } catch (_) {
      // Recover cleanly on next negotiation or ICE restart
    } finally {
      _isSettingRemoteAnswerPending = false;
    }
  }

  Future<void> _onRemoteIceCandidate(RtcIceCandidatePayload payload) async {
    final cand = RTCIceCandidate(
      payload.candidate,
      payload.sdpMid,
      payload.sdpMlineIndex,
    );
    if (!_hasRemoteDescription || _pc == null) {
      _pendingRemoteCandidates.add(cand);
      return;
    }
    try {
      await _pc!.addCandidate(cand);
    } catch (_) {
      if (!_ignoreOffer) {
        // Ignore stale candidate
      }
    }
  }

  Future<void> _flushPendingIceCandidates() async {
    final pc = _pc;
    if (pc == null || _pendingRemoteCandidates.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final cand in queued) {
      try {
        await pc.addCandidate(cand);
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // Local Track Acquisition & Routing
  // ---------------------------------------------------------------------------

  Future<bool> _ensureAndroidPermission(Permission permission) async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final status = await permission.status;
      if (status.isGranted) return true;
      final requested = await permission.request();
      return requested.isGranted;
    } catch (_) {
      // Allow graceful fallback in headless/unit test environments.
      return true;
    }
  }

  Future<void> _acquireVoiceTrack({
    required AudioPreset preset,
    bool replaceExisting = false,
  }) async {
    final micGranted = await _ensureAndroidPermission(Permission.microphone);
    if (!micGranted) return;

    final isWhisper = preset == AudioPreset.whisper;
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': !isWhisper,
        'autoGainControl': true,
        'channelCount': 1,
        'sampleRate': 48000,
      },
      'video': false,
    };

    try {
      final newStream = await navigator.mediaDevices.getUserMedia(constraints);
      final newTrack = newStream.getAudioTracks().firstOrNull;
      if (newTrack == null) return;
      newTrack.enabled = !state.value.muted;

      final oldStream = _localVoiceStream;
      _localVoiceStream = newStream;

      if (replaceExisting && _voiceSender != null) {
        await _voiceSender!.replaceTrack(newTrack);
        _emitTrackMeta(
          streamId: newStream.id,
          trackId: newTrack.id ?? '',
          purpose: 'voice',
        );
      }

      telemetry.setTracks(
        partnerVoiceTrack: _remoteVoiceStream?.getAudioTracks().firstOrNull,
        localMicTrack: newTrack,
      );

      if (oldStream != null) {
        for (final t in oldStream.getTracks()) {
          await t.stop();
        }
        await oldStream.dispose();
      }
    } catch (_) {
      // Handled gracefully if mic permission denied or headless test env
    }
  }

  Future<bool> _acquireCameraTrack({bool batteryFriendly = false}) async {
    if (_localCameraStream != null) {
      localCameraRenderer.srcObject = _localCameraStream;
      _syncLocalVideoAspectRatio();
      return true;
    }
    final camGranted = await _ensureAndroidPermission(Permission.camera);
    if (!camGranted) return false;
    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': 'user',
          'width': {'ideal': batteryFriendly ? 640 : 1280},
          'height': {'ideal': batteryFriendly ? 480 : 720},
          'frameRate': {'ideal': batteryFriendly ? 20 : 30},
        },
      });
      _localCameraStream = stream;
      localCameraRenderer.srcObject = stream;
      _syncLocalVideoAspectRatio();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _applyCameraSenderBitrateCap({
    required bool batteryFriendly,
  }) async {
    final sender = _cameraSender;
    if (sender == null) return;
    try {
      final params = sender.parameters;
      if (params.encodings == null || params.encodings!.isEmpty) {
        params.encodings = [RTCRtpEncoding()];
      }
      for (final enc in params.encodings!) {
        enc.maxBitrate = batteryFriendly ? 600000 : 1500000;
        enc.maxFramerate = batteryFriendly ? 20 : 30;
      }
      await sender.setParameters(params);
    } catch (_) {}
  }

  Future<void> _stopLocalCamera() async {
    final pc = _pc;
    if (pc != null && _cameraSender != null) {
      try {
        await pc.removeTrack(_cameraSender!);
      } catch (_) {}
      _cameraSender = null;
    }
    final stream = _localCameraStream;
    _localCameraStream = null;
    localCameraRenderer.srcObject = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        await t.stop();
      }
      await stream.dispose();
    }
  }

  Future<void> _attachLocalTracksToPeer() async {
    final pc = _pc;
    if (pc == null) return;

    final voiceTrack = _localVoiceStream?.getAudioTracks().firstOrNull;
    if (voiceTrack != null && _voiceSender == null) {
      _voiceSender = await pc.addTrack(voiceTrack, _localVoiceStream!);
      _emitTrackMeta(
        streamId: _localVoiceStream!.id,
        trackId: voiceTrack.id ?? '',
        purpose: 'voice',
      );
    }

    await _attachCameraTrackToPeer();
  }

  Future<void> _attachCameraTrackToPeer() async {
    final pc = _pc;
    final camStream = _localCameraStream;
    final camTrack = camStream?.getVideoTracks().firstOrNull;
    if (pc == null || camStream == null || camTrack == null) return;

    if (_cameraSender == null) {
      _cameraSender = await pc.addTrack(camTrack, camStream);
    } else {
      await _cameraSender!.replaceTrack(camTrack);
    }
    _emitTrackMeta(
      streamId: camStream.id,
      trackId: camTrack.id ?? '',
      purpose: 'camera',
    );
  }

  Future<void> _attachScreenStreamToPeer(
    MediaStream stream, {
    required ScreenShareQualityPreset preset,
  }) async {
    final pc = _pc;
    if (pc == null) return;

    final videoTrack = stream.getVideoTracks().firstOrNull;
    if (videoTrack != null) {
      final transceiver = await pc.addTransceiver(
        track: videoTrack,
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendOnly,
          streams: [stream],
          sendEncodings: [
            RTCRtpEncoding(
              maxBitrate: preset.directMaxBitrateBps,
              maxFramerate: preset.maxFramerate,
            ),
          ],
        ),
      );
      _screenVideoSender = transceiver.sender;
      _emitTrackMeta(
        streamId: stream.id,
        trackId: videoTrack.id ?? '',
        purpose: 'screen_video',
        contentHint: preset.contentHint,
      );
    }

    final audioTrack = stream.getAudioTracks().firstOrNull;
    if (audioTrack != null) {
      _screenAudioSender = await pc.addTrack(audioTrack, stream);
      _emitTrackMeta(
        streamId: stream.id,
        trackId: audioTrack.id ?? '',
        purpose: 'screen_audio',
      );
    }
  }

  Future<void> _routeRemoteTrack(
    MediaStreamTrack track,
    RtcTrackMetaPayload? meta, {
    List<MediaStream> streams = const [],
  }) async {
    final purpose = meta?.purpose ?? _inferRemoteTrackPurpose(track);

    if (purpose == 'voice') {
      _remoteVoiceStream = streams.isNotEmpty
          ? streams.first
          : await createLocalMediaStream('remote_voice');
      if (streams.isEmpty) {
        await _remoteVoiceStream!.addTrack(track);
      }
      audioMixer.attachPartnerVoiceTrack(track);
      telemetry.setTracks(
        partnerVoiceTrack: track,
        localMicTrack: _localVoiceStream?.getAudioTracks().firstOrNull,
      );
      telemetry.setAudioLevelSamplingNeeded(true);
    } else if (purpose == 'screen_audio') {
      audioMixer.attachRemoteScreenAudioTrack(track);
      state.value = state.value.copyWith(remoteScreenAudioActive: true);
    } else if (purpose == 'screen_video') {
      final partner = state.value.roomState.participants
          .where((p) => p.userId != _selfUserId)
          .firstOrNull;
      if (partner != null && !partner.screenOn && meta?.purpose != 'screen_video') {
        return;
      }
      _remoteScreenStream = streams.isNotEmpty
          ? streams.first
          : await createLocalMediaStream('remote_screen');
      if (streams.isEmpty) {
        await _remoteScreenStream!.addTrack(track);
      }
      remoteScreenRenderer.srcObject = _remoteScreenStream;
      state.value = state.value.copyWith(remoteScreenActive: true);
      track.onEnded = () {
        remoteScreenRenderer.srcObject = null;
        _remoteScreenStream = null;
        state.value = state.value.copyWith(remoteScreenActive: false);
      };
    } else {
      // Camera video track — never bind stale track when partner camera is off
      final partner = state.value.roomState.participants
          .where((p) => p.userId != _selfUserId)
          .firstOrNull;
      if (partner != null && !partner.camOn) {
        return;
      }
      _remoteCameraStream = streams.isNotEmpty
          ? streams.first
          : await createLocalMediaStream('remote_camera');
      if (streams.isEmpty) {
        await _remoteCameraStream!.addTrack(track);
      }
      remoteCameraRenderer.srcObject = _remoteCameraStream;
      state.value = state.value.copyWith(remoteCameraActive: true);
      track.onEnded = () {
        remoteCameraRenderer.srcObject = null;
        _remoteCameraStream = null;
        state.value = state.value.copyWith(remoteCameraActive: false);
      };
      track.onMute = () {
        final p = state.value.roomState.participants
            .where((x) => x.userId != _selfUserId)
            .firstOrNull;
        if (p != null && !p.camOn) {
          remoteCameraRenderer.srcObject = null;
          _remoteCameraStream = null;
          state.value = state.value.copyWith(remoteCameraActive: false);
        }
      };
    }
  }

  String _inferRemoteTrackPurpose(MediaStreamTrack track) {
    if (track.kind == 'audio') {
      return _remoteVoiceStream == null ? 'voice' : 'screen_audio';
    }
    final partner = state.value.roomState.participants
        .where((p) => p.userId != _selfUserId)
        .firstOrNull;
    // Never misroute a renegotiated camera track into remoteScreenRenderer
    // unless partner explicitly has screenOn == true!
    if (partner != null && partner.screenOn &&
        (_remoteCameraStream != null || !partner.camOn)) {
      return 'screen_video';
    }
    return 'camera';
  }

  // ---------------------------------------------------------------------------
  // Codec Preferences & Adaptive TURN Bitrate Cap
  // ---------------------------------------------------------------------------

  Future<void> _applyCodecPreferences(RTCPeerConnection pc) async {
    try {
      final transceivers = await pc.getTransceivers();
      final videoCaps = await getRtpSenderCapabilities('video');
      final audioCaps = await getRtpSenderCapabilities('audio');

      final orderedVideo = _prioritizeCodecs(
        videoCaps.codecs ?? const [],
        preferredOrder: const ['video/h264', 'video/vp8', 'video/vp9'],
      );
      final orderedAudio = _prioritizeCodecs(
        audioCaps.codecs ?? const [],
        preferredOrder: const ['audio/opus'],
      );

      for (final t in transceivers) {
        final trackKind = t.sender.track?.kind ?? t.receiver.track?.kind;
        if (trackKind == 'video' && orderedVideo.isNotEmpty) {
          await t.setCodecPreferences(orderedVideo);
        } else if (trackKind == 'audio' && orderedAudio.isNotEmpty) {
          await t.setCodecPreferences(orderedAudio);
        }
      }
    } catch (_) {
      // Gracefully fall back to libwebrtc default codec negotiation.
    }
  }

  static List<RTCRtpCodecCapability> _prioritizeCodecs(
    List<RTCRtpCodecCapability> codecs, {
    required List<String> preferredOrder,
  }) {
    if (codecs.isEmpty) return const [];
    final copy = List<RTCRtpCodecCapability>.from(codecs);
    copy.sort((a, b) {
      final ia = preferredOrder.indexOf(a.mimeType.toLowerCase());
      final ib = preferredOrder.indexOf(b.mimeType.toLowerCase());
      final ra = ia == -1 ? 999 : ia;
      final rb = ib == -1 ? 999 : ib;
      return ra.compareTo(rb);
    });
    return copy;
  }

  Future<void> _handleRelayStateChanged(
    bool isRelayed,
    double outboundVideoKbps,
  ) async {
    if (!state.value.screenOn || _screenVideoSender == null) {
      _turnCapApplied = false;
      telemetry.setTurnCapActive(false);
      return;
    }

    if (isRelayed) {
      if (!_turnCapApplied) {
        await _applyScreenBitrateCap(relayed: true);
      } else if (!kIsWeb &&
          Platform.isWindows &&
          outboundVideoKbps > 3500 &&
          !_forceSdpBandwidthCap) {
        // Windows C++ wrapper fallback: if setParameters() did not clamp bitrate,
        // renegotiate with explicit SDP b=AS:2800 on the video m-line.
        _windowsCapViolationCount++;
        if (_windowsCapViolationCount >= 2) {
          _forceSdpBandwidthCap = true;
          await _createAndSendOffer();
        }
      }
    } else if (_turnCapApplied) {
      await _applyScreenBitrateCap(relayed: false);
    }
  }

  Future<void> _applyScreenBitrateCap({required bool relayed}) async {
    final sender = _screenVideoSender;
    if (sender == null) return;
    final preset = state.value.screenPreset;

    final targetBitrate =
        relayed ? turnRelayScreenMaxBitrateBps : preset.directMaxBitrateBps;
    final targetFps = relayed ? 30 : preset.maxFramerate;

    try {
      final params = sender.parameters;
      if (params.encodings == null || params.encodings!.isEmpty) {
        params.encodings = [RTCRtpEncoding()];
      }
      for (final enc in params.encodings!) {
        enc.maxBitrate = targetBitrate;
        enc.maxFramerate = targetFps;
      }
      await sender.setParameters(params);
    } catch (_) {}

    _turnCapApplied = relayed;
    if (!relayed) {
      _windowsCapViolationCount = 0;
      if (_forceSdpBandwidthCap) {
        _forceSdpBandwidthCap = false;
        await _createAndSendOffer();
      }
    }
    telemetry.setTurnCapActive(relayed);
  }

  /// Injects `b=AS:<kbps>` right after the `c=IN ...` line of every video m-section.
  static String _injectVideoBandwidthCapSdp(String sdp, int kbps) {
    if (sdp.isEmpty) return sdp;
    final lines = sdp.split('\r\n');
    final out = <String>[];
    bool inVideoSection = false;
    bool insertedInSection = false;

    for (final line in lines) {
      if (line.startsWith('m=')) {
        inVideoSection = line.startsWith('m=video');
        insertedInSection = false;
        out.add(line);
        continue;
      }
      if (inVideoSection && line.startsWith('b=AS:')) {
        out.add('b=AS:$kbps');
        insertedInSection = true;
        continue;
      }
      out.add(line);
      if (inVideoSection && !insertedInSection && line.startsWith('c=IN')) {
        out.add('b=AS:$kbps');
        insertedInSection = true;
      }
    }
    return out.join('\r\n');
  }

  // ---------------------------------------------------------------------------
  // Helpers & Teardown
  // ---------------------------------------------------------------------------

  Future<void> _ensureIceConfig({bool forceRefresh = false}) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = _iceConfig;
    if (!forceRefresh && current != null && current.expiresAt > nowMs + 60000) {
      return;
    }
    try {
      final cfg = await _api.getIceConfig();
      _iceConfig = cfg;
      state.value = state.value.copyWith(polite: cfg.polite);
    } catch (_) {
      _ws.requestIceConfig();
    }
  }

  void _emitTrackMeta({
    required String streamId,
    required String trackId,
    required String purpose,
    String contentHint = '',
  }) {
    if (trackId.isEmpty) return;
    _ws.sendRtcTrackMeta(
      RtcTrackMetaPayload(
        callEpoch: state.value.callEpoch,
        fromUserId: _selfUserId,
        streamId: streamId,
        trackId: trackId,
        purpose: purpose,
        contentHint: contentHint,
      ),
    );
  }

  void _syncRoomMediaState() {
    if (!state.value.inRoom) return;
    final s = state.value;
    _ws.sendRoomMediaState(
      muted: s.muted,
      deafened: s.deafened,
      camOn: s.camOn,
      screenOn: s.screenOn,
      sleepMode: s.sleepMode,
      audioPreset: s.audioPreset,
    );
  }

  bool _isStaleEpoch(String epoch) {
    final active = state.value.callEpoch;
    return active.isNotEmpty && epoch.isNotEmpty && epoch != active;
  }

  Future<void> _teardownMediaAndPeer() async {
    telemetry.attachPeerConnection(null);
    telemetry.setScreenSharingActive(false);
    telemetry.setAudioLevelSamplingNeeded(false);

    audioMixer.attachPartnerVoiceTrack(null);
    audioMixer.attachRemoteScreenAudioTrack(null);
    audioMixer.resetDucking();

    await _screenShareService.stopForegroundService();

    final pc = _pc;
    _pc = null;
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
    }

    for (final stream in [_localVoiceStream, _localCameraStream, _localScreenStream]) {
      if (stream != null) {
        for (final t in stream.getTracks()) {
          try {
            await t.stop();
          } catch (_) {}
        }
        try {
          await stream.dispose();
        } catch (_) {}
      }
    }

    _localVoiceStream = null;
    _localCameraStream = null;
    _localScreenStream = null;
    _remoteVoiceStream = null;
    _remoteCameraStream = null;
    _remoteScreenStream = null;
    _voiceSender = null;
    _cameraSender = null;
    _screenVideoSender = null;
    _screenAudioSender = null;
    _remoteTrackMeta.clear();
    _remoteTracksById.clear();
    _pendingRemoteCandidates.clear();
    _hasRemoteDescription = false;
    _turnCapApplied = false;
    _forceSdpBandwidthCap = false;
    _windowsCapViolationCount = 0;

    if (_renderersInitialized) {
      localCameraRenderer.srcObject = null;
      remoteCameraRenderer.srcObject = null;
      localScreenRenderer.srcObject = null;
      remoteScreenRenderer.srcObject = null;
    }
  }
}
