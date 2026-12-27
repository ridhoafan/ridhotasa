/// Watch-Sync Client Engine supporting BOTH YouTube and Local Video Files:
/// - NTP-compensated server timeline projection
/// - Local File (`media_kit`): soft playbackRate nudge (`0.95x–1.05x`) for
///   150ms–1200ms drift; hard seek only when `|drift| > 1500ms`
/// - YouTube IFrame: 800ms tolerance + debounced hard seek (4s cooldown)
/// - Local echo avoidance (`isApplyingRemoteState` + 600ms suppression + monotonic version)
/// - Local file duration/hash sanity check + optional ±200ms manual BT offset nudge
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../audio/audio.dart';
import '../models/models.dart';
import '../network/network.dart';
import 'file_fingerprint.dart';
import 'watch_sync_adapter.dart';

class WatchSyncUiState {
  const WatchSyncUiState({
    this.remoteState = SyncStatePayload.idle,
    this.localFilePath,
    this.localFileMeta,
    this.fileMatchStatus = FileMatchStatus.none,
    this.driftMs = 0,
    this.appliedRate = 1.0,
    this.manualOffsetMs = 0,
    this.isRateNudging = false,
    this.statusMessage,
  });

  final SyncStatePayload remoteState;
  final String? localFilePath;
  final SyncFileMeta? localFileMeta;
  final FileMatchStatus fileMatchStatus;
  final int driftMs;
  final double appliedRate;

  /// Optional user offset nudge (e.g. ±200ms for Bluetooth earbud latency).
  final int manualOffsetMs;

  final bool isRateNudging;
  final String? statusMessage;

  bool get isActive => remoteState.active;

  WatchSyncUiState copyWith({
    SyncStatePayload? remoteState,
    Object? localFilePath = _keep,
    Object? localFileMeta = _keep,
    FileMatchStatus? fileMatchStatus,
    int? driftMs,
    double? appliedRate,
    int? manualOffsetMs,
    bool? isRateNudging,
    Object? statusMessage = _keep,
  }) {
    return WatchSyncUiState(
      remoteState: remoteState ?? this.remoteState,
      localFilePath: identical(localFilePath, _keep)
          ? this.localFilePath
          : localFilePath as String?,
      localFileMeta: identical(localFileMeta, _keep)
          ? this.localFileMeta
          : localFileMeta as SyncFileMeta?,
      fileMatchStatus: fileMatchStatus ?? this.fileMatchStatus,
      driftMs: driftMs ?? this.driftMs,
      appliedRate: appliedRate ?? this.appliedRate,
      manualOffsetMs: manualOffsetMs ?? this.manualOffsetMs,
      isRateNudging: isRateNudging ?? this.isRateNudging,
      statusMessage: identical(statusMessage, _keep)
          ? this.statusMessage
          : statusMessage as String?,
    );
  }
}

const Object _keep = Object();

class WatchSyncEngine {
  WatchSyncEngine({
    required WsClient wsClient,
    required DualAudioMixer audioMixer,
  })  : _ws = wsClient,
        _audioMixer = audioMixer {
    _wsSub = _ws.events.listen(_handleWsEvent);
  }

  static const int softDriftMinMs = 150;
  static const int softDriftReleaseMs = 80;
  static const int softDriftMaxMs = 1200;
  static const int hardSeekThresholdMs = 1500;
  static const int youtubeSeekThresholdMs = 800;

  final WsClient _ws;
  final DualAudioMixer _audioMixer;

  final ValueNotifier<WatchSyncUiState> state =
      ValueNotifier<WatchSyncUiState>(const WatchSyncUiState());

  StreamSubscription<WsEnvelope>? _wsSub;
  WatchSyncPlayerAdapter? _adapter;
  Timer? _driftTimer;

  int _opSeq = 0;
  int _lastAppliedVersion = -1;
  bool _isApplyingRemote = false;
  DateTime _suppressLocalEmitUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastYouTubeHardSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isNudging = false;
  bool _disposed = false;

  WatchSyncPlayerAdapter? get adapter => _adapter;

