/// Typed REST API client aligned with `contracts/openapi.yaml`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';

typedef TokenRefreshCallback = Future<AuthLoginResponse?> Function(
  String refreshToken,
);

class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.onTokensRefreshed,
    this.onSessionExpired,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _http = httpClient ?? http.Client();

  String _baseUrl;
  final http.Client _http;
  String? _accessToken;
  String? _refreshToken;
  Future<bool>? _inFlightRefresh;

  final void Function(AuthLoginResponse refreshed)? onTokensRefreshed;
  final void Function()? onSessionExpired;

  String get baseUrl => _baseUrl;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;

  void updateBaseUrl(String baseUrl) {
    _baseUrl = _normalizeBaseUrl(baseUrl);
  }

  void setTokens({String? accessToken, String? refreshToken}) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  void clearTokens() {
    _accessToken = null;
    _refreshToken = null;
  }

  /// Resolves relative server URLs (e.g. `/api/media/123`) against [baseUrl].
  String resolveUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final cleanPath = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    return '$_baseUrl$cleanPath';
  }

  Map<String, String> authHeaders() {
    if (_accessToken == null || _accessToken!.isEmpty) {
      return const {};
    }
    return {'Authorization': 'Bearer $_accessToken'};
  }

  // ---------------------------------------------------------------------------
  // System & Auth
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getHealth() async {
    final data = await _requestJson('GET', '/api/health', auth: false);
    return data is Map<String, dynamic> ? data : const {};
  }

  Future<List<UserSlotCard>> getAuthSlots() async {
    final data = await _requestJson('GET', '/api/auth/slots', auth: false);
    final list = data is Map<String, dynamic>
        ? (data['slots'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => UserSlotCard.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<AuthLoginResponse> login(AuthLoginRequest request) async {
    final data = await _requestJson(
      'POST',
      '/api/auth/login',
      body: request.toJson(),
      auth: false,
    );
    final res = AuthLoginResponse.fromJson(data as Map<String, dynamic>);
    setTokens(accessToken: res.accessToken, refreshToken: res.refreshToken);
    return res;
  }

  Future<AuthLoginResponse> pair(AuthPairRequest request) async {
    final data = await _requestJson(
      'POST',
      '/api/auth/pair',
      body: request.toJson(),
      auth: false,
    );
    final res = AuthLoginResponse.fromJson(data as Map<String, dynamic>);
    setTokens(accessToken: res.accessToken, refreshToken: res.refreshToken);
    return res;
  }

  Future<PairingCodeResponse> generatePairingCode() async {
    final data = await _requestJson('POST', '/api/auth/pairing-code');
    return PairingCodeResponse.fromJson(data as Map<String, dynamic>);
  }

  Future<AuthLoginResponse> refreshSession(String refreshToken) async {
    final data = await _requestJson(
      'POST',
      '/api/auth/refresh',
      body: {'refresh_token': refreshToken},
      auth: false,
      allowAutoRefresh: false,
    );
    final res = AuthLoginResponse.fromJson(data as Map<String, dynamic>);
    setTokens(accessToken: res.accessToken, refreshToken: res.refreshToken);
    onTokensRefreshed?.call(res);
    return res;
  }

  Future<void> logout() async {
    try {
      await _requestJson('POST', '/api/auth/logout', expectEmpty: true);
    } finally {
      clearTokens();
    }
  }

  Future<String> createWsTicket() async {
    final data = await _requestJson('POST', '/api/auth/ws-ticket');
    final map = data as Map<String, dynamic>;
    return (map['ticket'] as String?) ?? '';
  }

  // ---------------------------------------------------------------------------
  // Devices & Profiles
  // ---------------------------------------------------------------------------

  Future<List<DeviceSession>> listDevices() async {
    final data = await _requestJson('GET', '/api/devices');
    final list = data is Map<String, dynamic>
        ? (data['devices'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => DeviceSession.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> registerFcmToken(String fcmToken) async {
    await _requestJson(
      'PUT',
      '/api/devices/fcm-token',
      body: {'fcm_token': fcmToken},
      expectEmpty: true,
    );
  }

  Future<void> revokeDevice(String deviceId) async {
    await _requestJson('DELETE', '/api/devices/$deviceId', expectEmpty: true);
  }

  Future<({UserProfile user, UserProfile partner})> getMe() async {
    final data = await _requestJson('GET', '/api/me') as Map<String, dynamic>;
    return (
      user: UserProfile.fromJson(data['user'] as Map<String, dynamic>),
      partner: UserProfile.fromJson(data['partner'] as Map<String, dynamic>),
    );
  }

  Future<UserProfile> updateProfile({
    String? displayName,
    String? avatarMediaId,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/me/profile',
      body: {
        if (displayName != null) 'display_name': displayName,
        if (avatarMediaId != null) 'avatar_media_id': avatarMediaId,
      },
    );
    return UserProfile.fromJson(data as Map<String, dynamic>);
  }

  /// Convenience alias for updating current user's display name and/or avatar.
  Future<UserProfile> updateMyProfile({
    String? displayName,
    String? avatarMediaId,
  }) =>
      updateProfile(
        displayName: displayName,
        avatarMediaId: avatarMediaId,
      );

  Future<UserProfile> updateStatus({
    required String statusPreset,
    required String statusText,
    int? expiresInMinutes,
  }) async {
    final data = await _requestJson(
      'PUT',
      '/api/me/status',
      body: {
        'status_preset': statusPreset,
        'status_text': statusText,
        if (expiresInMinutes != null) 'expires_in_minutes': expiresInMinutes,
      },
    );
    return UserProfile.fromJson(data as Map<String, dynamic>);
  }

  /// Alias for [updateStatus] with optional auto-expiry (`expiresInMinutes`).
  Future<UserProfile> updateMyStatus({
    required String statusPreset,
    required String statusText,
    int? expiresInMinutes,
  }) =>
      updateStatus(
        statusPreset: statusPreset,
        statusText: statusText,
        expiresInMinutes: expiresInMinutes,
      );

  /// Updates the current user's Daily Mood Check-In (`PUT /api/me/mood`).
  Future<UserProfile> updateMyMood({
    required String emoji,
    required String label,
    String note = '',
  }) async {
    final data = await _requestJson(
      'PUT',
      '/api/me/mood',
      body: {
        'mood_emoji': emoji,
        'mood_label': label,
        'mood_note': note,
      },
    );
    return UserProfile.fromJson(data as Map<String, dynamic>);
  }

  // ---------------------------------------------------------------------------
  // Channels & Messages
  // ---------------------------------------------------------------------------

  Future<List<Channel>> listChannels() async {
    final data = await _requestJson('GET', '/api/channels');
    if (data is Map<String, dynamic>) {
      return ChannelsListResponse.fromJson(data).channels;
    }
    if (data is List<dynamic>) {
      return data
          .map((e) => Channel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    }
    return const [];
  }

  Future<Channel> createChannel({
    required String name,
    String kind = 'chat',
    String icon = 'chat_bubble',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/channels',
      body: {'name': name, 'kind': kind, 'icon': icon},
    );
    return Channel.fromJson(data as Map<String, dynamic>);
  }

  Future<Channel> updateChannel(
    String channelId, {
    String? name,
    String? icon,
    String? topic,
    int? position,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/channels/$channelId',
      body: {
        if (name != null) 'name': name,
        if (icon != null) 'icon': icon,
        if (topic != null) 'topic': topic,
        if (position != null) 'position': position,
      },
    );
    return Channel.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteChannel(String channelId) async {
    await _requestJson('DELETE', '/api/channels/$channelId', expectEmpty: true);
  }

  Future<List<Message>> listMessages(
    String channelId, {
    int? beforeId,
    int limit = 50,
    String? query,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (beforeId != null) 'before_id': '$beforeId',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
    };
    final data = await _requestJson(
      'GET',
      '/api/channels/$channelId/messages',
      query: params,
    );
    final list = data is Map<String, dynamic>
        ? (data['messages'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => Message.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// Searches messages within [channelId] via `GET /api/channels/{id}/messages?q=`.
  Future<List<Message>> searchMessages(
    String channelId,
    String query, {
    int limit = 50,
  }) =>
      listMessages(channelId, query: query, limit: limit);

  /// Lists shared media messages in [channelId] (`image`, `voice`, `video`).
  Future<List<Message>> listChannelMedia(
    String channelId, {
    String? kind,
    int limit = 60,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (kind != null && kind.isNotEmpty) 'kind': kind,
    };
    final data = await _requestJson(
      'GET',
      '/api/channels/$channelId/media',
      query: params,
    );
    final list = data is Map<String, dynamic>
        ? (data['messages'] as List<dynamic>? ??
            data['media'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => Message.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<Message> sendMessage(
    String channelId, {
    required String body,
    String kind = 'text',
    String? mediaId,
    String? secondaryMediaId,
    int? replyToId,
    int? albumId,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/channels/$channelId/messages',
      body: {
        'body': body,
        'kind': kind,
        if (mediaId != null) 'media_id': mediaId,
        if (secondaryMediaId != null) 'secondary_media_id': secondaryMediaId,
        if (replyToId != null) 'reply_to_id': replyToId,
        if (albumId != null) 'album_id': albumId,
      },
    );
    return Message.fromJson(data as Map<String, dynamic>);
  }

  Future<Message> editMessage(int messageId, String body) async {
    final data = await _requestJson(
      'PATCH',
      '/api/messages/$messageId',
      body: {'body': body},
    );
    return Message.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteMessage(int messageId) async {
    await _requestJson('DELETE', '/api/messages/$messageId', expectEmpty: true);
  }

  Future<Message> togglePinMessage(int messageId, {bool? pinned}) async {
    final data = await _requestJson(
      'PUT',
      '/api/messages/$messageId/pin',
      body: {if (pinned != null) 'is_pinned': pinned},
    );
    return Message.fromJson(data as Map<String, dynamic>);
  }

  Future<List<ReactionSummary>> toggleReaction(
    int messageId,
    String emoji,
  ) async {
    final data = await _requestJson(
      'PUT',
      '/api/messages/$messageId/reactions',
      body: {'emoji': emoji},
    );
    final list = data is Map<String, dynamic>
        ? (data['reactions'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => ReactionSummary.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<MediaAttachment> uploadMedia(
    File file, {
    String? fileName,
    int? durationMs,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/media');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(authHeaders());
    if (durationMs != null && durationMs > 0) {
      request.fields['duration_ms'] = '$durationMs';
    }
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        file.path,
        filename: fileName,
      ),
    );
    final streamed = await _http.send(request);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && await _tryRefresh()) {
      return uploadMedia(file, fileName: fileName, durationMs: durationMs);
    }
    final decoded = _decodeResponse(response);
    return MediaAttachment.fromJson(decoded as Map<String, dynamic>);
  }

  /// Uploads a recorded `.m4a` voice note and sends it as a `kind: 'voice'` message.
  Future<Message> uploadVoiceNote({
    required String channelId,
    required String filePath,
    required int durationMs,
    String body = '',
    int? replyToId,
  }) async {
    final file = File(filePath);
    final media = await uploadMedia(file, durationMs: durationMs);
    return sendMessage(
      channelId,
      body: body,
      kind: 'voice',
      mediaId: media.id,
      replyToId: replyToId,
    );
  }

  // ---------------------------------------------------------------------------
  // Memory Albums & Permanent Memories (v1.1.0)
  // ---------------------------------------------------------------------------

  Future<List<MemoryAlbum>> listMemoryAlbums() async {
    final data = await _requestJson('GET', '/api/memories/albums');
    final list = data is Map<String, dynamic>
        ? (data['albums'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => MemoryAlbum.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<MemoryAlbum> createMemoryAlbum({
    required String title,
    String? coverMediaId,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/memories/albums',
      body: {
        'title': title,
        if (coverMediaId != null) 'cover_media_id': coverMediaId,
      },
    );
    return MemoryAlbum.fromJson(data as Map<String, dynamic>);
  }

  Future<MemoryAlbum> updateMemoryAlbum(
    int albumId, {
    String? title,
    String? coverMediaId,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/memories/albums/$albumId',
      body: {
        if (title != null) 'title': title,
        if (coverMediaId != null) 'cover_media_id': coverMediaId,
      },
    );
    return MemoryAlbum.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteMemoryAlbum(int albumId) async {
    await _requestJson(
      'DELETE',
      '/api/memories/albums/$albumId',
      expectEmpty: true,
    );
  }

  Future<List<Message>> listMemories({
    int? albumId,
    String sort = 'newest',
    int limit = 100,
  }) async {
    final query = <String, String>{
      'sort': sort,
      'limit': '$limit',
      if (albumId != null) 'album_id': '$albumId',
    };
    final data = await _requestJson('GET', '/api/memories', query: query);
    final list = data is Map<String, dynamic>
        ? (data['memories'] as List<dynamic>? ??
            data['messages'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => Message.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<Message> setMessageAlbum(int messageId, int? albumId) async {
    final data = await _requestJson(
      'PATCH',
      '/api/messages/$messageId/album',
      body: {'album_id': albumId},
    );
    return Message.fromJson(data as Map<String, dynamic>);
  }

  // ---------------------------------------------------------------------------
  // Watchlist, Checklist & LDR Locket / Widget
  // ---------------------------------------------------------------------------

  Future<List<WatchlistItem>> listWatchlist() async {
    final data = await _requestJson('GET', '/api/watchlist');
    final list = data is Map<String, dynamic>
        ? (data['items'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => WatchlistItem.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<WatchlistItem> addWatchlistItem({
    required String title,
    String sourceKind = 'youtube',
    String sourceUrl = '',
    String note = '',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/watchlist',
      body: {
        'title': title,
        'source_kind': sourceKind,
        'source_url': sourceUrl,
        'note': note,
      },
    );
    return WatchlistItem.fromJson(data as Map<String, dynamic>);
  }

  Future<WatchlistItem> updateWatchlistItem(
    int id, {
    String? title,
    String? status,
    int? rating,
    String? note,
    String? sourceUrl,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/watchlist/$id',
      body: {
        if (title != null) 'title': title,
        if (status != null) 'status': status,
        if (rating != null) 'rating': rating,
        if (note != null) 'note': note,
        if (sourceUrl != null) 'source_url': sourceUrl,
      },
    );
    return WatchlistItem.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteWatchlistItem(int id) async {
    await _requestJson('DELETE', '/api/watchlist/$id', expectEmpty: true);
  }

  Future<WidgetSnapshotResponse> getWidgetSnapshot() async {
    final data = await _requestJson('GET', '/api/ldr/widget-snapshot');
    return WidgetSnapshotResponse.fromJson(data as Map<String, dynamic>);
  }

  Future<WidgetSnapshotResponse> updateLdrMeta({
    String? anniversaryDate,
    int? nextMeetupAt,
    String? nextMeetupLabel,
    String? pinnedNote,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/ldr/meta',
      body: {
        if (anniversaryDate != null) 'anniversary_date': anniversaryDate,
        if (nextMeetupAt != null) 'next_meetup_at': nextMeetupAt,
        if (nextMeetupLabel != null) 'next_meetup_label': nextMeetupLabel,
        if (pinnedNote != null) 'pinned_note': pinnedNote,
      },
    );
    return WidgetSnapshotResponse.fromJson(data as Map<String, dynamic>);
  }

  Future<WidgetSnapshotResponse> sendLocketPhoto({
    required String mediaId,
    String? secondaryMediaId,
    String caption = '',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/ldr/locket',
      body: {
        'media_id': mediaId,
        if (secondaryMediaId != null && secondaryMediaId.isNotEmpty)
          'secondary_media_id': secondaryMediaId,
        'caption': caption,
      },
    );
    return WidgetSnapshotResponse.fromJson(data as Map<String, dynamic>);
  }

  /// Sends a rate-limited "Ajak BeReal!" prompt (`POST /api/ldr/bereal-prompt`).
  Future<BeRealPromptPayload> sendBeRealPrompt({
    String message = 'Waktunya BeReal! 📸',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/ldr/bereal-prompt',
      body: {'message': message},
    );
    return BeRealPromptPayload.fromJson(data as Map<String, dynamic>);
  }

  /// Sends a gentle Locket Streak nudge ("Colek buat Locket!") via `POST /api/ldr/streak-nudge`.
  Future<void> sendStreakNudge({String message = ''}) async {
    await _requestJson(
      'POST',
      '/api/ldr/streak-nudge',
      body: {'message': message},
    );
  }

  Future<List<LocketHistoryItem>> listLocketHistory({
    int limit = 50,
    int? beforeId,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (beforeId != null) 'before_id': '$beforeId',
    };
    final data = await _requestJson(
      'GET',
      '/api/ldr/locket/history',
      query: query,
    );
    final list = data is Map<String, dynamic>
        ? (data['history'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => LocketHistoryItem.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<NudgePayload> sendNudge({
    String kind = 'kangen',
    String message = 'Kangen nih~ ♡',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/ldr/nudge',
      body: {'kind': kind, 'message': message},
    );
    return NudgePayload.fromJson(data as Map<String, dynamic>);
  }

  Future<List<ChecklistItem>> listChecklist() async {
    final data = await _requestJson('GET', '/api/ldr/checklist');
    final list = data is Map<String, dynamic>
        ? (data['items'] as List<dynamic>? ?? const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => ChecklistItem.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<ChecklistItem> addChecklistItem(String title) async {
    final data = await _requestJson(
      'POST',
      '/api/ldr/checklist',
      body: {'title': title},
    );
    return ChecklistItem.fromJson(data as Map<String, dynamic>);
  }

  Future<ChecklistItem> updateChecklistItem(
    int id, {
    String? title,
    bool? isDone,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/ldr/checklist/$id',
      body: {
        if (title != null) 'title': title,
        if (isDone != null) 'is_done': isDone,
      },
    );
    return ChecklistItem.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteChecklistItem(int id) async {
    await _requestJson('DELETE', '/api/ldr/checklist/$id', expectEmpty: true);
  }

  // ---------------------------------------------------------------------------
  // Couple Milestones / Special Countdowns (v1.2.0)
  // ---------------------------------------------------------------------------

  Future<List<CoupleMilestone>> listMilestones() async {
    final data = await _requestJson('GET', '/api/ldr/milestones');
    final list = data is Map<String, dynamic>
        ? (data['milestones'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const [])
        : data is List<dynamic>
            ? data
            : const [];
    return list
        .map((e) => CoupleMilestone.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<CoupleMilestone> createMilestone({
    required String title,
    required String targetDate,
    String icon = 'heart',
    String kind = 'countdown',
    bool isPinnedWidget = false,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/ldr/milestones',
      body: {
        'title': title,
        'target_date': targetDate,
        'icon': icon,
        'kind': kind,
        'is_pinned_widget': isPinnedWidget,
      },
    );
    return CoupleMilestone.fromJson(data as Map<String, dynamic>);
  }

  Future<CoupleMilestone> updateMilestone(
    int id, {
    String? title,
    String? targetDate,
    String? icon,
    String? kind,
    bool? isPinnedWidget,
  }) async {
    final data = await _requestJson(
      'PATCH',
      '/api/ldr/milestones/$id',
      body: {
        if (title != null) 'title': title,
        if (targetDate != null) 'target_date': targetDate,
        if (icon != null) 'icon': icon,
        if (kind != null) 'kind': kind,
        if (isPinnedWidget != null) 'is_pinned_widget': isPinnedWidget,
      },
    );
    return CoupleMilestone.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteMilestone(int id) async {
    await _requestJson('DELETE', '/api/ldr/milestones/$id', expectEmpty: true);
  }

  // ---------------------------------------------------------------------------
  // RTC & In-App Auto-Updater
  // ---------------------------------------------------------------------------

  Future<RtcIceConfigResponse> getIceConfig() async {
    final data = await _requestJson('GET', '/api/rtc/ice-config');
    return RtcIceConfigResponse.fromJson(data as Map<String, dynamic>);
  }

  Future<ServerTelemetryStats> getServerTelemetry() async {
    final data = await _requestJson('GET', '/api/rtc/telemetry');
    return ServerTelemetryStats.fromJson(data as Map<String, dynamic>);
  }

  Future<ReleaseLatestResponse> getLatestRelease({
    required String platform,
    required int currentCode,
  }) async {
    final data = await _requestJson(
      'GET',
      '/api/releases/latest',
      query: {
        'platform': platform,
        'current_code': '$currentCode',
      },
    );
    return ReleaseLatestResponse.fromJson(data as Map<String, dynamic>);
  }

  void dispose() {
    _http.close();
  }

  // ---------------------------------------------------------------------------
  // Internal HTTP helpers
  // ---------------------------------------------------------------------------

  Future<dynamic> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool auth = true,
    bool expectEmpty = false,
    bool allowAutoRefresh = true,
  }) async {
    final uri = Uri.parse('$_baseUrl$path').replace(queryParameters: query);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (auth) ...authHeaders(),
    };

    Future<http.Response> execute() {
      final encoded = body != null ? jsonEncode(body) : null;
      return switch (method) {
        'GET' => _http.get(uri, headers: headers),
        'POST' => _http.post(uri, headers: headers, body: encoded),
        'PUT' => _http.put(uri, headers: headers, body: encoded),
        'PATCH' => _http.patch(uri, headers: headers, body: encoded),
        'DELETE' => _http.delete(uri, headers: headers, body: encoded),
        _ => throw ArgumentError('Unsupported HTTP method: $method'),
      };
    }

    var response = await execute().timeout(const Duration(seconds: 20));
    if (response.statusCode == 401 &&
        auth &&
        allowAutoRefresh &&
        await _tryRefresh()) {
      headers
        ..remove('Authorization')
        ..addAll(authHeaders());
      response = await execute().timeout(const Duration(seconds: 20));
    }

    if (expectEmpty &&
        response.statusCode >= 200 &&
        response.statusCode < 300) {
      return null;
    }
    return _decodeResponse(response);
  }

  Future<bool> _tryRefresh() async {
    final rt = _refreshToken;
    if (rt == null || rt.isEmpty) return false;
    if (_inFlightRefresh != null) return _inFlightRefresh!;
    final completer = Completer<bool>();
    _inFlightRefresh = completer.future;
    try {
      await refreshSession(rt);
      completer.complete(true);
      return true;
    } catch (_) {
      clearTokens();
      onSessionExpired?.call();
      completer.complete(false);
      return false;
    } finally {
      _inFlightRefresh = null;
    }
  }

  dynamic _decodeResponse(http.Response response) {
    final bodyStr = utf8.decode(response.bodyBytes);
    dynamic parsed;
    if (bodyStr.isNotEmpty) {
      try {
        parsed = jsonDecode(bodyStr);
      } catch (_) {
        parsed = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return parsed ?? const <String, dynamic>{};
    }

    if (parsed is Map<String, dynamic>) {
      throw ApiError.fromJson(parsed, statusCode: response.statusCode);
    }
    throw ApiError(
      code: 'http_${response.statusCode}',
      message: bodyStr.isNotEmpty
          ? bodyStr
          : 'Permintaan gagal (${response.statusCode})',
      statusCode: response.statusCode,
    );
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    return trimmed;
  }
}
