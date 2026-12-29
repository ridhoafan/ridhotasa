/// Persistent session storage for ridhotasa (keeps 2-person auth seamless).
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Default production server URL (overridable via `--dart-define=DEFAULT_SERVER_URL=...`).
const String kDefaultServerUrl = String.fromEnvironment(
  'DEFAULT_SERVER_URL',
  defaultValue: 'https://ridhotasa.afandev.web.id',
);

class StoredSession {
  const StoredSession({
    required this.serverUrl,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.deviceId,
    required this.user,
    required this.partner,
  });

  final String serverUrl;
  final String accessToken;
  final String refreshToken;
  final int expiresAt;
  final String deviceId;
  final UserProfile user;
  final UserProfile partner;

  StoredSession copyWith({
    String? serverUrl,
    String? accessToken,
    String? refreshToken,
    int? expiresAt,
    String? deviceId,
    UserProfile? user,
    UserProfile? partner,
  }) {
    return StoredSession(
      serverUrl: serverUrl ?? this.serverUrl,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      deviceId: deviceId ?? this.deviceId,
      user: user ?? this.user,
      partner: partner ?? this.partner,
    );
  }
}

class SessionStore {
  SessionStore({SharedPreferences? prefs}) : _prefs = prefs;

  static const _kServerUrl = 'ridhotasa.server_url';
  static const _kAccessToken = 'ridhotasa.access_token';
  static const _kRefreshToken = 'ridhotasa.refresh_token';
  static const _kExpiresAt = 'ridhotasa.expires_at';
  static const _kDeviceId = 'ridhotasa.device_id';
  static const _kUserJson = 'ridhotasa.user_json';
  static const _kPartnerJson = 'ridhotasa.partner_json';
  static const _kTechInspectorEnabled = 'ridhotasa.tech_inspector_enabled';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<String> loadServerUrl({String fallback = kDefaultServerUrl}) async {
    final prefs = await _ensurePrefs();
    return prefs.getString(_kServerUrl) ?? fallback;
  }

  Future<void> saveServerUrl(String url) async {
    final prefs = await _ensurePrefs();
    await prefs.setString(_kServerUrl, url.trim());
  }

  Future<StoredSession?> loadSession() async {
    final prefs = await _ensurePrefs();
    final accessToken = prefs.getString(_kAccessToken);
    final refreshToken = prefs.getString(_kRefreshToken);
    final deviceId = prefs.getString(_kDeviceId);
    final userRaw = prefs.getString(_kUserJson);
    final partnerRaw = prefs.getString(_kPartnerJson);
    if (accessToken == null ||
        refreshToken == null ||
        deviceId == null ||
        userRaw == null ||
        partnerRaw == null) {
      return null;
    }
    try {
      return StoredSession(
        serverUrl: prefs.getString(_kServerUrl) ?? kDefaultServerUrl,
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresAt: prefs.getInt(_kExpiresAt) ?? 0,
        deviceId: deviceId,
        user: UserProfile.fromJson(jsonDecode(userRaw) as Map<String, dynamic>),
        partner:
            UserProfile.fromJson(jsonDecode(partnerRaw) as Map<String, dynamic>),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(StoredSession session) async {
    final prefs = await _ensurePrefs();
    await Future.wait([
      prefs.setString(_kServerUrl, session.serverUrl),
      prefs.setString(_kAccessToken, session.accessToken),
      prefs.setString(_kRefreshToken, session.refreshToken),
      prefs.setInt(_kExpiresAt, session.expiresAt),
      prefs.setString(_kDeviceId, session.deviceId),
      prefs.setString(_kUserJson, jsonEncode(session.user.toJson())),
      prefs.setString(_kPartnerJson, jsonEncode(session.partner.toJson())),
    ]);
  }

  Future<void> clearSession() async {
    final prefs = await _ensurePrefs();
    await Future.wait([
      prefs.remove(_kAccessToken),
      prefs.remove(_kRefreshToken),
      prefs.remove(_kExpiresAt),
      prefs.remove(_kDeviceId),
      prefs.remove(_kUserJson),
      prefs.remove(_kPartnerJson),
    ]);
  }

  Future<bool> isTechInspectorUnlocked() async {
    final prefs = await _ensurePrefs();
    return prefs.getBool(_kTechInspectorEnabled) ?? false;
  }

  Future<void> setTechInspectorUnlocked(bool enabled) async {
    final prefs = await _ensurePrefs();
    await prefs.setBool(_kTechInspectorEnabled, enabled);
  }
}
