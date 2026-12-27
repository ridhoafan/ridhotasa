/// Isolated `getStats()` collector with dual-cadence polling:
/// - Stopped when no call is active (0 timers).
/// - 3s lightweight poll when call is active & Tech Inspector is CLOSED
///   (monitors TURN relay detection + RTT).
/// - 1s full telemetry snapshot when Tech Inspector is OPEN.
/// - Optional 120ms audio-level poll ONLY while Auto-Ducking + media are active.
///
/// Publishes immutable snapshots via dedicated `ValueNotifier`s so video
/// widgets never rebuild.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/models.dart';

typedef RelayStateChangedCallback = FutureOr<void> Function(
  bool isRelayed,
  double outboundVideoKbps,
);

typedef AudioLevelSampleCallback = void Function(
  double partnerVoiceLevel,
  double localMicLevel,
);

class RtcTelemetryCollector {
  RtcTelemetryCollector({
    this.onRelayStateChanged,
    this.onAudioLevelSample,
  });

  final RelayStateChangedCallback? onRelayStateChanged;
  final AudioLevelSampleCallback? onAudioLevelSample;

  final ValueNotifier<RtcTelemetrySnapshot> snapshot =
      ValueNotifier<RtcTelemetrySnapshot>(RtcTelemetrySnapshot.empty);

  final ValueNotifier<RelayAdvisoryState> relayAdvisory =
      ValueNotifier<RelayAdvisoryState>(RelayAdvisoryState.none);

  RTCPeerConnection? _pc;
  MediaStreamTrack? _partnerVoiceTrack;
  MediaStreamTrack? _localMicTrack;

  Timer? _statsTimer;
  Timer? _audioLevelTimer;

  bool _inspectorOpen = false;
  bool _screenSharingActive = false;
  bool _turnCapActive = false;
  bool _audioLevelSamplingNeeded = false;
  bool _isPollingStats = false;
  bool _isPollingAudio = false;
  bool _disposed = false;

  // Hysteresis for TURN relay detection (2 consecutive samples before flipping).
  bool _confirmedRelayed = false;
  int _relayPositiveStreak = 0;
  int _relayNegativeStreak = 0;

  // Previous byte counters for delta bitrate computation.
  int _prevSampleMs = 0;
  int _prevOutVideoBytes = 0;
  int _prevInVideoBytes = 0;
  int _prevOutAudioBytes = 0;
  int _prevInAudioBytes = 0;

  ServerTelemetryStats? _latestServerStats;

  bool get inspectorOpen => _inspectorOpen;

  void attachPeerConnection(RTCPeerConnection? pc) {
    _pc = pc;
    _resetCounters();
    if (pc == null) {
      stop();
    } else {
      _restartStatsTimer();
      _syncAudioLevelTimer();
    }
  }

  void setTracks({
    MediaStreamTrack? partnerVoiceTrack,
    MediaStreamTrack? localMicTrack,
  }) {
    _partnerVoiceTrack = partnerVoiceTrack;
    _localMicTrack = localMicTrack;
    _syncAudioLevelTimer();
  }

  void setInspectorOpen(bool open) {
    if (_inspectorOpen == open) return;
    _inspectorOpen = open;
    if (_pc != null) {
      _restartStatsTimer();
      unawaited(_pollStatsOnce());
    }
  }

  void setScreenSharingActive(bool active) {
    if (_screenSharingActive == active) return;
    _screenSharingActive = active;
    _publishRelayAdvisory();
  }

  void setTurnCapActive(bool active) {
    if (_turnCapActive == active) return;
    _turnCapActive = active;
    _publishRelayAdvisory();
    snapshot.value = snapshot.value.copyWith(turnCapActive: active);
  }

  void setAudioLevelSamplingNeeded(bool needed) {
    if (_audioLevelSamplingNeeded == needed) return;
    _audioLevelSamplingNeeded = needed;
    _syncAudioLevelTimer();
  }

