/// Unified Watch-Sync player adapter abstraction implemented by both
/// [LocalFilePlayerAdapter] (`media_kit`) and [YouTubePlayerAdapter]
/// (`flutter_inappwebview`).
library;

import 'package:flutter/foundation.dart';

class WatchSyncPlaybackSnapshot {
  const WatchSyncPlaybackSnapshot({
    this.isReady = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.playbackRate = 1.0,
  });

  final bool isReady;
  final bool isPlaying;
  final bool isBuffering;
  final int positionMs;
  final int durationMs;
  final double playbackRate;

  WatchSyncPlaybackSnapshot copyWith({
    bool? isReady,
    bool? isPlaying,
    bool? isBuffering,
    int? positionMs,
    int? durationMs,
    double? playbackRate,
  }) {
    return WatchSyncPlaybackSnapshot(
      isReady: isReady ?? this.isReady,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      playbackRate: playbackRate ?? this.playbackRate,
    );
  }
}

abstract class WatchSyncPlayerAdapter {
  /// Whether this player supports smooth continuous micro-rate nudging
  /// (`0.95x–1.05x`). True for `media_kit`, false for YouTube IFrame API.
  bool get supportsContinuousRate;

  /// Whether volume can be boosted above 100% (`200%` for `media_kit`).
  bool get supportsVolumeBoost;

  ValueListenable<WatchSyncPlaybackSnapshot> get playback;

  /// Local user-initiated playback events (suppressed during remote sync apply).
  void Function(int positionMs)? onUserPlay;
  void Function(int positionMs)? onUserPause;
  void Function(int positionMs)? onUserSeek;
  void Function(bool buffering, int positionMs)? onBufferingChanged;
  void Function(int durationMs)? onDurationKnown;

  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(int positionMs);
  Future<void> setPlaybackRate(double rate);

  /// Volume in percent: `0.0..200.0` (boosted players) or `0.0..100.0`.
  Future<void> setVolumePercent(double percent);

  Future<void> dispose();
}
