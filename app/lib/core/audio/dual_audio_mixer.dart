/// Dual Audio Mixer (Partner Voice vs Media/Screen-Share/Watch-Sync) +
/// smooth Attack/Hold/Release Auto-Ducking engine.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/models.dart';

/// Sink callback that receives the effective media volume percent (`0.0..200.0`).
typedef MediaVolumeSink = FutureOr<void> Function(double effectiveVolumePercent);

class DualAudioMixerState {
  const DualAudioMixerState({
    this.voiceVolume = 1.0,
    this.mediaVolume = 0.85,
    this.voiceMuted = false,
    this.mediaMuted = false,
    this.autoDuckEnabled = true,
    this.duckGainFloor = 0.45,
    this.audioPreset = AudioPreset.normal,
    this.supportsMediaBoost = false,
    this.mediaPlaybackActive = false,
  });

  /// Partner voice slider: `0.0..1.5` (UI 0%–150%) or up to `2.0`.
  /// `0.0..1.0` maps linearly to WebRTC track gain; `>1.0` adds relative
  /// headroom by proportionally attenuating competing media audio without clipping.
  final double voiceVolume;

  /// Media / Watch-Sync / Screen-Audio slider: `0.0..2.0` (Local File) or `0.0..1.0`.
  final double mediaVolume;

  final bool voiceMuted;
  final bool mediaMuted;
  final bool autoDuckEnabled;

  /// Target multiplier during partner speech (`0.45` = dip 55%).
  final double duckGainFloor;

  final AudioPreset audioPreset;
  final bool supportsMediaBoost;
  final bool mediaPlaybackActive;

  double get maxMediaVolume => supportsMediaBoost ? 2.0 : 1.0;

  DualAudioMixerState copyWith({
    double? voiceVolume,
    double? mediaVolume,
    bool? voiceMuted,
    bool? mediaMuted,
    bool? autoDuckEnabled,
    double? duckGainFloor,
    AudioPreset? audioPreset,
    bool? supportsMediaBoost,
    bool? mediaPlaybackActive,
  }) {
    return DualAudioMixerState(
      voiceVolume: voiceVolume ?? this.voiceVolume,
      mediaVolume: mediaVolume ?? this.mediaVolume,
      voiceMuted: voiceMuted ?? this.voiceMuted,
      mediaMuted: mediaMuted ?? this.mediaMuted,
      autoDuckEnabled: autoDuckEnabled ?? this.autoDuckEnabled,
      duckGainFloor: duckGainFloor ?? this.duckGainFloor,
      audioPreset: audioPreset ?? this.audioPreset,
      supportsMediaBoost: supportsMediaBoost ?? this.supportsMediaBoost,
      mediaPlaybackActive: mediaPlaybackActive ?? this.mediaPlaybackActive,
    );
  }
}

class DualAudioMixer {
  DualAudioMixer({
    this.attackDuration = const Duration(milliseconds: 150),
    this.holdDuration = const Duration(milliseconds: 1300),
    this.releaseDuration = const Duration(milliseconds: 600),
    this.speechTriggerThreshold = 0.035,
    this.speechReleaseThreshold = 0.020,
  });

  final Duration attackDuration;
  final Duration holdDuration;
  final Duration releaseDuration;
  final double speechTriggerThreshold;
  final double speechReleaseThreshold;

  final ValueNotifier<DualAudioMixerState> state =
      ValueNotifier<DualAudioMixerState>(const DualAudioMixerState());

  /// Isolated high-frequency notifier for VU meters & "Lagi ngecilin film..." pill.
  /// Video widgets MUST NEVER subscribe to this.
  final ValueNotifier<AudioLevelsSnapshot> audioLevels =
      ValueNotifier<AudioLevelsSnapshot>(AudioLevelsSnapshot.silent);

  MediaStreamTrack? _partnerVoiceTrack;
  MediaStreamTrack? _remoteScreenAudioTrack;
  MediaVolumeSink? _watchSyncVolumeSink;

  bool _partnerSpeaking = false;
  bool _localSpeaking = false;
  DateTime? _lastSpeechDetectedAt;
  double _currentDuckMultiplier = 1.0;
  double _targetDuckMultiplier = 1.0;
  double _lastAppliedMediaPercent = -1;
  Timer? _envelopeTimer;
  bool _disposed = false;

  /// Attach the remote partner voice WebRTC audio track.
  void attachPartnerVoiceTrack(MediaStreamTrack? track) {
    _partnerVoiceTrack = track;
    _applyVoiceTrackGain();
  }

  /// Attach optional remote screen-share audio WebRTC track.
  void attachRemoteScreenAudioTrack(MediaStreamTrack? track) {
    _remoteScreenAudioTrack = track;
    _applyEffectiveMediaVolume(force: true);
  }

