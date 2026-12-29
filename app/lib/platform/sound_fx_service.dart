import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Warm, lightweight Sound FX engine for `ridhotasa` (Discord-style room join/leave,
/// mute/unmute, Kangen chime, chat pop, and outgoing/incoming ringtone loop).
///
/// Respects `sleepModeMuted` so 3 AM sleep-call reconnects stay silent, and guards
/// every platform call so headless tests and audio-less environments never throw.
class SoundFxService {
  AudioPlayer? _fxPlayer;
  AudioPlayer? _ringPlayer;

  bool _enabled = true;
  bool _sleepModeMuted = false;
  bool _isRinging = false;

  bool get isEnabled => _enabled;
  bool get isSleepModeMuted => _sleepModeMuted;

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

  Future<void> playRoomJoin() => _playOnce('sounds/room_join.wav', volume: 0.72);

  Future<void> playRoomLeave() => _playOnce('sounds/room_leave.wav', volume: 0.65);

  Future<void> playPartnerJoin() => _playOnce('sounds/partner_join.wav', volume: 0.75);

  Future<void> playMute(bool muted) =>
      _playOnce(muted ? 'sounds/mute_on.wav' : 'sounds/mute_off.wav', volume: 0.55);

  Future<void> playKangen() => _playOnce('sounds/kangen.wav', volume: 0.80);

  Future<void> playMsgPop() => _playOnce('sounds/msg_pop.wav', volume: 0.55);

  Future<void> startRingOutgoing() => _startRing('sounds/ring_out.wav', volume: 0.50);

  Future<void> startRingIncoming() => _startRing('sounds/ring_in.wav', volume: 0.85);

  Future<void> stopRinging() async {
    if (!_isRinging && _ringPlayer == null) return;
    _isRinging = false;
    try {
      await _ringPlayer?.stop();
    } catch (_) {}
  }

  Future<void> _playOnce(String assetPath, {double volume = 0.7}) async {
    if (!_enabled || _sleepModeMuted || kIsWeb) return;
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
