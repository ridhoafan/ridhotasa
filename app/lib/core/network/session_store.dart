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

/// User appearance, wallpaper, sound, notification, and widget preferences (v1.2.0).
class AppearancePreferences {
  const AppearancePreferences({
    this.baseTheme = 'senja',
    this.accentPaletteId = 'senja_apricot',
    this.bubbleStyle = 'whatsapp',
    this.wallpaperMode = 'doodles',
    this.wallpaperPhotoPath,
    this.wallpaperDim = 0.45,
    this.textScale = 1.0,
    this.widgetStyle = 'full_photo',
    this.chatSoundPreset = 'chime',
    this.ringtonePreset = 'cozy',
    this.vibrationEnabled = true,
    this.quietHoursEnabled = false,
    this.quietStartHour = 23,
    this.quietEndHour = 6,
    this.keepAliveEnabled = true,
  });

  /// `senja` | `pagi` | `lampu_mati`
  final String baseTheme;

  /// `senja_apricot` | `sakura_rose` | `matcha_sage` | `lavender_dusk` | `ocean_twilight` | `caramel_honey`
  final String accentPaletteId;

  /// `whatsapp` | `discord`
  final String bubbleStyle;

  /// `solid` | `doodles` | `stars` | `hearts` | `photo`
  final String wallpaperMode;

  final String? wallpaperPhotoPath;

  /// Overlay scrim opacity `0.15..0.85` keeping chat text legible.
  final double wallpaperDim;

  /// `0.9` | `1.0` | `1.15`
  final double textScale;

  /// `full_photo` | `cozy_split` | `minimal`
  final String widgetStyle;

  /// `chime` | `pop` | `bell` | `system` | `silent`
  final String chatSoundPreset;

  /// `cozy` | `piano` | `system`
  final String ringtonePreset;

  final bool vibrationEnabled;
  final bool quietHoursEnabled;
  final int quietStartHour;
  final int quietEndHour;
  final bool keepAliveEnabled;

  static const defaults = AppearancePreferences();

  bool get isWhatsAppStyle => bubbleStyle != 'discord';

  /// Returns true when [now] falls within configured Quiet Hours window.
  bool isInQuietHours([DateTime? now]) {
    if (!quietHoursEnabled) return false;
    final h = (now ?? DateTime.now()).hour;
    if (quietStartHour == quietEndHour) return true;
    if (quietStartHour < quietEndHour) {
      return h >= quietStartHour && h < quietEndHour;
    }
    // Overnight window, e.g. 23:00 -> 06:00.
    return h >= quietStartHour || h < quietEndHour;
  }