  /// Attach Watch-Sync player volume sink (`LocalFilePlayerAdapter` or `YouTubePlayerAdapter`).
  void attachWatchSyncVolumeSink(
    MediaVolumeSink? sink, {
    bool supportsBoost = false,
  }) {
    _watchSyncVolumeSink = sink;
    final clampedMedia =
        supportsBoost ? state.value.mediaVolume : state.value.mediaVolume.clamp(0.0, 1.0);
    state.value = state.value.copyWith(
      supportsMediaBoost: supportsBoost,
      mediaVolume: clampedMedia,
    );
    _applyEffectiveMediaVolume(force: true);
  }

  void setMediaPlaybackActive(bool active) {
    if (state.value.mediaPlaybackActive == active) return;
    state.value = state.value.copyWith(mediaPlaybackActive: active);
    if (!active) {
      _targetDuckMultiplier = 1.0;
      _ensureEnvelopeRunning();
    }
  }

  void setVoiceVolume(double volume) {
    final clamped = volume.clamp(0.0, 2.0);
    state.value = state.value.copyWith(
      voiceVolume: clamped,
      voiceMuted: clamped <= 0.001,
    );
    _applyVoiceTrackGain();
    _applyEffectiveMediaVolume();
  }

  void setMediaVolume(double volume) {
    final clamped = volume.clamp(0.0, state.value.maxMediaVolume);
    state.value = state.value.copyWith(
      mediaVolume: clamped,
      mediaMuted: clamped <= 0.001,
    );
    _applyEffectiveMediaVolume(force: true);
  }

  void toggleVoiceMute([bool? muted]) {
    final next = muted ?? !state.value.voiceMuted;
    state.value = state.value.copyWith(voiceMuted: next);
    _applyVoiceTrackGain();
    _applyEffectiveMediaVolume();
  }

  void toggleMediaMute([bool? muted]) {
    final next = muted ?? !state.value.mediaMuted;
    state.value = state.value.copyWith(mediaMuted: next);
    _applyEffectiveMediaVolume(force: true);
  }

  void setAutoDuckEnabled(bool enabled) {
    state.value = state.value.copyWith(autoDuckEnabled: enabled);
    if (!enabled) {
      _targetDuckMultiplier = 1.0;
      _ensureEnvelopeRunning();
    }
  }

  void setDuckGainFloor(double floor) {
    state.value = state.value.copyWith(duckGainFloor: floor.clamp(0.15, 0.85));
    if (_partnerSpeaking && state.value.autoDuckEnabled) {
      _targetDuckMultiplier = state.value.duckGainFloor;
      _ensureEnvelopeRunning();
    }
  }

  void setAudioPreset(AudioPreset preset) {
    state.value = state.value.copyWith(audioPreset: preset);
  }

  /// Feeds partner & local audio level samples (`0.0..1.0`) from WebRTC `getStats()`.
  void ingestAudioLevels({
    required double partnerVoiceLevel,
    double localMicLevel = 0.0,
    DateTime? now,
  }) {
    if (_disposed) return;
    final ts = now ?? DateTime.now();

    // Hysteresis prevents rapid chatter near the threshold.
    if (_partnerSpeaking) {
      if (partnerVoiceLevel < speechReleaseThreshold) {
        _partnerSpeaking = false;
      } else {
        _lastSpeechDetectedAt = ts;
      }
    } else if (partnerVoiceLevel > speechTriggerThreshold) {
      _partnerSpeaking = true;
      _lastSpeechDetectedAt = ts;
    }

    _localSpeaking = localMicLevel > speechTriggerThreshold;

    final shouldDuck = state.value.autoDuckEnabled &&
        !state.value.voiceMuted &&
        (state.value.mediaPlaybackActive || _remoteScreenAudioTrack != null);

    if (shouldDuck && _partnerSpeaking) {
      _targetDuckMultiplier = state.value.duckGainFloor;
      _ensureEnvelopeRunning();
    } else if (shouldDuck && _lastSpeechDetectedAt != null) {
      final silenceElapsed = ts.difference(_lastSpeechDetectedAt!);
      if (silenceElapsed >= holdDuration) {
        _targetDuckMultiplier = 1.0;
        _ensureEnvelopeRunning();
      }
    } else if (_targetDuckMultiplier != 1.0) {
      _targetDuckMultiplier = 1.0;
      _ensureEnvelopeRunning();
    }

    audioLevels.value = AudioLevelsSnapshot(
      partnerVoiceLevel: partnerVoiceLevel.clamp(0.0, 1.0),
      localMicLevel: localMicLevel.clamp(0.0, 1.0),
      partnerSpeaking: _partnerSpeaking,
      localSpeaking: _localSpeaking,
      isDucking: _currentDuckMultiplier < 0.96,
      duckMultiplier: _currentDuckMultiplier,
    );
  }

