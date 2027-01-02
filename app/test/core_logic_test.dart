import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/core/audio/audio.dart';
import 'package:ridhotasa/core/models/models.dart';
import 'package:ridhotasa/core/network/session_store.dart';
import 'package:ridhotasa/core/sync/file_fingerprint.dart';
import 'package:ridhotasa/core/sync/watch_sync_engine.dart';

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

  group('v1.1.0 YouTube anti-seek-loop guardrails', () {
    test('blocks seek while buffering, during 6s play grace, during 15s cooldown, or on single spike', () {
      // Buffering -> NEVER seek even with 10s drift.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 10000,
          consecutiveHighDriftSamples: 3,
          isBuffering: true,
          sincePlayStart: const Duration(seconds: 30),
          sinceLastSeek: const Duration(seconds: 30),
        ),
        isFalse,
      );

      // Inside 6s post-play grace period -> NEVER seek.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 5000,
          consecutiveHighDriftSamples: 3,
          isBuffering: false,
          sincePlayStart: const Duration(seconds: 4),
          sinceLastSeek: const Duration(seconds: 30),
        ),
        isFalse,
      );

      // Inside 15s seek cooldown -> NEVER seek.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 5000,
          consecutiveHighDriftSamples: 3,
          isBuffering: false,
          sincePlayStart: const Duration(seconds: 30),
          sinceLastSeek: const Duration(seconds: 10),
        ),
        isFalse,
      );

      // Single drift sample (streak == 1) -> NEVER seek.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 4500,
          consecutiveHighDriftSamples: 1,
          isBuffering: false,
          sincePlayStart: const Duration(seconds: 30),
          sinceLastSeek: const Duration(seconds: 30),
        ),
        isFalse,
      );

      // Within 3000ms threshold -> NEVER seek.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 2500,
          consecutiveHighDriftSamples: 4,
          isBuffering: false,
          sincePlayStart: const Duration(seconds: 30),
          sinceLastSeek: const Duration(seconds: 30),
        ),
        isFalse,
      );

      // All guardrails satisfied -> seek permitted.
      expect(
        WatchSyncEngine.shouldYouTubeAutoSeek(
          driftMs: 3500,
          consecutiveHighDriftSamples: 2,
          isBuffering: false,
          sincePlayStart: const Duration(seconds: 20),
          sinceLastSeek: const Duration(seconds: 20),
        ),
        isTrue,
      );
    });
  });

  group('v1.1.0 Models & Default Server URL', () {
    test('kDefaultServerUrl points to production ridhotasa server', () {
      expect(kDefaultServerUrl, equals('https://ridhotasa.afandev.web.id'));
    });

    test('MemoryAlbum and LocketHistoryItem round-trip JSON cleanly', () {
      final albumJson = <String, dynamic>{
        'id': 7,
        'title': 'Liburan Bandung',
        'cover_media_id': 'med_01',
        'cover_url': '/api/media/med_01/thumb',
        'cover_thumb_url': '/api/media/med_01/thumb',
        'item_count': 4,
        'created_by': 1,
        'created_at': 1735280000000,
        'updated_at': 1735280005000,
      };
      final album = MemoryAlbum.fromJson(albumJson);
      expect(album.title, 'Liburan Bandung');
      expect(album.itemCount, 4);
      expect(album.toJson(), equals(albumJson));

      final locketJson = <String, dynamic>{
        'id': 12,
        'media_id': 'med_locket_12',
        'url': '/api/media/med_locket_12',
        'thumb_url': '/api/media/med_locket_12/thumb',
        'caption': 'Kopi pagi',
        'sender_id': 2,
        'created_at': 1735280010000,
      };
      final item = LocketHistoryItem.fromJson(locketJson);
      expect(item.caption, 'Kopi pagi');
      expect(item.toJson(), equals(locketJson));
    });
  });

  group('v1.2.0 CoupleMilestone, Mood & AppearancePreferences', () {
    test('CoupleMilestone round-trips JSON and computes daysFromNow', () {
      final msJson = <String, dynamic>{
        'id': 3,
        'title': 'Ketemu Jogja',
        'target_date': '2027-07-20',
        'icon': 'train',
        'kind': 'countdown',
        'is_pinned_widget': true,
        'created_by': 1,
        'created_at': 1735280000000,
        'updated_at': 1735280005000,
      };
      final ms = CoupleMilestone.fromJson(msJson);
      expect(ms.title, 'Ketemu Jogja');
      expect(ms.isPinnedWidget, isTrue);
      expect(ms.toJson(), equals(msJson));
      expect(ms.daysFromNow(DateTime(2027, 7, 10)), equals(10));
    });

    test('AppearancePreferences round-trips and evaluates overnight quiet hours', () {
      const prefs = AppearancePreferences(
        baseTheme: 'senja',
        accentPaletteId: 'sakura',
        bubbleStyle: 'whatsapp',
        wallpaperMode: 'pattern_stars',
        wallpaperDim: 0.4,
        textScale: 1.1,
        widgetStyle: 'full_photo',
        chatSoundPreset: 'chime',
        ringtonePreset: 'piano',
        vibrationEnabled: true,
        quietHoursEnabled: true,
        quietStartHour: 23,
        quietEndHour: 7,
        keepAliveEnabled: true,
      );
      final rt = AppearancePreferences.fromJson(prefs.toJson());
      expect(rt.accentPaletteId, 'sakura');
      expect(rt.bubbleStyle, 'whatsapp');
      expect(rt.widgetStyle, 'full_photo');
      expect(rt.isInQuietHours(DateTime(2027, 1, 2, 23, 30)), isTrue);
      expect(rt.isInQuietHours(DateTime(2027, 1, 2, 3, 15)), isTrue);
      expect(rt.isInQuietHours(DateTime(2027, 1, 2, 12, 0)), isFalse);

      final quietOff = prefs.copyWith(quietHoursEnabled: false);
      expect(quietOff.isInQuietHours(DateTime(2027, 1, 2, 2, 0)), isFalse);
    });
  });
}
