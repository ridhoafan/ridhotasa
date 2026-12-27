/// Platform-agnostic audio routing abstraction bridged with `app/lib/platform/`.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

enum AudioRouteKind {
  speaker,
  earpiece,
  bluetooth,
  wiredHeadset,
  systemDevice,
}

class AudioRouteDevice {
  const AudioRouteDevice({
    required this.id,
    required this.label,
    required this.kind,
    required this.isInput,
  });

  final String id;
  final String label;
  final AudioRouteKind kind;
  final bool isInput;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioRouteDevice &&
          id == other.id &&
          label == other.label &&
          kind == other.kind &&
          isInput == other.isInput;

  @override
  int get hashCode => Object.hash(id, label, kind, isInput);
}

class AudioRouteState {
  const AudioRouteState({
    this.activeOutputId = 'speaker',
    this.activeOutputKind = AudioRouteKind.speaker,
    this.availableOutputs = const <AudioRouteDevice>[],
    this.activeInputId = 'default',
    this.availableInputs = const <AudioRouteDevice>[],
  });

  final String activeOutputId;
  final AudioRouteKind activeOutputKind;
  final List<AudioRouteDevice> availableOutputs;
  final String activeInputId;
  final List<AudioRouteDevice> availableInputs;

  AudioRouteState copyWith({
    String? activeOutputId,
    AudioRouteKind? activeOutputKind,
    List<AudioRouteDevice>? availableOutputs,
    String? activeInputId,
    List<AudioRouteDevice>? availableInputs,
  }) {
    return AudioRouteState(
      activeOutputId: activeOutputId ?? this.activeOutputId,
      activeOutputKind: activeOutputKind ?? this.activeOutputKind,
      availableOutputs: availableOutputs ?? this.availableOutputs,
      activeInputId: activeInputId ?? this.activeInputId,
      availableInputs: availableInputs ?? this.availableInputs,
    );
  }
}

/// Port implemented by `flutter-native` on Android (Kotlin `AudioManager`
/// `setCommunicationDevice` / Bluetooth SCO) or by [WebRtcAudioRoutePort]
/// on Windows desktop.
abstract class AudioRoutePort {
  ValueListenable<AudioRouteState> get state;

  Future<void> refreshDevices();
  Future<void> selectOutput(String deviceId, {AudioRouteKind? kind});
  Future<void> selectInput(String deviceId);
  Future<void> dispose();
}

/// Default cross-platform implementation using `flutter_webrtc` helpers.
/// On Android, `main.dart` can inject `flutter-native`'s native Kotlin bridge
/// for deterministic API 31+ Bluetooth/Speaker/Earpiece routing.
class WebRtcAudioRoutePort implements AudioRoutePort {
  WebRtcAudioRoutePort();

  final ValueNotifier<AudioRouteState> _state = ValueNotifier<AudioRouteState>(
    const AudioRouteState(
      activeOutputId: 'speaker',
      activeOutputKind: AudioRouteKind.speaker,
      availableOutputs: <AudioRouteDevice>[
        AudioRouteDevice(
          id: 'speaker',
          label: 'Speaker',
          kind: AudioRouteKind.speaker,
          isInput: false,
        ),
        AudioRouteDevice(
          id: 'earpiece',
          label: 'Earpiece',
          kind: AudioRouteKind.earpiece,
          isInput: false,
        ),
      ],
    ),
  );

  @override
  ValueListenable<AudioRouteState> get state => _state;

  @override
  Future<void> refreshDevices() async {
    try {
      final devices = await navigator.mediaDevices.enumerateDevices();
      final outputs = <AudioRouteDevice>[];
      final inputs = <AudioRouteDevice>[];

      for (final d in devices) {
        if (d.kind == 'audiooutput') {
          outputs.add(
            AudioRouteDevice(
              id: d.deviceId,
              label: d.label.isNotEmpty ? d.label : 'Output (${d.deviceId})',
              kind: _inferKind(d.label),
              isInput: false,
            ),
          );
        } else if (d.kind == 'audioinput') {
          inputs.add(
            AudioRouteDevice(
              id: d.deviceId,
              label: d.label.isNotEmpty ? d.label : 'Mikrofon (${d.deviceId})',
              kind: AudioRouteKind.systemDevice,
              isInput: true,
            ),
          );
        }
      }

      if (!kIsWeb && Platform.isAndroid && outputs.isEmpty) {
        outputs.addAll(const [
          AudioRouteDevice(
            id: 'speaker',
            label: 'Speaker',
            kind: AudioRouteKind.speaker,
            isInput: false,
          ),
          AudioRouteDevice(
            id: 'earpiece',
            label: 'Earpiece',
            kind: AudioRouteKind.earpiece,
            isInput: false,
          ),
        ]);
      }

      _state.value = _state.value.copyWith(
        availableOutputs: outputs.isNotEmpty ? outputs : _state.value.availableOutputs,
        availableInputs: inputs,
        activeOutputId: outputs.isNotEmpty &&
                !outputs.any((o) => o.id == _state.value.activeOutputId)
            ? outputs.first.id
            : _state.value.activeOutputId,
        activeInputId: inputs.isNotEmpty &&
                !inputs.any((i) => i.id == _state.value.activeInputId)
            ? inputs.first.id
            : _state.value.activeInputId,
      );
    } catch (_) {
      // Preserve existing devices if enumeration is unavailable in test env.
    }
  }

  @override
  Future<void> selectOutput(String deviceId, {AudioRouteKind? kind}) async {
    final resolvedKind = kind ??
        _state.value.availableOutputs
            .where((d) => d.id == deviceId)
            .map((d) => d.kind)
            .firstOrNull ??
        AudioRouteKind.systemDevice;

    try {
      if (!kIsWeb && Platform.isAndroid) {
        await Helper.setSpeakerphoneOn(resolvedKind == AudioRouteKind.speaker);
      } else {
        await Helper.selectAudioOutput(deviceId);
      }
    } catch (_) {
      // Ignore if platform audio route call is unsupported in unit test env.
    }

    _state.value = _state.value.copyWith(
      activeOutputId: deviceId,
      activeOutputKind: resolvedKind,
    );
  }

  @override
  Future<void> selectInput(String deviceId) async {
    try {
      await Helper.selectAudioInput(deviceId);
    } catch (_) {}
    _state.value = _state.value.copyWith(activeInputId: deviceId);
  }

  @override
  Future<void> dispose() async {
    _state.dispose();
  }

  static AudioRouteKind _inferKind(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('bluetooth') ||
        lower.contains('airpods') ||
        lower.contains('buds') ||
        lower.contains('bt')) {
      return AudioRouteKind.bluetooth;
    }
    if (lower.contains('headset') || lower.contains('headphone') || lower.contains('wired')) {
      return AudioRouteKind.wiredHeadset;
    }
    if (lower.contains('earpiece') || lower.contains('receiver')) {
      return AudioRouteKind.earpiece;
    }
    if (lower.contains('speaker')) {
      return AudioRouteKind.speaker;
    }
    return AudioRouteKind.systemDevice;
  }
}
