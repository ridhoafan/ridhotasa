import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Windows Desktop native polish: System Tray, Close-to-Tray behavior, and
/// native Windows Toast notifications. Gracefully no-ops on Android/Web/tests.
class WindowsDesktopBridge with WindowListener, TrayListener {
  bool _initialized = false;
  bool _closeToTrayEnabled = true;
  bool _inActiveCall = false;
  bool _isMuted = false;
  bool _isWindowFocused = true;

  VoidCallback? onToggleMute;
  VoidCallback? onOpenApp;
  Future<void> Function()? onQuitRequested;

  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get closeToTrayEnabled => _closeToTrayEnabled;
  bool get isWindowFocused => _isWindowFocused;

  Future<void> initialize({
    String windowTitle = 'ridhotasa',
    Size minimumSize = const Size(960, 620),
    Size initialSize = const Size(1240, 780),
  }) async {
    if (!isSupported || _initialized) return;
    _initialized = true;

    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      await windowManager.setPreventClose(_closeToTrayEnabled);

      final options = WindowOptions(
        size: initialSize,
        minimumSize: minimumSize,
        center: true,
        title: windowTitle,
        titleBarStyle: TitleBarStyle.normal,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (e) {
      debugPrint('[WindowsDesktopBridge] windowManager init skipped: $e');
    }

    try {
      await localNotifier.setup(appName: windowTitle);
    } catch (e) {
      debugPrint('[WindowsDesktopBridge] localNotifier init skipped: $e');
    }

    try {
      trayManager.addListener(this);
      await _setupTrayIconAndMenu();
    } catch (e) {
      debugPrint('[WindowsDesktopBridge] trayManager init skipped: $e');
    }
  }

  Future<void> setCloseToTray(bool enabled) async {
    _closeToTrayEnabled = enabled;
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(enabled || _inActiveCall);
    } catch (_) {}
  }

  Future<void> setInActiveCall(bool active) async {
    _inActiveCall = active;
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(_closeToTrayEnabled || _inActiveCall);
    } catch (_) {}
  }

  Future<void> updateTrayState({required bool isMuted}) async {
    _isMuted = isMuted;
    if (!isSupported || !_initialized) return;
    await _rebuildTrayMenu();
  }

  Future<void> bringToFront() async {
    if (!isSupported || !_initialized) return;
    try {
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }

  Future<void> showDesktopToast({
    required String title,
    required String body,
    VoidCallback? onClick,
  }) async {
    if (!isSupported || !_initialized) return;
    try {
      final notification = LocalNotification(title: title, body: body);
      notification.onClick = () {
        unawaited(bringToFront());
        onClick?.call();
      };
      await notification.show();
    } catch (e) {
      debugPrint('[WindowsDesktopBridge] toast skipped: $e');
    }
  }

  Future<void> prepareForExit() async {
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
    } catch (_) {}
  }

  Future<void> _setupTrayIconAndMenu() async {
    // Use bundled runner icon relative to exe or fallback gracefully.
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir\\data\\flutter_assets\\assets\\app_icon.ico',
      'windows\\runner\\resources\\app_icon.ico',
    ];
    for (final iconPath in candidates) {
      if (File(iconPath).existsSync()) {
        await trayManager.setIcon(iconPath);
        break;
      }
    }
    await trayManager.setToolTip('ridhotasa — Ruang teduh berdua');
    await _rebuildTrayMenu();
  }

  Future<void> _rebuildTrayMenu() async {
    final menu = Menu(
      items: <MenuItem>[
        MenuItem(key: 'open', label: 'Buka ridhotasa'),
        MenuItem(
          key: 'mute',
          label: _isMuted ? 'Nyalakan Mic' : 'Matikan Mic',
        ),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Keluar ridhotasa'),
      ],
    );
    await trayManager.setContextMenu(menu);
  }

  @override
  void onWindowClose() async {
    if (_closeToTrayEnabled || _inActiveCall) {
      _isWindowFocused = false;
      await windowManager.hide();
      return;
    }
    await _performQuit();
  }

  @override
  void onWindowFocus() {
    _isWindowFocused = true;
  }

  @override
  void onWindowBlur() {
    _isWindowFocused = false;
  }

  @override
  void onWindowMinimize() {
    _isWindowFocused = false;
  }

  @override
  void onWindowRestore() {
    _isWindowFocused = true;
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(bringToFront());
    onOpenApp?.call();
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(bringToFront());
        onOpenApp?.call();
      case 'mute':
        onToggleMute?.call();
      case 'quit':
        unawaited(_performQuit());
    }
  }

  Future<void> _performQuit() async {
    await onQuitRequested?.call();
    await prepareForExit();
    await windowManager.destroy();
  }

  void dispose() {
    if (!isSupported || !_initialized) return;
    windowManager.removeListener(this);
    trayManager.removeListener(this);
  }
}
