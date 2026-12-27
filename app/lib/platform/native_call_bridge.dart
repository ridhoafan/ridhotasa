import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'native_channel.dart';

enum NativeCallEventType {
  muteToggle,
  hangup,
  acceptCall,
  declineCall,
  openRoom,
}

@immutable
class NativeCallEvent {
  const NativeCallEvent({
    required this.type,
    this.callId,
    this.mode,
  });

  final NativeCallEventType type;
  final String? callId;
  final String? mode;
}

@immutable
class AndroidSurvivalStatus {
  const AndroidSurvivalStatus({
    required this.notificationsGranted,
    required this.batteryOptimizationIgnored,
    required this.fullScreenIntentAllowed,
    required this.canInstallPackages,
  });

  const AndroidSurvivalStatus.allGranted()
      : notificationsGranted = true,
        batteryOptimizationIgnored = true,
        fullScreenIntentAllowed = true,
        canInstallPackages = true;

  final bool notificationsGranted;
  final bool batteryOptimizationIgnored;
  final bool fullScreenIntentAllowed;
  final bool canInstallPackages;

  bool get needsOnboarding =>
      !notificationsGranted || !batteryOptimizationIgnored || !fullScreenIntentAllowed;
}

/// Typed bridge to Android's `CallForegroundService`, `CallStyle` notifications,
/// wake locks, and Android 14/15 survival permissions.
class NativeCallBridge {
  NativeCallBridge() {
    _sub = NativeChannel.eventStream().listen(_handleNativeEvent);
  }

  final StreamController<NativeCallEvent> _eventsController =
      StreamController<NativeCallEvent>.broadcast();
  StreamSubscription<Map<String, dynamic>>? _sub;

  Stream<NativeCallEvent> get events => _eventsController.stream;

  void _handleNativeEvent(Map<String, dynamic> event) {
    final kind = event['event'] as String?;
    switch (kind) {
      case 'call_action_mute':
        _eventsController.add(const NativeCallEvent(type: NativeCallEventType.muteToggle));
      case 'call_action_hangup':
        _eventsController.add(const NativeCallEvent(type: NativeCallEventType.hangup));
      case 'call_action_accept':
        _eventsController.add(
          NativeCallEvent(
            type: NativeCallEventType.acceptCall,
            callId: event['call_id'] as String?,
            mode: event['mode'] as String?,
          ),
        );
      case 'call_action_decline':
        _eventsController.add(
          NativeCallEvent(
            type: NativeCallEventType.declineCall,
            callId: event['call_id'] as String?,
          ),
        );
      case 'call_action_open_room':
        _eventsController.add(const NativeCallEvent(type: NativeCallEventType.openRoom));
    }
  }

  /// Ensures runtime microphone & notification permissions are granted before
  /// starting Android 14/15 `microphone|phoneCall` Foreground Service.
  Future<bool> ensureVoiceCallPermissions({bool includeCamera = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    final requests = <Permission>[
      Permission.microphone,
      Permission.notification,
      Permission.bluetoothConnect,
      if (includeCamera) Permission.camera,
    ];
    final results = await requests.request();
    return results[Permission.microphone]?.isGranted ?? false;
  }

  Future<bool> startOngoingCallService({
    required String partnerName,
    bool isMuted = false,
    bool sleepMode = false,
  }) async {
    final ok = await NativeChannel.invoke<bool>('startCallForegroundService', {
      'partner_name': partnerName,
      'is_muted': isMuted,
      'sleep_mode': sleepMode,
    }, true);
    return ok ?? false;
  }

  Future<void> updateOngoingCallService({
    required String partnerName,
    required bool isMuted,
    required bool sleepMode,
  }) async {
    await NativeChannel.invoke<void>('updateCallForegroundService', {
      'partner_name': partnerName,
      'is_muted': isMuted,
      'sleep_mode': sleepMode,
    });
  }

  Future<void> stopOngoingCallService() async {
    await NativeChannel.invoke<void>('stopCallForegroundService');
  }

  Future<void> showIncomingCallNotification({
    required String callId,
    required String partnerName,
    String mode = 'voice',
  }) async {
    await NativeChannel.invoke<void>('showIncomingCallNotification', {
      'call_id': callId,
      'partner_name': partnerName,
      'mode': mode,
    });
  }

  Future<void> dismissIncomingCallNotification() async {
    await NativeChannel.invoke<void>('dismissIncomingCallNotification');
  }

  Future<void> setSleepWakeLock(bool enabled) async {
    await NativeChannel.invoke<void>('setSleepWakeLock', {'enabled': enabled});
  }

  Future<AndroidSurvivalStatus> getAndroidSurvivalStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const AndroidSurvivalStatus.allGranted();
    }
    final raw = await NativeChannel.invoke<Map<dynamic, dynamic>>('getAndroidSurvivalStatus');
    if (raw == null) {
      return const AndroidSurvivalStatus.allGranted();
    }
    return AndroidSurvivalStatus(
      notificationsGranted: raw['notifications_granted'] as bool? ?? false,
      batteryOptimizationIgnored: raw['battery_optimization_ignored'] as bool? ?? false,
      fullScreenIntentAllowed: raw['full_screen_intent_allowed'] as bool? ?? true,
      canInstallPackages: raw['can_install_packages'] as bool? ?? false,
    );
  }

  Future<bool> requestNotificationPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    final status = await Permission.notification.request();
    return status.isGranted;
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    await NativeChannel.invoke<void>('requestIgnoreBatteryOptimizations');
  }

  Future<void> openFullScreenIntentSettings() async {
    await NativeChannel.invoke<void>('openFullScreenIntentSettings');
  }

  Future<void> openUnknownAppSourcesSettings() async {
    await NativeChannel.invoke<void>('openUnknownAppSourcesSettings');
  }

  /// Reads and clears any pending launch action (e.g., user tapped Accept on a
  /// lockscreen FCM CallStyle notification or tapped a deep link).
  Future<Map<String, dynamic>?> consumeInitialLaunchIntent() async {
    final raw = await NativeChannel.invoke<Map<dynamic, dynamic>>('consumeInitialLaunchIntent');
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw);
  }

  void dispose() {
    _sub?.cancel();
    _eventsController.close();
  }
}
