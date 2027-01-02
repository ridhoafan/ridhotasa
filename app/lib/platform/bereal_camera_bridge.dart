import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'native_channel.dart';

@immutable
class BeRealCaptureResult {
  const BeRealCaptureResult({
    required this.primaryPath,
    required this.secondaryPath,
    this.swapped = false,
  });

  final String primaryPath;
  final String secondaryPath;
  final bool swapped;
}

/// Native Android CameraX 1.4.1 Dual-Camera (BeReal) bridge.
///
/// Launches [BeRealCameraActivity] which uses `ConcurrentCamera` when supported
/// by hardware (Back + Front live previews simultaneously) and falls back
/// seamlessly to ~350ms fast sequential dual capture if concurrent camera is busy.
class BeRealCameraBridge {
  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<BeRealCaptureResult?> captureDualPhoto() async {
    if (!isSupported) return null;

    final camStatus = await Permission.camera.request();
    if (!camStatus.isGranted) return null;

    try {
      final raw = await NativeChannel.invoke<Map<dynamic, dynamic>>('openBeRealCamera');
      if (raw == null) return null;
      final primary = raw['primary_path'] as String? ?? '';
      final secondary = raw['secondary_path'] as String? ?? '';
      if (primary.isEmpty) return null;
      return BeRealCaptureResult(
        primaryPath: primary,
        secondaryPath: secondary,
        swapped: raw['swapped'] as bool? ?? false,
      );
    } catch (e) {
      debugPrint('[BeRealCameraBridge] captureDualPhoto failed: $e');
      return null;
    }
  }
}
