import 'dart:async';

import 'package:flutter/foundation.dart';

import 'native_channel.dart';

/// Bridges Android System Picture-in-Picture (miniplayer on Home button during
/// active video calls) to Flutter UI. Gracefully no-ops on Windows/Web/tests.
class PipBridge {
  PipBridge() {
    _sub = NativeChannel.eventStream().listen((event) {
      if (event['event'] == 'pip_mode_changed') {
        final inPip = event['in_pip'] as bool? ?? false;
        isInPipMode.value = inPip;
      }
    });
  }

  final ValueNotifier<bool> isInPipMode = ValueNotifier<bool>(false);
  StreamSubscription<Map<String, dynamic>>? _sub;

  /// Enables or disables automatic PiP entry when the user presses Home during
  /// an active video call on Android (API 26+ `onUserLeaveHint` & API 31+ auto-enter).
  Future<void> setVideoCallActive(bool active) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await NativeChannel.invoke<bool>('setVideoCallPipEnabled', {'enabled': active}, false);
  }

  /// Manually requests Android Picture-in-Picture miniplayer mode.
  Future<bool> enterPip() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    final ok = await NativeChannel.invoke<bool>('enterPipMode', null, false);
    return ok ?? false;
  }

  /// Moves the Android task to background without destroying the Activity or active call.
  Future<void> moveToBackground() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await NativeChannel.invoke<bool>('moveToBackground', null, false);
  }

  void dispose() {
    _sub?.cancel();
    isInPipMode.dispose();
  }
}
