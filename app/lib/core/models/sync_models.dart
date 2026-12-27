/// Watch-Sync state, file fingerprint, and drift-correction models.
library;

enum FileMatchStatus {
  none,
  exact,
  durationOnlyWarning,
  mismatch,
}

class SyncFileMeta {
  const SyncFileMeta({
    required this.name,
    required this.durationMs,
    required this.sizeBytes,
    required this.quickHash,
  });

  final String name;
  final int durationMs;
  final int sizeBytes;
  final String quickHash;

  factory SyncFileMeta.fromJson(Map<String, dynamic> json) {
    return SyncFileMeta(
      name: (json['name'] as String?) ?? '',
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      quickHash: (json['quick_hash'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'duration_ms': durationMs,
        'size_bytes': sizeBytes,
        'quick_hash': quickHash,
      };

  /// Compare local movie fingerprint against partner's remote file metadata.
  FileMatchStatus compareWith(SyncFileMeta other) {
    if (quickHash.isNotEmpty &&
        other.quickHash.isNotEmpty &&
        quickHash == other.quickHash) {
      return FileMatchStatus.exact;
    }
    if (durationMs > 0 && other.durationMs > 0) {
      final diffMs = (durationMs - other.durationMs).abs();
      if (diffMs <= 2000) {
        return FileMatchStatus.durationOnlyWarning;
      }
      return FileMatchStatus.mismatch;
    }
    if (name.toLowerCase() == other.name.toLowerCase() && name.isNotEmpty) {
      return FileMatchStatus.durationOnlyWarning;
    }
    return FileMatchStatus.mismatch;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncFileMeta &&
          name == other.name &&
          durationMs == other.durationMs &&
          sizeBytes == other.sizeBytes &&
          quickHash == other.quickHash;

  @override
  int get hashCode => Object.hash(name, durationMs, sizeBytes, quickHash);
}

class SyncStatePayload {
  const SyncStatePayload({
    required this.active,
    required this.sessionId,
    required this.version,
    required this.sourceType,
    required this.mediaId,
    required this.title,
    this.fileMeta,
    required this.state,
    required this.positionMs,
    required this.playbackRate,
    required this.updatedAtServerMs,
    required this.controllerUserId,
    required this.actorUserId,
    required this.opId,
    required this.readyUserIds,
    required this.bufferingUserIds,
  });

  final bool active;
  final String sessionId;
  final int version;
  final String sourceType;
  final String mediaId;
  final String title;
  final SyncFileMeta? fileMeta;
  final String state;
  final int positionMs;
  final double playbackRate;
  final int updatedAtServerMs;
  final int controllerUserId;
  final int actorUserId;
  final String opId;
  final List<int> readyUserIds;
  final List<int> bufferingUserIds;

  static const idle = SyncStatePayload(
    active: false,
    sessionId: '',
    version: 0,
    sourceType: 'none',
    mediaId: '',
    title: '',
    fileMeta: null,
    state: 'paused',
    positionMs: 0,
    playbackRate: 1.0,
    updatedAtServerMs: 0,
    controllerUserId: 0,
    actorUserId: 0,
    opId: '',
    readyUserIds: <int>[],
    bufferingUserIds: <int>[],
  );

  bool get isPlaying => state == 'playing';
  bool get isYouTube => sourceType == 'youtube';
  bool get isLocalFile => sourceType == 'local_file';

  /// Project authoritative timeline position at [serverNowMs].
  int projectedPositionMs(int serverNowMs) {
    if (!isPlaying) return positionMs;
    final elapsedMs = (serverNowMs - updatedAtServerMs).clamp(0, 86400000);
    return positionMs + (elapsedMs * playbackRate).round();
  }

  factory SyncStatePayload.fromJson(Map<String, dynamic> json) {
    final fileMetaJson = json['file_meta'];
    return SyncStatePayload(
      active: (json['active'] as bool?) ?? false,
      sessionId: (json['session_id'] as String?) ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      sourceType: (json['source_type'] as String?) ?? 'none',
      mediaId: (json['media_id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      fileMeta: fileMetaJson is Map<String, dynamic>
          ? SyncFileMeta.fromJson(fileMetaJson)
          : null,
      state: (json['state'] as String?) ?? 'paused',
      positionMs: (json['position_ms'] as num?)?.toInt() ?? 0,
      playbackRate: (json['playback_rate'] as num?)?.toDouble() ?? 1.0,
      updatedAtServerMs: (json['updated_at_server_ms'] as num?)?.toInt() ?? 0,
      controllerUserId: (json['controller_user_id'] as num?)?.toInt() ?? 0,
      actorUserId: (json['actor_user_id'] as num?)?.toInt() ?? 0,
      opId: (json['op_id'] as String?) ?? '',
      readyUserIds: (json['ready_user_ids'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(growable: false),
      bufferingUserIds:
          (json['buffering_user_ids'] as List<dynamic>? ?? const [])
              .map((e) => (e as num).toInt())
              .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
        'active': active,
        'session_id': sessionId,
        'version': version,
        'source_type': sourceType,
        'media_id': mediaId,
        'title': title,
        'file_meta': fileMeta?.toJson(),
        'state': state,
        'position_ms': positionMs,
        'playback_rate': playbackRate,
        'updated_at_server_ms': updatedAtServerMs,
        'controller_user_id': controllerUserId,
        'actor_user_id': actorUserId,
        'op_id': opId,
        'ready_user_ids': readyUserIds,
        'buffering_user_ids': bufferingUserIds,
      };
}

class SyncTickPayload {
  const SyncTickPayload({
    required this.sessionId,
    required this.version,
    required this.positionMs,
    required this.updatedAtServerMs,
  });

  final String sessionId;
  final int version;
  final int positionMs;
  final int updatedAtServerMs;

  factory SyncTickPayload.fromJson(Map<String, dynamic> json) {
    return SyncTickPayload(
      sessionId: (json['session_id'] as String?) ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      positionMs: (json['position_ms'] as num?)?.toInt() ?? 0,
      updatedAtServerMs: (json['updated_at_server_ms'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'session_id': sessionId,
        'version': version,
        'position_ms': positionMs,
        'updated_at_server_ms': updatedAtServerMs,
      };
}
