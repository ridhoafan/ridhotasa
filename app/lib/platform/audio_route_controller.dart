import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as webrtc;

import 'native_channel.dart';

enum AudioOutputKind {
  speaker,
  earpiece,
  bluetooth,
  wired,
  other,
}

@immutable
class AudioDeviceEntry {
  const AudioDeviceEntry({
    required this.id,
    required this.label,
    required this.kind,
    this.isInput = false,
  });

  final String id;
  final String label;
  final AudioOutputKind kind;
  final bool isInput;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioDeviceEntry &&
          id == other.id &&
          label == other.label &&
          kind == other.kind &&
          isInput == other.isInput;

  @override
  int get hashCode => Object.hash(id, label, kind, isInput);
}

@immutable
class AudioRouteState {
  const AudioRouteState({
    required this.activeOutput,
    required this.availableOutputs,
    this.activeInput,
    this.availableInputs = const <AudioDeviceEntry>[],
  });

  static const AudioRouteState initial = AudioRouteState(
    activeOutput: AudioDeviceEntry(
      id: 'speaker',
      label: 'Speaker',
      kind: AudioOutputKind.speaker,
    ),
    availableOutputs: <AudioDeviceEntry>[
      AudioDeviceEntry(id: 'speaker', label: 'Speaker', kind: AudioOutputKind.speaker),
      AudioDeviceEntry(id: 'earpiece', label: 'Earpiece', kind: AudioOutputKind.earpiece),
    ],
  );

  final AudioDeviceEntry activeOutput;
  final List<AudioDeviceEntry> availableOutputs;
  final AudioDeviceEntry? activeInput;
  final List<AudioDeviceEntry> availableInputs;

  AudioRouteState copyWith({
    AudioDeviceEntry? activeOutput,
    List<AudioDeviceEntry>? availableOutputs,
    AudioDeviceEntry? activeInput,
    List<AudioDeviceEntry>? availableInputs,
  }) {
    return AudioRouteState(
      activeOutput: activeOutput ?? this.activeOutput,
      availableOutputs: availableOutputs ?? this.availableOutputs,
      activeInput: activeInput ?? this.activeInput,
      availableInputs: availableInputs ?? this.availableInputs,
    );
  }
}

/// Platform-agnostic Audio Route Controller bridged with `flutter-rtc`:
/// - Android: native Kotlin `AudioManager` / `AudioDeviceInfo` (`setCommunicationDevice` API 31+ / SCO fallback)
/// - Windows: `flutter_webrtc` WASAPI device enumeration & selection.
class AudioRouteController extends ValueNotifier<AudioRouteState> {
  AudioRouteController() : super(AudioRouteState.initial) {
    _sub = NativeChannel.eventStream().listen((event) {
      if (event['event'] == 'audio_route_changed') {
        unawaited(refreshDevices());
      }
    });
  }

  StreamSubscription<Map<String, dynamic>>? _sub;

