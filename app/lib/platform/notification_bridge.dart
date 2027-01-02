import 'dart:async';

import 'package:flutter/foundation.dart';

import 'native_channel.dart';
import 'sound_fx_service.dart';
import 'windows_desktop_bridge.dart';

/// Unified Audible System Notification Bridge across Android (3 `IMPORTANCE_HIGH`
/// v2 channels with bundled custom tones + `RealtimeKeepAliveService`) and
/// Windows Desktop (`local_notifier` toasts + audible `SoundFxService`).
class NotificationBridge {
  NotificationBridge(this._soundFx, this._windowsDesktop) {
    _eventSub = NativeChannel.eventStream().listen((event) {
      final kind = event['event'] as String?;
      if (kind == 'notif_action_open_chat') {
        final channelId = event['channel_id'] as String? ?? 'obrolan';
        _openChatController.add(channelId);
      } else if (kind == 'widget_action_open_memories') {
        _openMemoriesController.add(null);
      } else if (kind == 'widget_action_open_locket') {
        _openLocketController.add(null);
      } else if (kind == 'notif_action_open_bereal') {
        _openBeRealController.add(null);
      }
    });
  }

  final SoundFxService _soundFx;
  final WindowsDesktopBridge _windowsDesktop;
  StreamSubscription<Map<String, dynamic>>? _eventSub;
  final StreamController<String> _openChatController = StreamController<String>.broadcast();
  final StreamController<void> _openMemoriesController = StreamController<void>.broadcast();
  final StreamController<void> _openLocketController = StreamController<void>.broadcast();
  final StreamController<void> _openBeRealController = StreamController<void>.broadcast();

  Stream<String> get onOpenChatRequested => _openChatController.stream;
  Stream<void> get onOpenMemoriesRequested => _openMemoriesController.stream;
  Stream<void> get onOpenLocketRequested => _openLocketController.stream;
  Stream<void> get onOpenBeRealRequested => _openBeRealController.stream;

  String _chatSoundPreset = 'pop'; // pop | chime | bell | silent
  String _ringtonePreset = 'cozy'; // cozy | piano | system
  bool _vibrationEnabled = true;
  bool _keepAliveEnabled = true;

  String get chatSoundPreset => _chatSoundPreset;
  String get ringtonePreset => _ringtonePreset;
  bool get vibrationEnabled => _vibrationEnabled;
  bool get keepAliveEnabled => _keepAliveEnabled;

  Future<void> configure({
    String? chatSoundPreset,
    String? ringtonePreset,
    bool? vibrationEnabled,
    bool? quietHoursEnabled,
    int? quietStartHour,
    int? quietEndHour,
    bool? keepAliveEnabled,
  }) async {
    if (chatSoundPreset != null) {
      _chatSoundPreset = chatSoundPreset;
      _soundFx.setChatSoundPreset(chatSoundPreset);
    }
    if (ringtonePreset != null) {
      _ringtonePreset = ringtonePreset;
      _soundFx.setRingtonePreset(ringtonePreset);
    }
    if (vibrationEnabled != null) {
      _vibrationEnabled = vibrationEnabled;
    }
    if (quietHoursEnabled != null) {
      _soundFx.setQuietHours(
        enabled: quietHoursEnabled,
        startHour: quietStartHour ?? 23,
        endHour: quietEndHour ?? 6,
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await NativeChannel.invoke<void>('configureNotifications', {
        'chat_sound_preset': _chatSoundPreset,
        'ringtone_preset': _ringtonePreset,
        'vibration_enabled': _vibrationEnabled,
      });
    }
    if (keepAliveEnabled != null) {
      await setKeepAliveEnabled(keepAliveEnabled);
    }
  }

  /// Starts or stops Android's lightweight `RealtimeKeepAliveService`
  /// (`FOREGROUND_SERVICE_REMOTE_MESSAGING`) so chat/call/Kangen notifications
  /// arrive with full sound & heads-up banners even without Firebase FCM.
  Future<void> setKeepAliveEnabled(bool enabled) async {
    _keepAliveEnabled = enabled;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await NativeChannel.invoke<bool>('setRealtimeKeepAliveEnabled', {
      'enabled': enabled,
    }, false);
  }

  /// Posts a real audible system notification for incoming chat messages when
  /// the app is backgrounded/unfocused (or viewing another channel).
  Future<void> showChatNotification({
    required String channelId,
    required String channelName,
    required String senderName,
    required String body,
    bool isAppForeground = false,
    VoidCallback? onDesktopClick,
  }) async {
    if (_soundFx.isInQuietHours()) return;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (isAppForeground) return;
      await NativeChannel.invoke<void>('showChatNotification', {
        'channel_id': channelId,
        'channel_name': channelName,
        'sender_name': senderName,
        'body': body,
        'sound_preset': _chatSoundPreset,
        'vibrate': _vibrationEnabled,
      });
      return;
    }

    if (_windowsDesktop.isSupported && !_windowsDesktop.isWindowFocused) {
      await _soundFx.playMsgPop();
      await _windowsDesktop.showDesktopToast(
        title: '$senderName · #$channelName',
        body: body,
        onClick: onDesktopClick,
      );
    }
  }

