import 'package:flutter/foundation.dart';

import '../core/audio/audio_route_port.dart' as core_audio;
import '../core/rtc/screen_share_service_port.dart';
import 'audio_route_controller.dart';
import 'native_call_bridge.dart';
import 'screen_share_service_bridge.dart';

/// Adapts [ScreenShareServiceBridge] to `flutter-rtc`'s [ScreenShareServicePort].
class NativeScreenShareServicePort implements ScreenShareServicePort {
  const NativeScreenShareServicePort(this._bridge);

  final ScreenShareServiceBridge _bridge;

  @override
  Future<void> startForegroundService() async {
    await _bridge.startScreenShareService();
  }

  @override
  Future<void> stopForegroundService() async {
    await _bridge.stopScreenShareService();
  }
}

/// Adapts [NativeCallBridge] to `flutter-rtc`'s [CallForegroundServicePort].
class NativeCallForegroundServicePort implements CallForegroundServicePort {
  const NativeCallForegroundServicePort(this._bridge);

  final NativeCallBridge _bridge;

  @override
  Future<void> startCallService({
    required String partnerName,
    required bool isSleepMode,
  }) async {
    await _bridge.startOngoingCallService(
      partnerName: partnerName,
      sleepMode: isSleepMode,
    );
  }

  @override
  Future<void> updateCallService({
    required String partnerName,
    required bool muted,
    required bool isSleepMode,
  }) async {
    await _bridge.updateOngoingCallService(
      partnerName: partnerName,
      isMuted: muted,
      sleepMode: isSleepMode,
    );
  }

  @override
  Future<void> stopCallService() async {
    await _bridge.stopOngoingCallService();
  }
}

/// Adapts [AudioRouteController] to `flutter-rtc`'s [core_audio.AudioRoutePort].
class NativeAudioRoutePort implements core_audio.AudioRoutePort {
  NativeAudioRoutePort(this._controller) {
    _controller.addListener(_syncState);
    _syncState();
  }

  final AudioRouteController _controller;
  final ValueNotifier<core_audio.AudioRouteState> _state =
      ValueNotifier<core_audio.AudioRouteState>(const core_audio.AudioRouteState());

  @override
  ValueListenable<core_audio.AudioRouteState> get state => _state;

  void _syncState() {
    final s = _controller.value;
    _state.value = core_audio.AudioRouteState(
      activeOutputId: s.activeOutput.id,
      activeOutputKind: _mapKind(s.activeOutput.kind),
      availableOutputs: s.availableOutputs
          .map(
            (d) => core_audio.AudioRouteDevice(
              id: d.id,
              label: d.label,
              kind: _mapKind(d.kind),
              isInput: false,
            ),
          )
          .toList(),
      activeInputId: s.activeInput?.id ?? 'default',
      availableInputs: s.availableInputs
          .map(
            (d) => core_audio.AudioRouteDevice(
              id: d.id,
              label: d.label,
              kind: core_audio.AudioRouteKind.systemDevice,
              isInput: true,
            ),
          )
          .toList(),
    );
  }

  @override
  Future<void> refreshDevices() => _controller.refreshDevices();

  @override
  Future<void> selectOutput(String deviceId, {core_audio.AudioRouteKind? kind}) async {
    final target = _controller.value.availableOutputs.cast<AudioDeviceEntry?>().firstWhere(
          (d) => d?.id == deviceId,
          orElse: () => null,
        );
    if (target != null) {
      await _controller.selectOutput(target);
      return;
    }
    if (kind != null) {
      await _controller.selectOutputByKind(_reverseKind(kind));
    }
  }

  @override
  Future<void> selectInput(String deviceId) async {
    final target = _controller.value.availableInputs.cast<AudioDeviceEntry?>().firstWhere(
          (d) => d?.id == deviceId,
          orElse: () => null,
        );
    if (target != null) {
      await _controller.selectInput(target);
    }
  }

  @override
  Future<void> dispose() async {
    _controller.removeListener(_syncState);
    _state.dispose();
  }

  static core_audio.AudioRouteKind _mapKind(AudioOutputKind kind) {
    switch (kind) {
      case AudioOutputKind.speaker:
        return core_audio.AudioRouteKind.speaker;
      case AudioOutputKind.earpiece:
        return core_audio.AudioRouteKind.earpiece;
      case AudioOutputKind.bluetooth:
        return core_audio.AudioRouteKind.bluetooth;
      case AudioOutputKind.wired:
        return core_audio.AudioRouteKind.wiredHeadset;
      case AudioOutputKind.other:
        return core_audio.AudioRouteKind.systemDevice;
    }
  }

  static AudioOutputKind _reverseKind(core_audio.AudioRouteKind kind) {
    switch (kind) {
      case core_audio.AudioRouteKind.speaker:
        return AudioOutputKind.speaker;
      case core_audio.AudioRouteKind.earpiece:
        return AudioOutputKind.earpiece;
      case core_audio.AudioRouteKind.bluetooth:
        return AudioOutputKind.bluetooth;
      case core_audio.AudioRouteKind.wiredHeadset:
        return AudioOutputKind.wired;
      case core_audio.AudioRouteKind.systemDevice:
        return AudioOutputKind.other;
    }
  }
}