  factory AppearancePreferences.fromJson(Map<String, dynamic> json) {
    return AppearancePreferences(
      baseTheme: (json['base_theme'] as String?) ?? 'senja',
      accentPaletteId: (json['accent_palette_id'] as String?) ?? 'senja_apricot',
      bubbleStyle: (json['bubble_style'] as String?) ?? 'whatsapp',
      wallpaperMode: (json['wallpaper_mode'] as String?) ?? 'doodles',
      wallpaperPhotoPath: json['wallpaper_photo_path'] as String?,
      wallpaperDim:
          ((json['wallpaper_dim'] as num?)?.toDouble() ?? 0.45).clamp(0.15, 0.85),
      textScale:
          ((json['text_scale'] as num?)?.toDouble() ?? 1.0).clamp(0.85, 1.25),
      widgetStyle: (json['widget_style'] as String?) ?? 'full_photo',
      chatSoundPreset: (json['chat_sound_preset'] as String?) ?? 'chime',
      ringtonePreset: (json['ringtone_preset'] as String?) ?? 'cozy',
      vibrationEnabled: (json['vibration_enabled'] as bool?) ?? true,
      quietHoursEnabled: (json['quiet_hours_enabled'] as bool?) ?? false,
      quietStartHour:
          ((json['quiet_start_hour'] as num?)?.toInt() ?? 23).clamp(0, 23),
      quietEndHour:
          ((json['quiet_end_hour'] as num?)?.toInt() ?? 6).clamp(0, 23),
      keepAliveEnabled: (json['keep_alive_enabled'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'base_theme': baseTheme,
        'accent_palette_id': accentPaletteId,
        'bubble_style': bubbleStyle,
        'wallpaper_mode': wallpaperMode,
        if (wallpaperPhotoPath != null)
          'wallpaper_photo_path': wallpaperPhotoPath,
        'wallpaper_dim': wallpaperDim,
        'text_scale': textScale,
        'widget_style': widgetStyle,
        'chat_sound_preset': chatSoundPreset,
        'ringtone_preset': ringtonePreset,
        'vibration_enabled': vibrationEnabled,
        'quiet_hours_enabled': quietHoursEnabled,
        'quiet_start_hour': quietStartHour,
        'quiet_end_hour': quietEndHour,
        'keep_alive_enabled': keepAliveEnabled,
      };

  AppearancePreferences copyWith({
    String? baseTheme,
    String? accentPaletteId,
    String? bubbleStyle,
    String? wallpaperMode,
    Object? wallpaperPhotoPath = _prefUnset,
    double? wallpaperDim,
    double? textScale,
    String? widgetStyle,
    String? chatSoundPreset,
    String? ringtonePreset,
    bool? vibrationEnabled,
    bool? quietHoursEnabled,
    int? quietStartHour,
    int? quietEndHour,
    bool? keepAliveEnabled,
  }) {
    return AppearancePreferences(
      baseTheme: baseTheme ?? this.baseTheme,
      accentPaletteId: accentPaletteId ?? this.accentPaletteId,
      bubbleStyle: bubbleStyle ?? this.bubbleStyle,
      wallpaperMode: wallpaperMode ?? this.wallpaperMode,
      wallpaperPhotoPath: identical(wallpaperPhotoPath, _prefUnset)
          ? this.wallpaperPhotoPath
          : wallpaperPhotoPath as String?,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      textScale: textScale ?? this.textScale,
      widgetStyle: widgetStyle ?? this.widgetStyle,
      chatSoundPreset: chatSoundPreset ?? this.chatSoundPreset,
      ringtonePreset: ringtonePreset ?? this.ringtonePreset,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartHour: quietStartHour ?? this.quietStartHour,
      quietEndHour: quietEndHour ?? this.quietEndHour,
      keepAliveEnabled: keepAliveEnabled ?? this.keepAliveEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppearancePreferences &&
          baseTheme == other.baseTheme &&
          accentPaletteId == other.accentPaletteId &&
          bubbleStyle == other.bubbleStyle &&
          wallpaperMode == other.wallpaperMode &&
          wallpaperPhotoPath == other.wallpaperPhotoPath &&
          wallpaperDim == other.wallpaperDim &&
          textScale == other.textScale &&
          widgetStyle == other.widgetStyle &&
          chatSoundPreset == other.chatSoundPreset &&
          ringtonePreset == other.ringtonePreset &&
          vibrationEnabled == other.vibrationEnabled &&
          quietHoursEnabled == other.quietHoursEnabled &&
          quietStartHour == other.quietStartHour &&
          quietEndHour == other.quietEndHour &&
          keepAliveEnabled == other.keepAliveEnabled;

  @override
  int get hashCode => Object.hash(
        baseTheme,
        accentPaletteId,
        bubbleStyle,
        wallpaperMode,
        wallpaperPhotoPath,
        wallpaperDim,
        textScale,
        widgetStyle,
        chatSoundPreset,
        ringtonePreset,
        vibrationEnabled,
        quietHoursEnabled,
        quietStartHour,
        quietEndHour,
        keepAliveEnabled,
      );
}

const Object _prefUnset = Object();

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
  static const _kAppearancePrefs = 'ridhotasa.appearance_prefs_v120';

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

  Future<AppearancePreferences> loadAppearancePreferences() async {
    final prefs = await _ensurePrefs();
    final raw = prefs.getString(_kAppearancePrefs);
    if (raw == null || raw.isEmpty) {
      return AppearancePreferences.defaults;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppearancePreferences.fromJson(decoded);
      }
    } catch (_) {}
    return AppearancePreferences.defaults;
  }

  Future<void> saveAppearancePreferences(AppearancePreferences value) async {
    final prefs = await _ensurePrefs();
    await prefs.setString(_kAppearancePrefs, jsonEncode(value.toJson()));
  }
}