  /// Attach the active player adapter (`LocalFilePlayerAdapter` or `YouTubePlayerAdapter`).
  void attachAdapter(WatchSyncPlayerAdapter? adapter) {
    if (_adapter == adapter) return;
    _detachCurrentAdapterCallbacks();
    _adapter = adapter;

    if (adapter == null) {
      _audioMixer.attachWatchSyncVolumeSink(null);
      _audioMixer.setMediaPlaybackActive(false);
      _stopDriftLoop();
      return;
    }

    _audioMixer.attachWatchSyncVolumeSink(
      (volPercent) => adapter.setVolumePercent(volPercent),
      supportsBoost: adapter.supportsVolumeBoost,
    );

    adapter.onUserPlay = (posMs) {
      if (_shouldSuppressLocalEmit()) return;
      final session = state.value.remoteState;
      if (!session.active) return;
      _ws.sendSyncPlay(
        opId: _nextOpId(),
        sessionId: session.sessionId,
        positionMs: posMs,
      );
    };

    adapter.onUserPause = (posMs) {
      if (_shouldSuppressLocalEmit()) return;
      final session = state.value.remoteState;
      if (!session.active) return;
      _ws.sendSyncPause(
        opId: _nextOpId(),
        sessionId: session.sessionId,
        positionMs: posMs,
      );
    };

    adapter.onUserSeek = (posMs) {
      if (_shouldSuppressLocalEmit()) return;
      final session = state.value.remoteState;
      if (!session.active) return;
      _ws.sendSyncSeek(
        opId: _nextOpId(),
        sessionId: session.sessionId,
        positionMs: posMs,
      );
    };

    adapter.onBufferingChanged = (buffering, posMs) {
      final session = state.value.remoteState;
      if (!session.active) return;
      _ws.sendSyncBuffer(
        sessionId: session.sessionId,
        buffering: buffering,
        positionMs: posMs,
      );
    };

    adapter.onDurationKnown = (durMs) {
      final meta = state.value.localFileMeta;
      if (meta != null && meta.durationMs <= 0 && durMs > 0) {
        final updated = SyncFileMeta(
          name: meta.name,
          durationMs: durMs,
          sizeBytes: meta.sizeBytes,
          quickHash: meta.quickHash,
        );
        _updateLocalFileMatch(updated);
      }
    };

    if (state.value.remoteState.active) {
      _startDriftLoop();
    }
  }

  // ---------------------------------------------------------------------------
  // User Actions (YouTube & Local File)
  // ---------------------------------------------------------------------------

  Future<bool> startYouTubeSession(
    String urlOrId, {
    String? title,
  }) async {
    final videoId = extractYouTubeVideoId(urlOrId);
    if (videoId == null) return false;
    unawaited(_ws.calibrateClock());
    _ws.sendSyncLoad(
      opId: _nextOpId(),
      sourceType: 'youtube',
      mediaId: videoId,
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : 'YouTube ($videoId)',
    );
    return true;
  }

  Future<SyncFileMeta> startLocalFileSession(
    String filePath, {
    int durationMs = 0,
    String? title,
  }) async {
    unawaited(_ws.calibrateClock());
    final meta = await computeLocalFileFingerprint(
      filePath,
      durationMs: durationMs,
    );
    state.value = state.value.copyWith(
      localFilePath: filePath,
      localFileMeta: meta,
      fileMatchStatus: FileMatchStatus.exact,
    );
    _ws.sendSyncLoad(
      opId: _nextOpId(),
      sourceType: 'local_file',
      mediaId: meta.name,
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : meta.name,
      fileMeta: meta,
    );
    return meta;
  }

  /// Called by partner when selecting their matching local movie file.
  Future<FileMatchStatus> selectMatchingLocalFile(
    String filePath, {
    int durationMs = 0,
  }) async {
    final meta = await computeLocalFileFingerprint(
      filePath,
      durationMs: durationMs,
    );
    state.value = state.value.copyWith(localFilePath: filePath);
    final match = _updateLocalFileMatch(meta);
    final session = state.value.remoteState;
    if (session.active) {
      _ws.sendSyncReady(
        sessionId: session.sessionId,
        ready: true,
        fileMeta: meta,
      );
    }
    return match;
  }

