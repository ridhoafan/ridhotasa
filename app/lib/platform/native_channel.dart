import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Shared native channel identifiers between Flutter and Android Kotlin code.
class NativeChannel {
  NativeChannel._();

  static const MethodChannel method = MethodChannel('com.ridhotasa.ridhotasa/native');
  static const EventChannel events = EventChannel('com.ridhotasa.ridhotasa/native_events');

  static Stream<Map<String, dynamic>>? _broadcastEvents;

  /// Safe invoke helper that gracefully returns [fallback] on non-Android platforms
  /// or inside headless widget/unit tests where plugins are not registered.
  static Future<T?> invoke<T>(
    String name, [
    Map<String, dynamic>? arguments,
    T? fallback,
  ]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return fallback;
    }
    try {
      final result = await method.invokeMethod<T>(name, arguments);
      return result ?? fallback;
    } on MissingPluginException {
      return fallback;
    } on PlatformException {
      rethrow;
    }
  }

  /// Broadcast stream of structured events emitted from Android Kotlin services
  /// (call notification actions, audio route changes, MediaProjection OS stop).
  static Stream<Map<String, dynamic>> eventStream() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Stream<Map<String, dynamic>>.empty();
    }
    _broadcastEvents ??= events
        .receiveBroadcastStream()
        .where((dynamic event) => event is Map)
        .map((dynamic event) => Map<String, dynamic>.from(event as Map))
        .handleError((Object _) {})
        .asBroadcastStream();
    return _broadcastEvents!;
  }
}
