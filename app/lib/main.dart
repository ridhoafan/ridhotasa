import 'dart:async';

import 'package:flutter/material.dart';

import 'core/sync/local_file_player_adapter.dart';
import 'platform/platform_services.dart';
import 'theme/app_theme.dart';
import 'ui/copy/app_copy.dart';
import 'ui/shell/adaptive_shell.dart';
import 'ui/state/app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    LocalFilePlayerAdapter.ensureMediaKitInitialized();
  } catch (_) {
    // Safe fallback in headless or unsupported test environments.
  }

  final platform = PlatformServices();
  await platform.initialize();

  final themeController = ThemeController(AppThemeMode.senja);
  final controller = AppController(
    themeController: themeController,
    platform: platform,
  );
  unawaited(controller.bootstrap());

  runApp(RidhotasaApp(controller: controller));
}

class RidhotasaApp extends StatefulWidget {
  const RidhotasaApp({super.key, this.controller});

  /// Optional injected [AppController] (e.g., `AppController.preview(...)` in tests).
  final AppController? controller;

  @override
  State<RidhotasaApp> createState() => _RidhotasaAppState();
}

class _RidhotasaAppState extends State<RidhotasaApp>
    with WidgetsBindingObserver {
  late final AppController _controller;
  late final bool _ownsController;
  late final Listenable _themeListenable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = AppController(
        themeController: ThemeController(AppThemeMode.senja),
        platform: PlatformServices(),
      );
      _ownsController = true;
      unawaited(_controller.bootstrap());
    }
    _themeListenable = Listenable.merge([
      _controller.themeController,
      _controller.themeController.accent,
      _controller.themeController.textScale,
    ]);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    _controller.setAppForeground(isForeground);
    if (isForeground && !_controller.previewMode) {
      unawaited(_controller.platform.updater.resumePendingAndroidInstall());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tc = _controller.themeController;
    return AnimatedBuilder(
      animation: _themeListenable,
      builder: (context, _) {
        final scale = tc.textScale.value;
        return MaterialApp(
          title: AppCopy.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(tc.value, accent: tc.accent.value),
          themeAnimationDuration: const Duration(milliseconds: 280),
          themeAnimationCurve: Curves.easeOutCubic,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: AdaptiveShell(controller: _controller),
        );
      },
    );
  }
}