  Future<void> markReady() async {
    final session = state.value.remoteState;
    if (!session.active) return;
    _ws.sendSyncReady(
      sessionId: session.sessionId,
      ready: true,
      fileMeta: state.value.localFileMeta,
    );
  }

  Future<void> requestPlay() async {
    final session = state.value.remoteState;
    if (!session.active) return;
    final pos = _adapter?.playback.value.positionMs ?? session.positionMs;
    _ws.sendSyncPlay(
      opId: _nextOpId(),
      sessionId: session.sessionId,
      positionMs: pos,
    );
  }

  Future<void> requestPause() async {
    final session = state.value.remoteState;
    if (!session.active) return;
    final pos = _adapter?.playback.value.positionMs ?? session.positionMs;
    _ws.sendSyncPause(
      opId: _nextOpId(),
      sessionId: session.sessionId,
      positionMs: pos,
    );
  }

  Future<void> requestSeek(int positionMs) async {
    final session = state.value.remoteState;
    if (!session.active) return;
    _ws.sendSyncSeek(
      opId: _nextOpId(),
      sessionId: session.sessionId,
      positionMs: positionMs.clamp(0, 86400000),
    );
  }

  Future<void> requestRate(double rate) async {
    final session = state.value.remoteState;
    if (!session.active) return;
    _ws.sendSyncRate(
      opId: _nextOpId(),
      sessionId: session.sessionId,
      playbackRate: rate.clamp(0.5, 2.0),
    );
  }

  void nudgeManualOffsetMs(int deltaMs) {
    final next = (state.value.manualOffsetMs + deltaMs).clamp(-2000, 2000);
    state.value = state.value.copyWith(manualOffsetMs: next);
  }

  void closeSession() {
    final session = state.value.remoteState;
    if (session.active) {
      _ws.sendSyncClose(sessionId: session.sessionId);
    }
    _resetSession();
  }

  /// Pure drift-decision calculation exposed for deterministic unit tests.
  static ({bool shouldHardSeek, double targetRate, bool isNudging})
      computeDriftCorrection({
    required int driftMs,
    required double baseRate,
    required bool supportsContinuousRate,
    required bool currentlyNudging,
  }) {
    final absDrift = driftMs.abs();

    if (!supportsContinuousRate) {
      return (
        shouldHardSeek: absDrift > youtubeSeekThresholdMs,
        targetRate: baseRate,
        isNudging: false,
      );
    }

    if (absDrift > hardSeekThresholdMs) {
      return (shouldHardSeek: true, targetRate: baseRate, isNudging: false);
    }

    if (currentlyNudging && absDrift < softDriftReleaseMs) {
      return (shouldHardSeek: false, targetRate: baseRate, isNudging: false);
    }

    if (absDrift >= softDriftMinMs || currentlyNudging) {
      // Proportional nudge within 0.95x..1.05x around baseRate.
      final ratio = (absDrift / softDriftMaxMs).clamp(0.25, 1.0);
      final delta = 0.05 * ratio;
      // If local is ahead (driftMs > 0), slow down; if behind (driftMs < 0), speed up.
      final multiplier = driftMs > 0 ? (1.0 - delta) : (1.0 + delta);
      final clampedRate = (baseRate * multiplier).clamp(0.5, 2.0);
      return (
        shouldHardSeek: false,
        targetRate: clampedRate,
        isNudging: true,
      );
    }

    return (shouldHardSeek: false, targetRate: baseRate, isNudging: false);
  }

  Future<void> dispose() async {
    _disposed = true;
    await _wsSub?.cancel();
    _stopDriftLoop();
    _detachCurrentAdapterCallbacks();
    state.dispose();
  }

  // ---------------------------------------------------------------------------
  // Inbound Server Events & Drift Loop
  // ---------------------------------------------------------------------------

