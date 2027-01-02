import 'app_updater.dart';
import 'audio_route_controller.dart';
import 'bereal_camera_bridge.dart';
import 'ldr_home_widget_bridge.dart';
import 'native_call_bridge.dart';
import 'notification_bridge.dart';
import 'pip_bridge.dart';
import 'push_doorbell_service.dart';
import 'rtc_platform_adapters.dart';
import 'screen_share_service_bridge.dart';
import 'sound_fx_service.dart';
import 'voice_note_recorder.dart';
import 'windows_desktop_bridge.dart';

export 'app_updater.dart';
export 'audio_route_controller.dart';
export 'bereal_camera_bridge.dart';
export 'ldr_home_widget_bridge.dart';
export 'native_call_bridge.dart';
export 'native_channel.dart';
export 'notification_bridge.dart';
export 'pip_bridge.dart';
export 'push_doorbell_service.dart';
export 'rtc_platform_adapters.dart';
export 'screen_share_service_bridge.dart';
export 'sound_fx_service.dart';
export 'voice_note_recorder.dart';
export 'windows_desktop_bridge.dart';

/// Unified facade holding all native platform bridges for `ridhotasa`.
class PlatformServices {
  PlatformServices({
    NativeCallBridge? callBridge,
    ScreenShareServiceBridge? screenShareBridge,
    AudioRouteController? audioRoutes,
    PushDoorbellService? pushDoorbell,
    LdrHomeWidgetBridge? homeWidget,
    AppUpdater? updater,
    WindowsDesktopBridge? windowsDesktop,
    PipBridge? pip,
    SoundFxService? soundFx,
    NotificationBridge? notifications,
    VoiceNoteRecorder? voiceRecorder,
    BeRealCameraBridge? beRealCamera,
  })  : callBridge = callBridge ?? NativeCallBridge(),
        screenShareBridge = screenShareBridge ?? ScreenShareServiceBridge(),
        audioRoutes = audioRoutes ?? AudioRouteController(),
        pushDoorbell = pushDoorbell ?? PushDoorbellService(),
        homeWidget = homeWidget ?? LdrHomeWidgetBridge(),
        updater = updater ?? AppUpdater(),
        windowsDesktop = windowsDesktop ?? WindowsDesktopBridge(),
        pip = pip ?? PipBridge(),
        soundFx = soundFx ?? SoundFxService(),
        voiceRecorder = voiceRecorder ?? VoiceNoteRecorder(),
        beRealCamera = beRealCamera ?? BeRealCameraBridge() {
    this.notifications =
        notifications ?? NotificationBridge(this.soundFx, this.windowsDesktop);
    callServicePort = NativeCallForegroundServicePort(this.callBridge);
    screenShareServicePort = NativeScreenShareServicePort(this.screenShareBridge);
    audioRoutePort = NativeAudioRoutePort(this.audioRoutes);
  }

  final NativeCallBridge callBridge;
  final ScreenShareServiceBridge screenShareBridge;
  final AudioRouteController audioRoutes;
  final PushDoorbellService pushDoorbell;
  final LdrHomeWidgetBridge homeWidget;
  final AppUpdater updater;
  final WindowsDesktopBridge windowsDesktop;
  final PipBridge pip;
  final SoundFxService soundFx;
  final VoiceNoteRecorder voiceRecorder;
  final BeRealCameraBridge beRealCamera;
  late final NotificationBridge notifications;

  late final NativeCallForegroundServicePort callServicePort;
  late final NativeScreenShareServicePort screenShareServicePort;
  late final NativeAudioRoutePort audioRoutePort;

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await pushDoorbell.initialize();
    await windowsDesktop.initialize();
    await updater.cleanupStaleUpdates();
    // Auto-start lightweight remoteMessaging keep-alive on Android when FCM
    // isn't configured so chat/call/Kangen notifications still ring reliably.
    if (!pushDoorbell.isFcmEnabled) {
      await notifications.setKeepAliveEnabled(true);
    }
  }

  void dispose() {
    audioRoutePort.dispose();
    callBridge.dispose();
    screenShareBridge.dispose();
    audioRoutes.dispose();
    pushDoorbell.dispose();
    updater.dispose();
    windowsDesktop.dispose();
    pip.dispose();
    soundFx.dispose();
    notifications.dispose();
    voiceRecorder.dispose();
  }
}
