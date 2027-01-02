import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'native_channel.dart';

@immutable
class LdrWidgetSnapshotData {
  const LdrWidgetSnapshotData({
    required this.partnerName,
    required this.statusPreset,
    required this.statusText,
    required this.inVoiceRoom,
    required this.pinnedNote,
    required this.dayCount,
    required this.updatedAtMs,
    this.nextMeetupLabel = '',
    this.nextMeetupAtMs,
    this.locketPhotoUrl,
    this.locketCaption = '',
    this.secondaryLocketPhotoUrl,
    this.partnerMoodEmoji = '',
    this.partnerMoodLabel = '',
    this.streakCurrent = 0,
    this.streakBothToday = false,
  });

  factory LdrWidgetSnapshotData.fromContractJson(Map<String, dynamic> json) {
    final partner = json['partner'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final locket = json['locket_photo'] as Map<String, dynamic>?;
    final streak = json['locket_streak'] as Map<String, dynamic>?;
    final u1 = streak?['user1_sent_today'] == true;
    final u2 = streak?['user2_sent_today'] == true;
    return LdrWidgetSnapshotData(
      partnerName: partner['display_name'] as String? ?? 'Pasanganmu',
      statusPreset: partner['status_preset'] as String? ?? 'offline',
      statusText: partner['status_text'] as String? ?? '',
      inVoiceRoom: json['in_voice_room'] as bool? ?? false,
      pinnedNote: json['pinned_note'] as String? ?? '',
      dayCount: (json['day_count'] as num?)?.toInt() ?? 0,
      nextMeetupLabel: json['next_meetup_label'] as String? ?? '',
      nextMeetupAtMs: (json['next_meetup_at'] as num?)?.toInt(),
      locketPhotoUrl: locket?['thumb_url'] as String? ?? locket?['url'] as String?,
      locketCaption: locket?['caption'] as String? ?? '',
      secondaryLocketPhotoUrl:
          locket?['secondary_thumb_url'] as String? ?? locket?['secondary_url'] as String?,
      partnerMoodEmoji: partner['mood_emoji'] as String? ?? '',
      partnerMoodLabel: partner['mood_label'] as String? ?? '',
      streakCurrent: (streak?['current_days'] as num?)?.toInt() ?? 0,
      streakBothToday: u1 && u2,
      updatedAtMs: (json['updated_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  final String partnerName;
  final String statusPreset;
  final String statusText;
  final bool inVoiceRoom;
  final String pinnedNote;
  final int dayCount;
  final String nextMeetupLabel;
  final int? nextMeetupAtMs;
  final String? locketPhotoUrl;
  final String locketCaption;
  final String? secondaryLocketPhotoUrl;
  final String partnerMoodEmoji;
  final String partnerMoodLabel;
  final int streakCurrent;
  final bool streakBothToday;
  final int updatedAtMs;
}

/// Bridges Flutter state to the Android 4x2 Home Screen LDR + Locket Photo Widget
/// (`RidhotasaWidgetProvider`) and periodic native Kotlin `WorkManager` sync.
class LdrHomeWidgetBridge {
  static const String androidWidgetProviderName = 'RidhotasaWidgetProvider';

  String? _lastDownloadedLocketUrl;
  String? _lastDownloadedLocketPath;
  String? _lastDownloadedSecondaryUrl;
  String? _lastDownloadedSecondaryPath;

  Stream<Uri?> get widgetClicks {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Stream<Uri?>.empty();
    }
    return HomeWidget.widgetClicked;
  }

  Future<Uri?> getInitialWidgetClick() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    try {
      return await HomeWidget.initiallyLaunchedFromHomeWidget();
    } catch (_) {
      return null;
    }
  }

  /// Stores backend base URL & bearer token in native widget prefs so background
  /// Kotlin `WidgetSyncWorker` and `"Kangen ♡"` widget button work even when app is closed.
  Future<void> saveBackgroundCredentials({
    required String baseUrl,
    required String accessToken,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await NativeChannel.invoke<void>('configureWidgetBackgroundSync', {
      'base_url': baseUrl,
      'access_token': accessToken,
    });
  }

  Future<void> clearBackgroundCredentials() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await NativeChannel.invoke<void>('clearWidgetBackgroundSync');
  }

  /// Switches the 4x2 Android Home Screen Locket Widget style live:
  /// `'full_photo'` (default Polaroid full-bleed), `'cozy_split'`, or `'minimal'`.
  Future<void> setWidgetStyle(String style) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final normalized = switch (style) {
      'cozy_split' || 'minimal' => style,
      _ => 'full_photo',
    };
    try {
      await HomeWidget.saveWidgetData<String>('widget_style', normalized);
      await HomeWidget.updateWidget(androidName: androidWidgetProviderName);
    } catch (e) {
      debugPrint('[LdrHomeWidgetBridge] setWidgetStyle skipped: $e');
    }
  }

  Future<void> updateSnapshot(
    LdrWidgetSnapshotData snapshot, {
    String? baseUrl,
    String? accessToken,
    http.Client? httpClient,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    String? localPhotoPath = _lastDownloadedLocketPath;
    if (snapshot.locketPhotoUrl != null && snapshot.locketPhotoUrl!.isNotEmpty) {
      final resolvedUrl = _resolveUrl(baseUrl, snapshot.locketPhotoUrl!);
      if (resolvedUrl != _lastDownloadedLocketUrl ||
          localPhotoPath == null ||
          !File(localPhotoPath).existsSync()) {
        localPhotoPath = await _downloadLocketPhoto(
          resolvedUrl,
          accessToken: accessToken,
          httpClient: httpClient,
        );
        if (localPhotoPath != null) {
          _lastDownloadedLocketUrl = resolvedUrl;
          _lastDownloadedLocketPath = localPhotoPath;
        }
      }
    } else {
      localPhotoPath = '';
    }

    String? localSecondaryPath = _lastDownloadedSecondaryPath;
    if (snapshot.secondaryLocketPhotoUrl != null &&
        snapshot.secondaryLocketPhotoUrl!.isNotEmpty) {
      final resolvedSecUrl = _resolveUrl(baseUrl, snapshot.secondaryLocketPhotoUrl!);
      if (resolvedSecUrl != _lastDownloadedSecondaryUrl ||
          localSecondaryPath == null ||
          !File(localSecondaryPath).existsSync()) {
        localSecondaryPath = await _downloadLocketPhoto(
          resolvedSecUrl,
          fileName: 'locket_secondary_latest.jpg',
          accessToken: accessToken,
          httpClient: httpClient,
        );
        if (localSecondaryPath != null) {
          _lastDownloadedSecondaryUrl = resolvedSecUrl;
          _lastDownloadedSecondaryPath = localSecondaryPath;
        }
      }
    } else {
      localSecondaryPath = '';
    }

    try {
      await Future.wait<void>([
        HomeWidget.saveWidgetData<String>('partner_name', snapshot.partnerName),
        HomeWidget.saveWidgetData<String>('status_preset', snapshot.statusPreset),
        HomeWidget.saveWidgetData<String>('status_text', snapshot.statusText),
        HomeWidget.saveWidgetData<bool>('in_voice_room', snapshot.inVoiceRoom),
        HomeWidget.saveWidgetData<String>('pinned_note', snapshot.pinnedNote),
        HomeWidget.saveWidgetData<int>('day_count', snapshot.dayCount),
        HomeWidget.saveWidgetData<String>('next_meetup_label', snapshot.nextMeetupLabel),
        HomeWidget.saveWidgetData<int>('next_meetup_at', snapshot.nextMeetupAtMs ?? 0),
        HomeWidget.saveWidgetData<String>('locket_caption', snapshot.locketCaption),
        HomeWidget.saveWidgetData<String>('locket_photo_path', localPhotoPath ?? ''),
        HomeWidget.saveWidgetData<String>(
          'locket_secondary_photo_path',
          localSecondaryPath ?? '',
        ),
        HomeWidget.saveWidgetData<String>('partner_mood_emoji', snapshot.partnerMoodEmoji),
        HomeWidget.saveWidgetData<String>('partner_mood_label', snapshot.partnerMoodLabel),
        HomeWidget.saveWidgetData<int>('streak_current', snapshot.streakCurrent),
        HomeWidget.saveWidgetData<bool>('streak_both_today', snapshot.streakBothToday),
        HomeWidget.saveWidgetData<int>('updated_at', snapshot.updatedAtMs),
      ]);
      await HomeWidget.updateWidget(androidName: androidWidgetProviderName);
    } catch (e) {
      debugPrint('[LdrHomeWidgetBridge] updateWidget skipped: $e');
    }
  }

  static String _resolveUrl(String? baseUrl, String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final cleanBase = (baseUrl ?? '').replaceAll(RegExp(r'/+$'), '');
    final cleanPath = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    return '$cleanBase$cleanPath';
  }

  Future<String?> _downloadLocketPhoto(
    String url, {
    String fileName = 'locket_latest.jpg',
    String? accessToken,
    http.Client? httpClient,
  }) async {
    if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final headers = <String, String>{};
      if (accessToken != null && accessToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $accessToken';
      }
      final resp = await client.get(Uri.parse(url), headers: headers);
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
      final supportDir = await getApplicationSupportDirectory();
      final widgetDir = Directory('${supportDir.path}${Platform.pathSeparator}widget');
      if (!widgetDir.existsSync()) {
        widgetDir.createSync(recursive: true);
      }
      final outFile = File('${widgetDir.path}${Platform.pathSeparator}$fileName');
      await outFile.writeAsBytes(resp.bodyBytes, flush: true);
      return outFile.path;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }
}