  Future<void> showKangenNotification({
    required String senderName,
    required String message,
    bool isAppForeground = false,
    VoidCallback? onDesktopClick,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (!isAppForeground) {
        await NativeChannel.invoke<void>('showKangenNotification', {
          'sender_name': senderName,
          'message': message,
          'vibrate': _vibrationEnabled,
        });
      }
      return;
    }

    if (_windowsDesktop.isSupported && !_windowsDesktop.isWindowFocused) {
      await _soundFx.playKangen();
      await _windowsDesktop.showDesktopToast(
        title: '$senderName mengirim kangen',
        body: message,
        onClick: onDesktopClick,
      );
    }
  }

  Future<void> showLocketNotification({
    required String senderName,
    required String caption,
    String? localThumbPath,
    bool isAppForeground = false,
    VoidCallback? onDesktopClick,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (!isAppForeground) {
        await NativeChannel.invoke<void>('showLocketNotification', {
          'sender_name': senderName,
          'caption': caption,
          'thumb_path': localThumbPath ?? '',
          'vibrate': _vibrationEnabled,
        });
      }
      return;
    }

    if (_windowsDesktop.isSupported && !_windowsDesktop.isWindowFocused) {
      await _soundFx.playKangen();
      await _windowsDesktop.showDesktopToast(
        title: 'Foto Locket baru dari $senderName',
        body: caption.isNotEmpty ? caption : 'Lihat foto terbarunya sekarang',
        onClick: onDesktopClick,
      );
    }
  }

  Future<void> showIncomingCallNotification({
    required String callId,
    required String partnerName,
    String mode = 'voice',
    VoidCallback? onDesktopClick,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await NativeChannel.invoke<void>('showIncomingCallNotification', {
        'call_id': callId,
        'partner_name': partnerName,
        'mode': mode,
        'ringtone_preset': _ringtonePreset,
      });
      return;
    }

    if (_windowsDesktop.isSupported && !_windowsDesktop.isWindowFocused) {
      await _windowsDesktop.showDesktopToast(
        title: '$partnerName memanggil...',
        body: mode == 'video'
            ? 'Klik untuk angkat video call di Ruang Berdua'
            : 'Klik untuk gabung Ruang Berdua',
        onClick: onDesktopClick,
      );
    }
  }

  Future<void> dismissIncomingCallNotification() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await NativeChannel.invoke<void>('dismissIncomingCallNotification');
    }
  }

  Future<void> showBeRealPromptNotification({
    required String senderName,
    String message = 'Waktunya BeReal berdua! Foto sekarang yuk',
    bool isAppForeground = false,
    VoidCallback? onDesktopClick,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (!isAppForeground) {
        await NativeChannel.invoke<void>('showBeRealPromptNotification', {
          'sender_name': senderName,
          'message': message,
          'vibrate': _vibrationEnabled,
        });
      }
      return;
    }

    if (_windowsDesktop.isSupported && !_windowsDesktop.isWindowFocused) {
      await _soundFx.playKangen();
      await _windowsDesktop.showDesktopToast(
        title: '$senderName ngajak BeReal!',
        body: message,
        onClick: onDesktopClick,
      );
    }
  }

  Future<void> clearChatNotifications(String channelId) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await NativeChannel.invoke<void>('clearChatNotifications', {
        'channel_id': channelId,
      });
    }
  }

  void dispose() {
    _eventSub?.cancel();
    _openChatController.close();
    _openMemoriesController.close();
    _openLocketController.close();
    _openBeRealController.close();
  }
}
