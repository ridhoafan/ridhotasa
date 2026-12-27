/// Platform service ports bridged by `app/lib/platform/` (`flutter-native`).
library;

/// Manages Android 14/15 (SDK 35) `mediaProjection` Foreground Service strictly
/// AFTER user grants capture consent via `Helper.requestCapturePermission()`.
abstract class ScreenShareServicePort {
  Future<void> startForegroundService();
  Future<void> stopForegroundService();
}

/// Manages Android `phoneCall|microphone` Foreground Service + WakeLock/WifiLock
/// during Ruang Berdua voice & 8-hour sleep calls.
abstract class CallForegroundServicePort {
  Future<void> startCallService({
    required String partnerName,
    required bool isSleepMode,
  });
  Future<void> updateCallService({
    required String partnerName,
    required bool muted,
    required bool isSleepMode,
  });
  Future<void> stopCallService();
}

/// Safe no-op defaults used on Windows desktop and in unit tests.
class NoopScreenShareServicePort implements ScreenShareServicePort {
  const NoopScreenShareServicePort();

  @override
  Future<void> startForegroundService() async {}

  @override
  Future<void> stopForegroundService() async {}
}

class NoopCallForegroundServicePort implements CallForegroundServicePort {
  const NoopCallForegroundServicePort();

  @override
  Future<void> startCallService({
    required String partnerName,
    required bool isSleepMode,
  }) async {}

  @override
  Future<void> updateCallService({
    required String partnerName,
    required bool muted,
    required bool isSleepMode,
  }) async {}

  @override
  Future<void> stopCallService() async {}
}
