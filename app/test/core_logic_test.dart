import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/core/audio/audio.dart';
import 'package:ridhotasa/core/models/models.dart';
import 'package:ridhotasa/core/sync/file_fingerprint.dart';

void main() {
  group('DualAudioMixer', () {
    test('computes headroom scaling above 100% voice and media boost up to 200%', () {
      final mixer = DualAudioMixer();
      addTearDown(mixer.dispose);

      double lastSinkPercent = -1;
      mixer.attachWatchSyncVolumeSink((p) => lastSinkPercent = p, supportsBoost: true);
      mixer.setMediaVolume(1.5); // 150% boost for local file
      expect(mixer.computeEffectiveMediaVolumePercent(), closeTo(150.0, 0.1));
      expect(lastSinkPercent, closeTo(150.0, 0.1));

      // Raising partner voice to 150% applies proportional headroom to media so voice stands out.
      mixer.setVoiceVolume(1.5);
      expect(mixer.computeEffectiveMediaVolumePercent(), closeTo(100.0, 0.5));

      // Muting media forces 0%.
      mixer.toggleMediaMute(true);
      expect(mixer.computeEffectiveMediaVolumePercent(), equals(0.0));
    });

    test('auto-ducking hysteresis triggers on partner speech and resets cleanly', () async {
      final mixer = DualAudioMixer(
        attackDuration: const Duration(milliseconds: 30),
        holdDuration: const Duration(milliseconds: 60),
        releaseDuration: const Duration(milliseconds: 30),
      );
      addTearDown(mixer.dispose);

      mixer.setMediaPlaybackActive(true);
      mixer.setAutoDuckEnabled(true);

      // Below trigger threshold -> not speaking, not ducking.
      mixer.ingestAudioLevels(partnerVoiceLevel: 0.01);
      expect(mixer.audioLevels.value.partnerSpeaking, isFalse);

      // Above trigger threshold -> partner speaking, duck envelope starts.
      mixer.ingestAudioLevels(partnerVoiceLevel: 0.25);
      expect(mixer.audioLevels.value.partnerSpeaking, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(mixer.audioLevels.value.isDucking, isTrue);
      expect(mixer.audioLevels.value.duckMultiplier, lessThan(0.9));

      mixer.resetDucking();
      expect(mixer.audioLevels.value.isDucking, isFalse);
      expect(mixer.audioLevels.value.duckMultiplier, equals(1.0));
    });
  });

  group('FileFingerprint & YouTube extraction', () {
    test('computes deterministic quick_hash and detects exact/duration/mismatch', () async {
      final tmp = await Directory.systemTemp.createTemp('ridhotasa_fp_');
      addTearDown(() => tmp.delete(recursive: true));

      final f1 = File('${tmp.path}/movie_a.mkv');
      final f2 = File('${tmp.path}/movie_b.mkv');
      final bytes = List<int>.generate(150000, (i) => i % 251);
      await f1.writeAsBytes(bytes);
      await f2.writeAsBytes(bytes);

      final m1 = await computeLocalFileFingerprint(f1.path, durationMs: 7200000);
      final m2 = await computeLocalFileFingerprint(f2.path, durationMs: 7200000);
      expect(m1.quickHash, equals(m2.quickHash));
      expect(m1.compareWith(m2), equals(FileMatchStatus.exact));

      // Same duration (+/- 2s) but different hash -> durationMatchDifferentHash.
      final diffHash = SyncFileMeta(
        name: 'movie_reencode.mkv',
        durationMs: 7201000,
        sizeBytes: m1.sizeBytes + 50,
        quickHash: 'different_hash_value',
      );
      expect(m1.compareWith(diffHash), equals(FileMatchStatus.durationOnlyWarning));

      // Duration delta > 2s -> mismatch.
      final wrongMovie = SyncFileMeta(
        name: 'other.mkv',
        durationMs: 3600000,
        sizeBytes: 999999,
        quickHash: 'other_hash',
      );
      expect(m1.compareWith(wrongMovie), equals(FileMatchStatus.mismatch));
    });

    test('extracts YouTube video IDs from all common URL formats', () {
      expect(extractYouTubeVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://youtube.com/shorts/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://www.youtube.com/embed/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('not a youtube link'), isNull);
    });
  });

  group('SyncStatePayload projection', () {
    test('projects playback position accurately while playing and freezes while paused', () {
      const playing = SyncStatePayload(
        active: true,
        sessionId: 'sync_1',
        version: 3,
        sourceType: 'local_file',
        mediaId: 'movie.mkv',
        title: 'Movie',
        state: 'playing',
        positionMs: 10000,
        playbackRate: 1.5,
        updatedAtServerMs: 1000000,
        controllerUserId: 1,
        actorUserId: 1,
        opId: 'op_1',
        readyUserIds: [1, 2],
        bufferingUserIds: [],
      );
      // 4 seconds elapsed at 1.5x -> +6000ms = 16000ms.
      expect(playing.projectedPositionMs(1004000), equals(16000));

      const paused = SyncStatePayload(
        active: true,
        sessionId: 'sync_1',
        version: 4,
        sourceType: 'local_file',
        mediaId: 'movie.mkv',
        title: 'Movie',
        state: 'paused',
        positionMs: 16000,
        playbackRate: 1.5,
        updatedAtServerMs: 1004000,
        controllerUserId: 1,
        actorUserId: 1,
        opId: 'op_2',
        readyUserIds: [1, 2],
        bufferingUserIds: [],
      );
      expect(paused.projectedPositionMs(1020000), equals(16000));
    });
  });
}