  void _handleWsEvent(WsEnvelope env) {
    if (_disposed) return;
    switch (env.type) {
      case WsEventTypes.stateSnapshot:
        final snap = StateSnapshotPayload.fromJson(env.payload);
        unawaited(_applyRemoteSyncState(snap.sync, isSnapshot: true));
      case WsEventTypes.syncState:
        final syncState = SyncStatePayload.fromJson(env.payload);
        unawaited(_applyRemoteSyncState(syncState));
      case WsEventTypes.syncTick:
        final tick = SyncTickPayload.fromJson(env.payload);
        _applyRemoteTick(tick);
      default:
        break;
    }
  }

  Future<void> _applyRemoteSyncState(
    SyncStatePayload incoming, {
    bool isSnapshot = false,
  }) async {
    if (!incoming.active) {
      _resetSession();
      return;
    }

    // Ignore stale out-of-order versions unless session changed or snapshot refreshed.
    final sameSession = incoming.sessionId == state.value.remoteState.sessionId;
    if (sameSession && !isSnapshot && incoming.version < _lastAppliedVersion) {
      return;
    }
    _lastAppliedVersion = incoming.version;

    final fileMatch = (incoming.isLocalFile &&
            incoming.fileMeta != null &&
            state.value.localFileMeta != null)
        ? state.value.localFileMeta!.compareWith(incoming.fileMeta!)
        : state.value.fileMatchStatus;

    state.value = state.value.copyWith(
      remoteState: incoming,
      fileMatchStatus: fileMatch,
      statusMessage: _deriveStatusMessage(incoming, fileMatch),
    );

    _audioMixer.setMediaPlaybackActive(incoming.isPlaying);
    _startDriftLoop();

    final adapter = _adapter;
    if (adapter == null) return;

    await _runSuppressed(() async {
      final serverNow = _ws.clock.serverNowMs();
      final expectedPos =
          incoming.projectedPositionMs(serverNow) + state.value.manualOffsetMs;
      final localPos = adapter.playback.value.positionMs;
      final drift = localPos - expectedPos;

      if (drift.abs() > hardSeekThresholdMs ||
          (!adapter.supportsContinuousRate &&
              drift.abs() > youtubeSeekThresholdMs) ||
          !incoming.isPlaying) {
        await adapter.seekTo(expectedPos.clamp(0, 86400000));
      }

      if (incoming.isPlaying) {
        await adapter.setPlaybackRate(incoming.playbackRate);
        await adapter.play();
      } else {
        await adapter.pause();
        await adapter.setPlaybackRate(incoming.playbackRate);
      }
    });
  }

  void _applyRemoteTick(SyncTickPayload tick) {
    final current = state.value.remoteState;
    if (!current.active || tick.sessionId != current.sessionId) return;
    if (tick.version < current.version) return;

    state.value = state.value.copyWith(
      remoteState: SyncStatePayload(
        active: current.active,
        sessionId: current.sessionId,
        version: tick.version,
        sourceType: current.sourceType,
        mediaId: current.mediaId,
        title: current.title,
        fileMeta: current.fileMeta,
        state: current.state,
        positionMs: tick.positionMs,
        playbackRate: current.playbackRate,
        updatedAtServerMs: tick.updatedAtServerMs,
        controllerUserId: current.controllerUserId,
        actorUserId: current.actorUserId,
        opId: current.opId,
        readyUserIds: current.readyUserIds,
        bufferingUserIds: current.bufferingUserIds,
      ),
    );
  }

