/// User, authentication, and device models aligned with `contracts/openapi.yaml`.
library;

class ApiError implements Exception {
  const ApiError({
    required this.code,
    required this.message,
    this.statusCode,
  });

  final String code;
  final String message;
  final int? statusCode;

  factory ApiError.fromJson(Map<String, dynamic> json, {int? statusCode}) {
    return ApiError(
      code: (json['code'] as String?) ?? 'unknown_error',
      message: (json['message'] as String?) ?? 'Terjadi kesalahan',
      statusCode: statusCode,
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
      };

  @override
  String toString() => 'ApiError($code, status=$statusCode): $message';
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
    this.avatarUrl,
    required this.statusPreset,
    required this.statusText,
    required this.isOnline,
    required this.lastSeenAt,
    this.moodEmoji = '',
    this.moodLabel = '',
    this.moodNote = '',
    this.moodUpdatedAt = 0,
    this.statusExpiresAt,
  });

  final int id;
  final String username;
  final String displayName;
  final String role;
  final String? avatarUrl;
  final String statusPreset;
  final String statusText;
  final bool isOnline;
  final int lastSeenAt;
  final String moodEmoji;
  final String moodLabel;
  final String moodNote;
  final int moodUpdatedAt;
  final int? statusExpiresAt;

  bool get isAdmin => role == 'admin' || id == 1;
  bool get isPoliteRtcPeer => id == 2;
  int get userSlot => id == 2 ? 1 : 0;
  bool get hasMood => moodEmoji.isNotEmpty || moodLabel.isNotEmpty;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] as num).toInt(),
      username: (json['username'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'partner',
      avatarUrl: json['avatar_url'] as String?,
      statusPreset: (json['status_preset'] as String?) ?? 'offline',
      statusText: (json['status_text'] as String?) ?? '',
      isOnline: (json['is_online'] as bool?) ?? false,
      lastSeenAt: (json['last_seen_at'] as num?)?.toInt() ?? 0,
      moodEmoji: (json['mood_emoji'] as String?) ?? '',
      moodLabel: (json['mood_label'] as String?) ?? '',
      moodNote: (json['mood_note'] as String?) ?? '',
      moodUpdatedAt: (json['mood_updated_at'] as num?)?.toInt() ?? 0,
      statusExpiresAt: (json['status_expires_at'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'role': role,
        'avatar_url': avatarUrl,
        'status_preset': statusPreset,
        'status_text': statusText,
        'is_online': isOnline,
        'last_seen_at': lastSeenAt,
        if (moodEmoji.isNotEmpty) 'mood_emoji': moodEmoji,
        if (moodLabel.isNotEmpty) 'mood_label': moodLabel,
        if (moodNote.isNotEmpty) 'mood_note': moodNote,
        if (moodUpdatedAt > 0) 'mood_updated_at': moodUpdatedAt,
        if (statusExpiresAt != null) 'status_expires_at': statusExpiresAt,
      };

  UserProfile copyWith({
    int? id,
    String? username,
    String? displayName,
    String? role,
    Object? avatarUrl = _sentinel,
    String? statusPreset,
    String? statusText,
    bool? isOnline,
    int? lastSeenAt,
    String? moodEmoji,
    String? moodLabel,
    String? moodNote,
    int? moodUpdatedAt,
    Object? statusExpiresAt = _sentinel,
  }) {
    return UserProfile(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      avatarUrl: identical(avatarUrl, _sentinel)
          ? this.avatarUrl
          : avatarUrl as String?,
      statusPreset: statusPreset ?? this.statusPreset,
      statusText: statusText ?? this.statusText,
      isOnline: isOnline ?? this.isOnline,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      moodEmoji: moodEmoji ?? this.moodEmoji,
      moodLabel: moodLabel ?? this.moodLabel,
      moodNote: moodNote ?? this.moodNote,
      moodUpdatedAt: moodUpdatedAt ?? this.moodUpdatedAt,
      statusExpiresAt: identical(statusExpiresAt, _sentinel)
          ? this.statusExpiresAt
          : statusExpiresAt as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfile &&
          id == other.id &&
          username == other.username &&
          displayName == other.displayName &&
          role == other.role &&
          avatarUrl == other.avatarUrl &&
          statusPreset == other.statusPreset &&
          statusText == other.statusText &&
          isOnline == other.isOnline &&
          lastSeenAt == other.lastSeenAt &&
          moodEmoji == other.moodEmoji &&
          moodLabel == other.moodLabel &&
          moodNote == other.moodNote &&
          moodUpdatedAt == other.moodUpdatedAt &&
          statusExpiresAt == other.statusExpiresAt;

  @override
  int get hashCode => Object.hash(
        id,
        username,
        displayName,
        role,
        avatarUrl,
        statusPreset,
        statusText,
        isOnline,
        lastSeenAt,
        moodEmoji,
        moodLabel,
        moodNote,
        moodUpdatedAt,
        statusExpiresAt,
      );
}

class UserSlotCard {
  const UserSlotCard({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.role,
  });

  final int id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? role;

  factory UserSlotCard.fromJson(Map<String, dynamic> json) {
    return UserSlotCard(
      id: (json['id'] as num).toInt(),
      username: (json['username'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
      role: json['role'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        if (role != null) 'role': role,
      };
}

class AuthLoginRequest {
  const AuthLoginRequest({
    required this.username,
    required this.password,
    required this.deviceName,
    required this.platform,
    this.appVersion,
  });

  final String username;
  final String password;
  final String deviceName;
  final String platform;
  final String? appVersion;

  Map<String, dynamic> toJson() => {
        'username': username,
        'password': password,
        'device_name': deviceName,
        'platform': platform,
        if (appVersion != null) 'app_version': appVersion,
      };
}

class AuthPairRequest {
  const AuthPairRequest({
    required this.code,
    required this.deviceName,
    required this.platform,
    this.appVersion,
  });

  final String code;
  final String deviceName;
  final String platform;
  final String? appVersion;

  Map<String, dynamic> toJson() => {
        'code': code,
        'device_name': deviceName,
        'platform': platform,
        if (appVersion != null) 'app_version': appVersion,
      };
}

class AuthLoginResponse {
  const AuthLoginResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.deviceId,
    required this.user,
    required this.partner,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresAt;
  final String deviceId;
  final UserProfile user;
  final UserProfile partner;

  factory AuthLoginResponse.fromJson(Map<String, dynamic> json) {
    return AuthLoginResponse(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      expiresAt: (json['expires_at'] as num).toInt(),
      deviceId: json['device_id'] as String,
      user: UserProfile.fromJson(json['user'] as Map<String, dynamic>),
      partner: UserProfile.fromJson(json['partner'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_at': expiresAt,
        'device_id': deviceId,
        'user': user.toJson(),
        'partner': partner.toJson(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthLoginResponse &&
          accessToken == other.accessToken &&
          refreshToken == other.refreshToken &&
          expiresAt == other.expiresAt &&
          deviceId == other.deviceId &&
          user == other.user &&
          partner == other.partner;

  @override
  int get hashCode =>
      Object.hash(accessToken, refreshToken, expiresAt, deviceId, user, partner);
}

class PairingCodeResponse {
  const PairingCodeResponse({
    required this.code,
    required this.expiresAt,
    this.qrPayload,
  });

  final String code;
  final int expiresAt;
  final String? qrPayload;

  factory PairingCodeResponse.fromJson(Map<String, dynamic> json) {
    return PairingCodeResponse(
      code: json['code'] as String,
      expiresAt: (json['expires_at'] as num).toInt(),
      qrPayload: json['qr_payload'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'expires_at': expiresAt,
        if (qrPayload != null) 'qr_payload': qrPayload,
      };
}

class DeviceSession {
  const DeviceSession({
    required this.id,
    required this.userId,
    required this.deviceName,
    required this.platform,
    this.appVersion,
    required this.lastActiveAt,
    required this.createdAt,
  });

  final String id;
  final int userId;
  final String deviceName;
  final String platform;
  final String? appVersion;
  final int lastActiveAt;
  final int createdAt;

  factory DeviceSession.fromJson(Map<String, dynamic> json) {
    return DeviceSession(
      id: json['id'] as String,
      userId: (json['user_id'] as num).toInt(),
      deviceName: (json['device_name'] as String?) ?? '',
      platform: (json['platform'] as String?) ?? 'other',
      appVersion: json['app_version'] as String?,
      lastActiveAt: (json['last_active_at'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'device_name': deviceName,
        'platform': platform,
        if (appVersion != null) 'app_version': appVersion,
        'last_active_at': lastActiveAt,
        'created_at': createdAt,
      };
}

const Object _sentinel = Object();
