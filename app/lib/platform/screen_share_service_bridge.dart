import 'dart:async';

import 'package:flutter/foundation.dart';

import 'native_channel.dart';

/// Manages the dedicated Android 14/15 `mediaProjection` Foreground Service.
///
/// Strict Android 14/15 lifecycle contract (coordinated with `flutter-rtc`):
/// 1. Caller MUST invoke `Helper.requestCapturePermission()` first.
/// 2. Strictly AFTER user grants consent, call [startScreenShareService].
/// 3. Then invoke `navigator.mediaDevices.getDisplayMedia(...)`.
/// 4. On stop or [onSystemStopped], call [stopScreenShareService].
class ScreenShareServiceBridge {
  ScreenShareServiceBridge() {
    _sub = NativeChannel.eventStream().listen((event) {
      if (event['event'] == 'screen_share_stopped') {
        _isRunning.value = false;
        _systemStoppedController.add(null);
      }
    });
  }

  final ValueNotifier<bool> _isRunning = ValueNotifier<bool>(false);
  final StreamController<void> _systemStoppedController = StreamController<void>.broadcast();
  StreamSubscription<Map<String, dynamic>>? _sub;

  ValueListenable<bool> get isRunning => _isRunning;
  Stream<void> get onSystemStopped => _systemStoppedController.stream;

  Future<bool> startScreenShareService({
    String title = 'Lagi berbagi layar di ridhotasa',
    String text = 'Ketuk untuk kembali ke Nobar',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _isRunning.value = true;
      return true;
    }
    final started = await NativeChannel.invoke<bool>('startScreenShareService', {
      'title': title,
      'text': text,
    }, true);
    _isRunning.value = started ?? false;
    return _isRunning.value;
  }

  Future<void> stopScreenShareService() async {
    _isRunning.value = false;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    await NativeChannel.invoke<void>('stopScreenShareService');
  }

  void dispose() {
    _sub?.cancel();
    _systemStoppedController.close();
    _isRunning.dispose();
  }
}