  void _startDriftLoop() {
    _driftTimer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_checkAndCorrectDrift()),
    );
  }

  void _stopDriftLoop() {
    _driftTimer?.cancel();
    _driftTimer = null;
    _isNudging = false;
  }

  Future<void> _checkAndCorrectDrift() async {
    if (_disposed || _isApplyingRemote) return;
    final adapter = _adapter;
    final remote = state.value.remoteState;
    if (adapter == null || !remote.active || !remote.isPlaying) return;
    if (!adapter.playback.value.isReady || adapter.playback.value.isBuffering) {
      return;
    }

    final serverNow = _ws.clock.serverNowMs();
    final expectedPos =
        remote.projectedPositionMs(serverNow) + state.value.manualOffsetMs;
    final localPos = adapter.playback.value.positionMs;
    final driftMs = localPos - expectedPos;

    final decision = computeDriftCorrection(
      driftMs: driftMs,
      baseRate: remote.playbackRate,
      supportsContinuousRate: adapter.supportsContinuousRate,
      currentlyNudging: _isNudging,
    );

    _isNudging = decision.isNudging;

    if (decision.shouldHardSeek) {
      if (!adapter.supportsContinuousRate) {
        final sinceLast = DateTime.now().difference(_lastYouTubeHardSeekAt);
        if (sinceLast < const Duration(seconds: 4)) {
          state.value = state.value.copyWith(driftMs: driftMs);
          return;
        }
        _lastYouTubeHardSeekAt = DateTime.now();
      }
      final leadMs = adapter.supportsContinuousRate ? 150 : 250;
      await _runSuppressed(() async {
        await adapter.seekTo((expectedPos + leadMs).clamp(0, 86400000));
        await adapter.setPlaybackRate(remote.playbackRate);
      });
    } else if ((adapter.playback.value.playbackRate - decision.targetRate)
            .abs() >
        0.005) {
      await _runSuppressed(() async {
        await adapter.setPlaybackRate(decision.targetRate);
      });
    }

    state.value = state.value.copyWith(
      driftMs: driftMs,
      appliedRate: decision.targetRate,
      isRateNudging: decision.isNudging,
    );
  }

  FileMatchStatus _updateLocalFileMatch(SyncFileMeta localMeta) {
    final remoteMeta = state.value.remoteState.fileMeta;
    final match = remoteMeta != null
        ? localMeta.compareWith(remoteMeta)
        : FileMatchStatus.exact;
    state.value = state.value.copyWith(
      localFileMeta: localMeta,
      fileMatchStatus: match,
      statusMessage: _deriveStatusMessage(state.value.remoteState, match),
    );
    return match;
  }

  String? _deriveStatusMessage(
    SyncStatePayload remote,
    FileMatchStatus fileMatch,
  ) {
    if (remote.bufferingUserIds.isNotEmpty) {
      return 'Lagi nunggu sinyal memuat video...';
    }
    if (remote.isLocalFile) {
      switch (fileMatch) {
        case FileMatchStatus.mismatch:
          return 'Durasi file berbeda, pastikan film yang dipilih sama ya.';
        case FileMatchStatus.durationOnlyWarning:
          return 'File-nya kayaknya sedikit beda versi, tetap lanjut bareng?';
        case FileMatchStatus.none:
          return 'Pilih file film yang sama di perangkatmu yuk!';
        case FileMatchStatus.exact:
          return 'Sudah barengan ✓';
      }
    }
    return remote.isPlaying ? 'Sudah barengan ✓' : 'Dijeda bareng';
  }

  Future<void> _runSuppressed(Future<void> Function() action) async {
    _isApplyingRemote = true;
    _suppressLocalEmitUntil =
        DateTime.now().add(const Duration(milliseconds: 600));
    try {
      await action();
    } finally {
      _isApplyingRemote = false;
    }
  }

  bool _shouldSuppressLocalEmit() {
    return _isApplyingRemote ||
        DateTime.now().isBefore(_suppressLocalEmitUntil);
  }

  void _resetSession() {
    _stopDriftLoop();
    _lastAppliedVersion = -1;
    _audioMixer.setMediaPlaybackActive(false);
    state.value = const WatchSyncUiState();
  }

  void _detachCurrentAdapterCallbacks() {
    final prev = _adapter;
    if (prev == null) return;
    prev.onUserPlay = null;
    prev.onUserPause = null;
    prev.onUserSeek = null;
    prev.onBufferingChanged = null;
    prev.onDurationKnown = null;
  }

  String _nextOpId() =>
      'op_${++_opSeq}_${DateTime.now().millisecondsSinceEpoch}';
}