  Future<void> setCommunicationMode(bool enabled) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await NativeChannel.invoke<void>('setAudioCommunicationMode', {'enabled': enabled});
      if (enabled) {
        await refreshDevices();
      }
    }
  }

  Future<void> refreshDevices() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _refreshAndroidDevices();
    } else if (defaultTargetPlatform == TargetPlatform.windows) {
      await _refreshWindowsDevices();
    }
  }

  Future<void> _refreshAndroidDevices() async {
    final raw = await NativeChannel.invoke<Map<dynamic, dynamic>>('listAudioRoutes');
    if (raw == null) return;

    final rawList = (raw['devices'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<dynamic, dynamic>>()
        .toList();
    final activeId = raw['active_id'] as String? ?? 'speaker';

    final outputs = rawList.map((item) {
      final kind = _parseKind(item['kind'] as String? ?? 'other');
      return AudioDeviceEntry(
        id: item['id'] as String? ?? kind.name,
        label: item['label'] as String? ?? _defaultLabel(kind),
        kind: kind,
      );
    }).toList();

    if (outputs.isEmpty) return;
    final active = outputs.firstWhere(
      (d) => d.id == activeId,
      orElse: () => outputs.first,
    );
    value = value.copyWith(activeOutput: active, availableOutputs: outputs);
  }

  Future<void> _refreshWindowsDevices() async {
    try {
      final outputs = await webrtc.Helper.enumerateDevices('audiooutput');
      final inputs = await webrtc.Helper.enumerateDevices('audioinput');

      final mappedOutputs = outputs
          .map(
            (d) => AudioDeviceEntry(
              id: d.deviceId,
              label: d.label.isNotEmpty ? d.label : 'Audio Output',
              kind: _inferKindFromLabel(d.label),
            ),
          )
          .toList();
      final mappedInputs = inputs
          .map(
            (d) => AudioDeviceEntry(
              id: d.deviceId,
              label: d.label.isNotEmpty ? d.label : 'Microphone',
              kind: AudioOutputKind.other,
              isInput: true,
            ),
          )
          .toList();

      final currentOut = mappedOutputs.isEmpty
          ? value.activeOutput
          : mappedOutputs.firstWhere(
              (d) => d.id == value.activeOutput.id,
              orElse: () => mappedOutputs.first,
            );
      final currentIn = mappedInputs.isEmpty
          ? value.activeInput
          : mappedInputs.firstWhere(
              (d) => d.id == value.activeInput?.id,
              orElse: () => mappedInputs.first,
            );

      value = AudioRouteState(
        activeOutput: currentOut,
        availableOutputs: mappedOutputs.isEmpty ? value.availableOutputs : mappedOutputs,
        activeInput: currentIn,
        availableInputs: mappedInputs,
      );
    } catch (_) {
      // Safe no-op in headless/test environments.
    }
  }

  Future<bool> selectOutput(AudioDeviceEntry device) async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      final ok = await NativeChannel.invoke<bool>('selectAudioOutput', {
        'id': device.id,
        'kind': device.kind.name,
      }, false);
      if (ok == true) {
        value = value.copyWith(activeOutput: device);
        return true;
      }
      return false;
    }

    if (defaultTargetPlatform == TargetPlatform.windows) {
      try {
        await webrtc.Helper.selectAudioOutput(device.id);
        value = value.copyWith(activeOutput: device);
        return true;
      } catch (_) {
        return false;
      }
    }
    value = value.copyWith(activeOutput: device);
    return true;
  }

  Future<bool> selectOutputByKind(AudioOutputKind kind) async {
    final target = value.availableOutputs.cast<AudioDeviceEntry?>().firstWhere(
          (d) => d?.kind == kind,
          orElse: () => null,
        );
    if (target == null) return false;
    return selectOutput(target);
  }

  Future<bool> selectInput(AudioDeviceEntry device) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      try {
        await webrtc.Helper.selectAudioInput(device.id);
        value = value.copyWith(activeInput: device);
        return true;
      } catch (_) {
        return false;
      }
    }
    value = value.copyWith(activeInput: device);
    return true;
  }

  static AudioOutputKind _parseKind(String raw) {
    switch (raw) {
      case 'speaker':
        return AudioOutputKind.speaker;
      case 'earpiece':
        return AudioOutputKind.earpiece;
      case 'bluetooth':
        return AudioOutputKind.bluetooth;
      case 'wired':
        return AudioOutputKind.wired;
      default:
        return AudioOutputKind.other;
    }
  }

  static AudioOutputKind _inferKindFromLabel(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('bluetooth') || lower.contains('airpods') || lower.contains('buds')) {
      return AudioOutputKind.bluetooth;
    }
    if (lower.contains('headphone') || lower.contains('headset') || lower.contains('usb')) {
      return AudioOutputKind.wired;
    }
    return AudioOutputKind.speaker;
  }

  static String _defaultLabel(AudioOutputKind kind) {
    switch (kind) {
      case AudioOutputKind.speaker:
        return 'Speaker';
      case AudioOutputKind.earpiece:
        return 'Earpiece';
      case AudioOutputKind.bluetooth:
        return 'Bluetooth';
      case AudioOutputKind.wired:
        return 'Headset';
      case AudioOutputKind.other:
        return 'Audio';
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
