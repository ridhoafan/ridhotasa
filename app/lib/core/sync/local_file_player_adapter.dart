/// Local Video File Watch-Sync adapter powered by `media_kit` (`libmpv`).
/// Supports `.mp4`, `.mkv`, `.webm`, embedded subtitles, continuous `0.95x–1.05x`
/// pitch-preserved rate nudging, and true `0%–200%` volume boost (`volume-max`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'watch_sync_adapter.dart';

class LocalFilePlayerAdapter implements WatchSyncPlayerAdapter {
  LocalFilePlayerAdapter({
    bool enableHardwareAcceleration = true,
  }) {
    player = Player(
      configuration: const PlayerConfiguration(
        pitch: false,
      ),
    );
    videoController = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: enableHardwareAcceleration,
      ),
    );
    _initStreams();
  }

  late final Player player;
  late final VideoController videoController;

  final ValueNotifier<WatchSyncPlaybackSnapshot> _playback =
      ValueNotifier<WatchSyncPlaybackSnapshot>(const WatchSyncPlaybackSnapshot());

  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  bool _volumeMaxConfigured = false;
  bool _disposed = false;

  @override
  bool get supportsContinuousRate => true;

  @override
  bool get supportsVolumeBoost => true;

  @override
  ValueListenable<WatchSyncPlaybackSnapshot> get playback => _playback;

  @override
  void Function(int positionMs)? onUserPlay;

  @override
  void Function(int positionMs)? onUserPause;

  @override
  void Function(int positionMs)? onUserSeek;

  @override
  void Function(bool buffering, int positionMs)? onBufferingChanged;

  @override
  void Function(int durationMs)? onDurationKnown;

  /// Call once at app startup before constructing [LocalFilePlayerAdapter].
  static void ensureMediaKitInitialized() {
    MediaKit.ensureInitialized();
  }

  Future<void> openLocalFile(String filePath, {bool autoPlay = false}) async {
    await _ensureVolumeMaxConfigured();
    await player.open(Media(filePath), play: autoPlay);
    _playback.value = _playback.value.copyWith(isReady: true);
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    await player.play();
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    await player.pause();
  }

  @override
  Future<void> seekTo(int positionMs) async {
    if (_disposed) return;
    await player.seek(Duration(milliseconds: positionMs.clamp(0, 86400000)));
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    if (_disposed) return;
    final clamped = rate.clamp(0.5, 2.0);
    await player.setRate(clamped);
    _playback.value = _playback.value.copyWith(playbackRate: clamped);
  }

  @override
  Future<void> setVolumePercent(double percent) async {
    if (_disposed) return;
    final clamped = percent.clamp(0.0, 200.0);
    if (clamped > 100.0) {
      await _ensureVolumeMaxConfigured();
      final nativePlayer = player.platform;
      if (nativePlayer is NativePlayer) {
        await nativePlayer.setProperty('volume', clamped.toStringAsFixed(1));
        return;
      }
    }
    await player.setVolume(clamped.clamp(0.0, 100.0));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await player.dispose();
    _playback.dispose();
  }

  Future<void> _ensureVolumeMaxConfigured() async {
    if (_volumeMaxConfigured) return;
    try {
      final nativePlayer = player.platform;
      if (nativePlayer is NativePlayer) {
        await nativePlayer.setProperty('volume-max', '200');
      }
      _volumeMaxConfigured = true;
    } catch (_) {}
  }

  void _initStreams() {
    _subs.add(
      player.stream.playing.listen((playing) {
        if (_disposed) return;
        final prev = _playback.value;
        _playback.value = prev.copyWith(isPlaying: playing);
        if (playing && !prev.isPlaying) {
          onUserPlay?.call(_playback.value.positionMs);
        } else if (!playing && prev.isPlaying) {
          onUserPause?.call(_playback.value.positionMs);
        }
      }),
    );

    _subs.add(
      player.stream.buffering.listen((buffering) {
        if (_disposed) return;
        final prev = _playback.value;
        if (prev.isBuffering != buffering) {
          _playback.value = prev.copyWith(isBuffering: buffering);
          onBufferingChanged?.call(buffering, _playback.value.positionMs);
        }
      }),
    );

    _subs.add(
      player.stream.position.listen((pos) {
        if (_disposed) return;
        final ms = pos.inMilliseconds;
        final prev = _playback.value;
        final jumpMs = (ms - prev.positionMs).abs();
        _playback.value = prev.copyWith(positionMs: ms);
        // Detect manual user scrub jumps (>1.8s jump within a single tick).
        if (prev.isReady && jumpMs > 1800) {
          onUserSeek?.call(ms);
        }
      }),
    );

    _subs.add(
      player.stream.duration.listen((dur) {
        if (_disposed) return;
        final ms = dur.inMilliseconds;
        if (ms > 0 && ms != _playback.value.durationMs) {
          _playback.value = _playback.value.copyWith(durationMs: ms);
          onDurationKnown?.call(ms);
        }
      }),
    );

    _subs.add(
      player.stream.rate.listen((rate) {
        if (_disposed) return;
        _playback.value = _playback.value.copyWith(playbackRate: rate);
      }),
    );
  }
}