  /// Pure computation helper (exposed for unit tests).
  double computeEffectiveMediaVolumePercent() {
    final s = state.value;
    if (s.mediaMuted) return 0.0;

    // Headroom boost: when partner voice slider > 100%, gently scale down
    // competing media volume so voice stands out without digital clipping.
    final voiceHeadroomFactor =
        (!s.voiceMuted && s.voiceVolume > 1.0) ? (1.0 / s.voiceVolume).clamp(0.5, 1.0) : 1.0;

    final effectiveRatio = s.mediaVolume * voiceHeadroomFactor * _currentDuckMultiplier;
    final maxPercent = s.supportsMediaBoost ? 200.0 : 100.0;
    return (effectiveRatio * 100.0).clamp(0.0, maxPercent);
  }

  void _ensureEnvelopeRunning() {
    if (_disposed) return;
    if ((_currentDuckMultiplier - _targetDuckMultiplier).abs() < 0.005) {
      _currentDuckMultiplier = _targetDuckMultiplier;
      _envelopeTimer?.cancel();
      _envelopeTimer = null;
      _applyEffectiveMediaVolume();
      return;
    }

    _envelopeTimer ??= Timer.periodic(
      const Duration(milliseconds: 30),
      (_) => _stepEnvelope(30),
    );
  }

  void _stepEnvelope(int tickMs) {
    if (_disposed) {
      _envelopeTimer?.cancel();
      _envelopeTimer = null;
      return;
    }

    // Hold check while ducked and waiting for hangover to expire.
    if (!_partnerSpeaking &&
        _targetDuckMultiplier < 1.0 &&
        _lastSpeechDetectedAt != null &&
        DateTime.now().difference(_lastSpeechDetectedAt!) >= holdDuration) {
      _targetDuckMultiplier = 1.0;
    }

    final diff = _targetDuckMultiplier - _currentDuckMultiplier;
    if (diff.abs() < 0.008) {
      _currentDuckMultiplier = _targetDuckMultiplier;
      _applyEffectiveMediaVolume();
      _publishDuckState();
      if (_currentDuckMultiplier == 1.0 && !_partnerSpeaking) {
        _envelopeTimer?.cancel();
        _envelopeTimer = null;
      }
      return;
    }

    final isAttacking = diff < 0;
    final rampMs =
        isAttacking ? attackDuration.inMilliseconds : releaseDuration.inMilliseconds;
    final step = (tickMs / rampMs.clamp(30, 5000)) * (1.0 - state.value.duckGainFloor);

    if (isAttacking) {
      _currentDuckMultiplier =
          (_currentDuckMultiplier - step).clamp(_targetDuckMultiplier, 1.0);
    } else {
      _currentDuckMultiplier =
          (_currentDuckMultiplier + step).clamp(0.0, _targetDuckMultiplier);
    }

    _applyEffectiveMediaVolume();
    _publishDuckState();
  }

  void _publishDuckState() {
    final prev = audioLevels.value;
    audioLevels.value = AudioLevelsSnapshot(
      partnerVoiceLevel: prev.partnerVoiceLevel,
      localMicLevel: prev.localMicLevel,
      partnerSpeaking: prev.partnerSpeaking,
      localSpeaking: prev.localSpeaking,
      isDucking: _currentDuckMultiplier < 0.96,
      duckMultiplier: _currentDuckMultiplier,
    );
  }

  void _applyVoiceTrackGain() {
    final track = _partnerVoiceTrack;
    if (track == null) return;
    final gain =
        state.value.voiceMuted ? 0.0 : state.value.voiceVolume.clamp(0.0, 1.0);
    try {
      Helper.setVolume(gain, track);
    } catch (_) {}
  }

  void _applyEffectiveMediaVolume({bool force = false}) {
    final effectivePercent = computeEffectiveMediaVolumePercent();
    if (!force && (effectivePercent - _lastAppliedMediaPercent).abs() < 0.8) {
      return;
    }
    _lastAppliedMediaPercent = effectivePercent;

    final sink = _watchSyncVolumeSink;
    if (sink != null) {
      try {
        sink(effectivePercent);
      } catch (_) {}
    }

    final screenAudio = _remoteScreenAudioTrack;
    if (screenAudio != null) {
      try {
        Helper.setVolume((effectivePercent / 100.0).clamp(0.0, 1.0), screenAudio);
      } catch (_) {}
    }
  }

  void resetDucking() {
    _partnerSpeaking = false;
    _lastSpeechDetectedAt = null;
    _currentDuckMultiplier = 1.0;
    _targetDuckMultiplier = 1.0;
    _envelopeTimer?.cancel();
    _envelopeTimer = null;
    _applyEffectiveMediaVolume(force: true);
    audioLevels.value = AudioLevelsSnapshot.silent;
  }

  void dispose() {
    _disposed = true;
    _envelopeTimer?.cancel();
    _envelopeTimer = null;
    state.dispose();
    audioLevels.dispose();
  }
}
