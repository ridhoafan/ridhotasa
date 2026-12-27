import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'native_channel.dart';

@immutable
class DoorbellMessage {
  const DoorbellMessage({
    required this.type,
    required this.data,
    this.callId,
    this.callerName,
    this.mode,
  });

  factory DoorbellMessage.fromData(Map<String, dynamic> data) {
    return DoorbellMessage(
      type: data['type']?.toString() ?? 'unknown',
      data: Map<String, dynamic>.unmodifiable(data),
      callId: data['call_id']?.toString(),
      callerName: data['caller_name']?.toString(),
      mode: data['mode']?.toString(),
    );
  }

  final String type;
  final Map<String, dynamic> data;
  final String? callId;
  final String? callerName;
  final String? mode;
}

abstract class PushDoorbellAdapter {
  bool get isEnabled;
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Stream<DoorbellMessage> get onMessage;
  void dispose();
}

/// Safe local-dev & Windows fallback when `google-services.json` is absent.
class NoopPushAdapter implements PushDoorbellAdapter {
  @override
  bool get isEnabled => false;

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();

  @override
  Stream<DoorbellMessage> get onMessage => const Stream<DoorbellMessage>.empty();

  @override
  void dispose() {}
}

class FcmPushAdapter implements PushDoorbellAdapter {
  FcmPushAdapter(this._messaging) {
    _fgSub = FirebaseMessaging.onMessage.listen((msg) {
      if (msg.data.isNotEmpty) {
        _controller.add(DoorbellMessage.fromData(msg.data));
      }
    });
    _openSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if (msg.data.isNotEmpty) {
        _controller.add(DoorbellMessage.fromData(msg.data));
      }
    });
  }

  final FirebaseMessaging _messaging;
  final StreamController<DoorbellMessage> _controller =
      StreamController<DoorbellMessage>.broadcast();
  StreamSubscription<RemoteMessage>? _fgSub;
  StreamSubscription<RemoteMessage>? _openSub;

  @override
  bool get isEnabled => true;

  @override
  Future<String?> getToken() async {
    try {
      return await _messaging.getToken();
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Stream<DoorbellMessage> get onMessage => _controller.stream;

  @override
  void dispose() {
    _fgSub?.cancel();
    _openSub?.cancel();
    _controller.close();
  }
}

/// Coordinates Android FCM Doze wake-up with guaranteed zero-crash fallback when
/// `google-services.json` is not present in local development builds.
class PushDoorbellService {
  PushDoorbellAdapter _adapter = NoopPushAdapter();
  bool _initialized = false;

  bool get isFcmEnabled => _adapter.isEnabled;
  Stream<String> get onTokenRefresh => _adapter.onTokenRefresh;
  Stream<DoorbellMessage> get onMessage => _adapter.onMessage;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _adapter = NoopPushAdapter();
      return;
    }

    final configured = await NativeChannel.invoke<bool>('isFcmConfigured', null, false) ?? false;
    if (!configured) {
      debugPrint('[PushDoorbellService] google-services.json absent — using NoopPushAdapter.');
      _adapter = NoopPushAdapter();
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.setAutoInitEnabled(true);
      _adapter = FcmPushAdapter(messaging);
    } catch (e) {
      debugPrint('[PushDoorbellService] Firebase init skipped ($e) — falling back to Noop.');
      _adapter = NoopPushAdapter();
    }
  }

  Future<String?> getDeviceToken() => _adapter.getToken();

  void dispose() {
    _adapter.dispose();
  }
}
