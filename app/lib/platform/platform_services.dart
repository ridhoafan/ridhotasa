import 'app_updater.dart';
import 'audio_route_controller.dart';
import 'ldr_home_widget_bridge.dart';
import 'native_call_bridge.dart';
import 'push_doorbell_service.dart';
import 'rtc_platform_adapters.dart';
import 'screen_share_service_bridge.dart';
import 'windows_desktop_bridge.dart';

export 'app_updater.dart';
export 'audio_route_controller.dart';
export 'ldr_home_widget_bridge.dart';
export 'native_call_bridge.dart';
export 'native_channel.dart';
export 'push_doorbell_service.dart';
export 'rtc_platform_adapters.dart';
export 'screen_share_service_bridge.dart';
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
  })  : callBridge = callBridge ?? NativeCallBridge(),
        screenShareBridge = screenShareBridge ?? ScreenShareServiceBridge(),
        audioRoutes = audioRoutes ?? AudioRouteController(),
        pushDoorbell = pushDoorbell ?? PushDoorbellService(),
        homeWidget = homeWidget ?? LdrHomeWidgetBridge(),
        updater = updater ?? AppUpdater(),
        windowsDesktop = windowsDesktop ?? WindowsDesktopBridge() {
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
  }

  void dispose() {
    audioRoutePort.dispose();
    callBridge.dispose();
    screenShareBridge.dispose();
    audioRoutes.dispose();
    pushDoorbell.dispose();
    updater.dispose();
    windowsDesktop.dispose();
  }
}
