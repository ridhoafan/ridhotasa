import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Warm, customizable Sound FX engine for `ridhotasa` (Discord/WhatsApp chimes,
/// selectable chat & ringtone presets, Quiet Hours, and Sleep Mode mute).
class SoundFxService {
  AudioPlayer? _fxPlayer;
  AudioPlayer? _ringPlayer;
  Timer? _previewStopTimer;

  bool _enabled = true;
  bool _sleepModeMuted = false;
  bool _isRinging = false;

  String _chatSoundPreset = 'pop'; // pop | chime | bell | silent
  String _ringtonePreset = 'cozy'; // cozy | piano | system
  bool _quietHoursEnabled = false;
  int _quietStartHour = 23;
  int _quietEndHour = 6;

  bool get isEnabled => _enabled;
  bool get isSleepModeMuted => _sleepModeMuted;
  String get chatSoundPreset => _chatSoundPreset;
  String get ringtonePreset => _ringtonePreset;
  bool get quietHoursEnabled => _quietHoursEnabled;

  void setEnabled(bool enabled) {
    _enabled = enabled;
    if (!enabled) {
      stopRinging();
    }
  }

  void setSleepModeMuted(bool muted) {
    _sleepModeMuted = muted;
    if (muted) {
      stopRinging();
    }
  }

  void setChatSoundPreset(String preset) {
    _chatSoundPreset = preset;
  }

  void setRingtonePreset(String preset) {
    _ringtonePreset = preset;
  }

  void setQuietHours({
    required bool enabled,
    int startHour = 23,
    int endHour = 6,
  }) {
    _quietHoursEnabled = enabled;
    _quietStartHour = startHour.clamp(0, 23);
    _quietEndHour = endHour.clamp(0, 23);
  }

  bool isInQuietHours([DateTime? now]) {
    if (!_quietHoursEnabled) return false;
    final hour = (now ?? DateTime.now()).hour;
    if (_quietStartHour == _quietEndHour) return false;
    if (_quietStartHour < _quietEndHour) {
      return hour >= _quietStartHour && hour < _quietEndHour;
    }
    return hour >= _quietStartHour || hour < _quietEndHour;
  }

  String _chatAssetForPreset(String preset) {
    switch (preset) {
      case 'chime':
        return 'sounds/ridhotasa_msg_chime.wav';
      case 'bell':
        return 'sounds/ridhotasa_msg_bell.wav';
      case 'pop':
      default:
        return 'sounds/ridhotasa_msg_pop.wav';
    }
  }

  String _ringAssetForPreset(String preset) {
    switch (preset) {
      case 'piano':
        return 'sounds/ridhotasa_ring_piano.wav';
      case 'system':
        return 'sounds/ring_in.wav';
      case 'cozy':
      default:
        return 'sounds/ridhotasa_ring_cozy.wav';
    }
  }

  Future<void> playRoomJoin() => _playOnce('sounds/room_join.wav', volume: 0.72);

  Future<void> playRoomLeave() => _playOnce('sounds/room_leave.wav', volume: 0.65);

  Future<void> playPartnerJoin() => _playOnce('sounds/partner_join.wav', volume: 0.75);

  Future<void> playMute(bool muted) =>
      _playOnce(muted ? 'sounds/mute_on.wav' : 'sounds/mute_off.wav', volume: 0.55);

  Future<void> playKangen() => _playOnce('sounds/ridhotasa_kangen.wav', volume: 0.85);

  Future<void> playMsgPop() {
    if (_chatSoundPreset == 'silent' || isInQuietHours()) {
      return Future<void>.value();
    }
    return _playOnce(_chatAssetForPreset(_chatSoundPreset), volume: 0.65);
  }

  /// Instant preview for Settings -> Suara & Notifikasi (ignores Quiet Hours).
  Future<void> previewChatSound(String preset) {
    if (preset == 'silent') return Future<void>.value();
    return _playOnce(_chatAssetForPreset(preset), volume: 0.75, ignoreSilenceGuards: true);
  }

  /// Instant 1.8s preview of selected incoming ringtone preset.
  Future<void> previewRingtone(String preset) async {
    _previewStopTimer?.cancel();
    await _playOnce(_ringAssetForPreset(preset), volume: 0.82, ignoreSilenceGuards: true);
    _previewStopTimer = Timer(const Duration(milliseconds: 1900), () {
      try {
        _fxPlayer?.stop();
      } catch (_) {}
    });
  }

  Future<void> previewKangen() =>
      _playOnce('sounds/ridhotasa_kangen.wav', volume: 0.85, ignoreSilenceGuards: true);

  Future<void> startRingOutgoing() => _startRing('sounds/ring_out.wav', volume: 0.50);

  Future<void> startRingIncoming() =>
      _startRing(_ringAssetForPreset(_ringtonePreset), volume: 0.90);

  Future<void> stopRinging() async {
    if (!_isRinging && _ringPlayer == null) return;
    _isRinging = false;
    try {
      await _ringPlayer?.stop();
    } catch (_) {}
  }

  Future<void> _playOnce(
    String assetPath, {
    double volume = 0.7,
    bool ignoreSilenceGuards = false,
  }) async {
    if (kIsWeb) return;
    if (!ignoreSilenceGuards && (!_enabled || _sleepModeMuted)) return;
    try {
      _fxPlayer ??= AudioPlayer(playerId: 'ridhotasa_fx');
      await _fxPlayer!.setReleaseMode(ReleaseMode.stop);
      await _fxPlayer!.setVolume(volume);
      await _fxPlayer!.play(AssetSource(assetPath), mode: PlayerMode.lowLatency);
    } catch (_) {
      // Safe no-op in headless/test environments without native audio backend.
    }
  }

  Future<void> _startRing(String assetPath, {double volume = 0.7}) async {
    if (!_enabled || _sleepModeMuted || kIsWeb) return;
    try {
      _ringPlayer ??= AudioPlayer(playerId: 'ridhotasa_ring');
      _isRinging = true;
      await _ringPlayer!.setReleaseMode(ReleaseMode.loop);
      await _ringPlayer!.setVolume(volume);
      await _ringPlayer!.play(AssetSource(assetPath));
    } catch (_) {
      _isRinging = false;
    }
  }

  void dispose() {
    _previewStopTimer?.cancel();
    _isRinging = false;
    try {
      _fxPlayer?.dispose();
    } catch (_) {}
    try {
      _ringPlayer?.dispose();
    } catch (_) {}
    _fxPlayer = null;
    _ringPlayer = null;
  }
}