  void updateIceConnectionState(String iceState) {
    if (_disposed) return;
    snapshot.value = snapshot.value.copyWith(iceConnectionState: iceState);
  }

  void updateServerStats(ServerTelemetryStats stats) {
    if (_disposed) return;
    _latestServerStats = stats;
    snapshot.value = snapshot.value.copyWith(serverStats: stats);
  }

  void stop() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _audioLevelTimer?.cancel();
    _audioLevelTimer = null;
    _resetCounters();
    if (!_disposed) {
      snapshot.value = RtcTelemetrySnapshot.empty;
      relayAdvisory.value = RelayAdvisoryState.none;
    }
  }

  void dispose() {
    _disposed = true;
    stop();
    snapshot.dispose();
    relayAdvisory.dispose();
  }

  // ---------------------------------------------------------------------------
  // Internal polling
  // ---------------------------------------------------------------------------

  void _restartStatsTimer() {
    _statsTimer?.cancel();
    if (_pc == null || _disposed) return;
    final interval = _inspectorOpen
        ? const Duration(seconds: 1)
        : const Duration(seconds: 3);
    _statsTimer = Timer.periodic(interval, (_) {
      unawaited(_pollStatsOnce());
    });
  }

  void _syncAudioLevelTimer() {
    final shouldRun = _pc != null &&
        !_disposed &&
        (_audioLevelSamplingNeeded || _inspectorOpen) &&
        (_partnerVoiceTrack != null || _localMicTrack != null);

    if (!shouldRun) {
      _audioLevelTimer?.cancel();
      _audioLevelTimer = null;
      return;
    }

    _audioLevelTimer ??= Timer.periodic(
      const Duration(milliseconds: 120),
      (_) => unawaited(_pollAudioLevelsOnce()),
    );
  }

  Future<void> _pollAudioLevelsOnce() async {
    final pc = _pc;
    if (pc == null || _isPollingAudio || _disposed) return;
    _isPollingAudio = true;
    try {
      double partnerLevel = 0.0;
      double localLevel = 0.0;

      if (_partnerVoiceTrack != null) {
        final reports = await pc.getStats(_partnerVoiceTrack);
        for (final r in reports) {
          if (r.type == 'inbound-rtp' || r.type == 'track') {
            final v = _toDouble(r.values['audioLevel']);
            if (v > partnerLevel) partnerLevel = v;
          }
        }
      }

      if (_localMicTrack != null) {
        final reports = await pc.getStats(_localMicTrack);
        for (final r in reports) {
          if (r.type == 'media-source' || r.type == 'track') {
            final v = _toDouble(r.values['audioLevel']);
            if (v > localLevel) localLevel = v;
          }
        }
      }

      onAudioLevelSample?.call(partnerLevel, localLevel);
    } catch (_) {
      // PeerConnection may close mid-poll; ignore cleanly.
    } finally {
      _isPollingAudio = false;
    }
  }

  Future<void> _pollStatsOnce() async {
    final pc = _pc;
    if (pc == null || _isPollingStats || _disposed) return;
    _isPollingStats = true;
    try {
      final reports = await pc.getStats();
      final byId = <String, StatsReport>{};
      for (final r in reports) {
        byId[r.id] = r;
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final dtSec =
          _prevSampleMs > 0 ? ((nowMs - _prevSampleMs) / 1000.0).clamp(0.1, 30.0) : 0.0;

      // 1. Active ICE candidate-pair -> TURN relay detection & RTT
      String localType = 'unknown';
      String remoteType = 'unknown';
      String protocol = '';
      double rttMs = snapshot.value.rttMs;
      bool sampleRelayed = false;
      bool foundActivePair = false;

      for (final r in reports) {
        if (r.type != 'candidate-pair') continue;
        final nominated = r.values['nominated'] == true;
        final state = r.values['state']?.toString() ?? '';
        final selected = r.values['selected'] == true;
        if (!nominated && !selected && state != 'succeeded') continue;

        final localId = r.values['localCandidateId']?.toString();
        final remoteId = r.values['remoteCandidateId']?.toString();
        final localCand = localId != null ? byId[localId] : null;
        final remoteCand = remoteId != null ? byId[remoteId] : null;

        localType = localCand?.values['candidateType']?.toString() ?? localType;
        remoteType = remoteCand?.values['candidateType']?.toString() ?? remoteType;
        protocol = localCand?.values['protocol']?.toString() ?? protocol;
        final rttSec = _toDouble(r.values['currentRoundTripTime']);
        if (rttSec > 0) {
          rttMs = rttSec * 1000.0;
        }
        sampleRelayed = localType == 'relay' || remoteType == 'relay';
        foundActivePair = true;
        if (nominated || selected) break;
      }

      // 2. Inbound / Outbound RTP counters, codecs, resolution, FPS
      int outVideoBytes = 0;
      int inVideoBytes = 0;
      int outAudioBytes = 0;
      int inAudioBytes = 0;
      int packetsReceived = 0;
      int packetsLost = 0;
      double audioJitterMs = 0;
      int videoW = 0;
      int videoH = 0;
      double videoFps = 0;
      String qualityReason = 'none';
      String audioCodec = snapshot.value.audioCodec;
      String videoCodec = snapshot.value.videoCodec;

      for (final r in reports) {
        final type = r.type;
        final mediaKind =
            (r.values['kind'] ?? r.values['mediaType'] ?? '').toString();
        final codecId = r.values['codecId']?.toString();
        final codecMime = codecId != null
            ? (byId[codecId]?.values['mimeType']?.toString() ?? '')
            : '';

        if (type == 'outbound-rtp') {
          if (mediaKind == 'video') {
            outVideoBytes += _toInt(r.values['bytesSent']);
            final w = _toInt(r.values['frameWidth']);
            final h = _toInt(r.values['frameHeight']);
            final fps = _toDouble(r.values['framesPerSecond']);
            if (w > videoW) {
              videoW = w;
              videoH = h;
            }
            if (fps > videoFps) videoFps = fps;
            final reason = r.values['qualityLimitationReason']?.toString();
            if (reason != null && reason.isNotEmpty && reason != 'none') {
              qualityReason = reason;
            }
            if (codecMime.isNotEmpty) videoCodec = _shortCodec(codecMime);
          } else if (mediaKind == 'audio') {
            outAudioBytes += _toInt(r.values['bytesSent']);
            if (codecMime.isNotEmpty) audioCodec = _shortCodec(codecMime);
          }
        } else if (type == 'inbound-rtp') {
          if (mediaKind == 'video') {
            inVideoBytes += _toInt(r.values['bytesReceived']);
            final w = _toInt(r.values['frameWidth']);
            final h = _toInt(r.values['frameHeight']);
            final fps = _toDouble(r.values['framesPerSecond']);
            if (w > videoW) {
              videoW = w;
              videoH = h;
            }
            if (fps > videoFps) videoFps = fps;
            if (codecMime.isNotEmpty && videoCodec.isEmpty) {
              videoCodec = _shortCodec(codecMime);
            }
          } else if (mediaKind == 'audio') {
            inAudioBytes += _toInt(r.values['bytesReceived']);
            final jitterSec = _toDouble(r.values['jitter']);
            if (jitterSec > 0) audioJitterMs = jitterSec * 1000.0;
            if (codecMime.isNotEmpty && audioCodec.isEmpty) {
              audioCodec = _shortCodec(codecMime);
            }
          }
          packetsReceived += _toInt(r.values['packetsReceived']);
          packetsLost += _toInt(r.values['packetsLost']);
        }
      }

      double outVideoKbps = snapshot.value.outboundVideoKbps;
      double inVideoKbps = snapshot.value.inboundVideoKbps;
      double outAudioKbps = snapshot.value.outboundAudioKbps;
      double inAudioKbps = snapshot.value.inboundAudioKbps;

      if (dtSec > 0) {
        outVideoKbps = _deltaKbps(outVideoBytes, _prevOutVideoBytes, dtSec);
        inVideoKbps = _deltaKbps(inVideoBytes, _prevInVideoBytes, dtSec);
        outAudioKbps = _deltaKbps(outAudioBytes, _prevOutAudioBytes, dtSec);
        inAudioKbps = _deltaKbps(inAudioBytes, _prevInAudioBytes, dtSec);
      }

      _prevSampleMs = nowMs;
      _prevOutVideoBytes = outVideoBytes;
      _prevInVideoBytes = inVideoBytes;
      _prevOutAudioBytes = outAudioBytes;
      _prevInAudioBytes = inAudioBytes;

      final totalPkts = packetsReceived + packetsLost;
      final lossPct =
          totalPkts > 0 ? ((packetsLost * 100.0) / totalPkts).clamp(0.0, 100.0) : 0.0;

      // 3. Apply 2-sample hysteresis to relay state transitions.
      if (foundActivePair) {
        if (sampleRelayed) {
          _relayPositiveStreak++;
          _relayNegativeStreak = 0;
          if (!_confirmedRelayed && _relayPositiveStreak >= 2) {
            _confirmedRelayed = true;
            _publishRelayAdvisory();
            await onRelayStateChanged?.call(true, outVideoKbps);
          } else if (_confirmedRelayed) {
            // Re-notify with latest outbound bitrate so Windows fallback cap can verify.
            await onRelayStateChanged?.call(true, outVideoKbps);
          }
        } else {
          _relayNegativeStreak++;
          _relayPositiveStreak = 0;
          if (_confirmedRelayed && _relayNegativeStreak >= 2) {
            _confirmedRelayed = false;
            _publishRelayAdvisory();
            await onRelayStateChanged?.call(false, outVideoKbps);
          }
        }
      }

      if (!_disposed) {
        snapshot.value = RtcTelemetrySnapshot(
          iceConnectionState: snapshot.value.iceConnectionState,
          localCandidateType: localType,
          remoteCandidateType: remoteType,
          transportProtocol: protocol,
          isRelayed: _confirmedRelayed,
          turnCapActive: _turnCapActive,
          rttMs: rttMs,
          audioJitterMs: audioJitterMs,
          packetLossPercent: lossPct,
          audioCodec: audioCodec,
          videoCodec: videoCodec,
          outboundVideoKbps: outVideoKbps,
          inboundVideoKbps: inVideoKbps,
          outboundAudioKbps: outAudioKbps,
          inboundAudioKbps: inAudioKbps,
          videoWidth: videoW,
          videoHeight: videoH,
          videoFps: videoFps,
          qualityLimitationReason: qualityReason,
          serverStats: _latestServerStats,
          sampledAtMs: nowMs,
        );
      }
    } catch (_) {
      // Ignore transient getStats error while renegotiating or closing.
    } finally {
      _isPollingStats = false;
    }
  }

  void _publishRelayAdvisory() {
    if (_disposed) return;
    relayAdvisory.value = RelayAdvisoryState(
      isRelayed: _confirmedRelayed,
      turnCapActive: _turnCapActive,
      suggestWatchSync: _confirmedRelayed && _screenSharingActive,
    );
  }

  void _resetCounters() {
    _confirmedRelayed = false;
    _relayPositiveStreak = 0;
    _relayNegativeStreak = 0;
    _prevSampleMs = 0;
    _prevOutVideoBytes = 0;
    _prevInVideoBytes = 0;
    _prevOutAudioBytes = 0;
    _prevInAudioBytes = 0;
    _turnCapActive = false;
  }

  static double _deltaKbps(int current, int previous, double dtSec) {
    if (current < previous) return 0.0;
    return ((current - previous) * 8.0) / (dtSec * 1000.0);
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _toDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static String _shortCodec(String mime) {
    final idx = mime.indexOf('/');
    return idx >= 0 ? mime.substring(idx + 1).toUpperCase() : mime.toUpperCase();
  }
}
