/// WebRTC ICE, signaling, room state, and isolated telemetry models.
library;

enum AudioPreset {
  normal('normal'),
  whisper('whisper');

  const AudioPreset(this.wireValue);
  final String wireValue;

  static AudioPreset fromWire(String? value) {
    return value == 'whisper' ? AudioPreset.whisper : AudioPreset.normal;
  }
}

enum ScreenShareQualityPreset {
  motion1080p60('motion', 1920, 1080, 60, 6000000),
  detail1080p30('detail', 1920, 1080, 30, 3200000);

  const ScreenShareQualityPreset(
    this.contentHint,
    this.maxWidth,
    this.maxHeight,
    this.maxFramerate,
    this.directMaxBitrateBps,
  );

  final String contentHint;
  final int maxWidth;
  final int maxHeight;
  final int maxFramerate;
  final int directMaxBitrateBps;
}

class IceServerEntry {
  const IceServerEntry({
    required this.urls,
    this.username,
    this.credential,
  });

  final List<String> urls;
  final String? username;
  final String? credential;

  factory IceServerEntry.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['urls'];
    final urls = rawUrls is List
        ? rawUrls.map((e) => e.toString()).toList(growable: false)
        : rawUrls is String
            ? <String>[rawUrls]
            : const <String>[];
    return IceServerEntry(
      urls: urls,
      username: json['username'] as String?,
      credential: json['credential'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'urls': urls,
        if (username != null) 'username': username,
        if (credential != null) 'credential': credential,
      };

  Map<String, dynamic> toWebRtcMap() => {
        'urls': urls.length == 1 ? urls.first : urls,
        if (username != null) 'username': username,
        if (credential != null) 'credential': credential,
      };
}

class RtcIceConfigResponse {
  const RtcIceConfigResponse({
    required this.iceServers,
    required this.ttlSeconds,
    required this.expiresAt,
    required this.polite,
    required this.userSlot,
  });

  final List<IceServerEntry> iceServers;
  final int ttlSeconds;
  final int expiresAt;
  final bool polite;
  final int userSlot;

  factory RtcIceConfigResponse.fromJson(Map<String, dynamic> json) {
    return RtcIceConfigResponse(
      iceServers: (json['ice_servers'] as List<dynamic>? ?? const [])
          .map((e) => IceServerEntry.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      ttlSeconds: (json['ttl_seconds'] as num?)?.toInt() ?? 0,
      expiresAt: (json['expires_at'] as num?)?.toInt() ?? 0,
      polite: (json['polite'] as bool?) ?? false,
      userSlot: (json['user_slot'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'ice_servers': iceServers.map((e) => e.toJson()).toList(growable: false),
        'ttl_seconds': ttlSeconds,
        'expires_at': expiresAt,
        'polite': polite,
        'user_slot': userSlot,
      };
}

class RoomParticipant {
  const RoomParticipant({
    required this.userId,
    required this.userSlot,
    required this.deviceId,
    required this.connectionState,
    required this.muted,
    required this.deafened,
    required this.camOn,
    required this.screenOn,
    required this.sleepMode,
    required this.audioPreset,
    required this.joinedAt,
  });

  final int userId;
  final int userSlot;
  final String deviceId;
  final String connectionState;
  final bool muted;
  final bool deafened;
  final bool camOn;
  final bool screenOn;
  final bool sleepMode;
  final String audioPreset;
  final int joinedAt;

  factory RoomParticipant.fromJson(Map<String, dynamic> json) {
    return RoomParticipant(
      userId: (json['user_id'] as num).toInt(),
      userSlot: (json['user_slot'] as num?)?.toInt() ?? 0,
      deviceId: (json['device_id'] as String?) ?? '',
      connectionState: (json['connection_state'] as String?) ?? 'connected',
      muted: (json['muted'] as bool?) ?? false,
      deafened: (json['deafened'] as bool?) ?? false,
      camOn: (json['cam_on'] as bool?) ?? false,
      screenOn: (json['screen_on'] as bool?) ?? false,
      sleepMode: (json['sleep_mode'] as bool?) ?? false,
      audioPreset: (json['audio_preset'] as String?) ?? 'normal',
      joinedAt: (json['joined_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'user_slot': userSlot,
        'device_id': deviceId,
        'connection_state': connectionState,
        'muted': muted,
        'deafened': deafened,
        'cam_on': camOn,
        'screen_on': screenOn,
        'sleep_mode': sleepMode,
        'audio_preset': audioPreset,
        'joined_at': joinedAt,
      };
}

class RoomStatePayload {
  const RoomStatePayload({
    required this.callEpoch,
    this.startedAt,
    required this.participants,
  });

  final String callEpoch;
  final int? startedAt;
  final List<RoomParticipant> participants;

  static const empty = RoomStatePayload(
    callEpoch: '',
    startedAt: null,
    participants: <RoomParticipant>[],
  );

  bool get hasParticipants => participants.isNotEmpty;

  RoomParticipant? participantForUser(int userId) {
    for (final p in participants) {
      if (p.userId == userId) return p;
    }
    return null;
  }

  factory RoomStatePayload.fromJson(Map<String, dynamic> json) {
    return RoomStatePayload(
      callEpoch: (json['call_epoch'] as String?) ?? '',
      startedAt: (json['started_at'] as num?)?.toInt(),
      participants: (json['participants'] as List<dynamic>? ?? const [])
          .map((e) => RoomParticipant.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
        'call_epoch': callEpoch,
        if (startedAt != null) 'started_at': startedAt,
        'participants':
            participants.map((p) => p.toJson()).toList(growable: false),
      };
}

class CallIncomingPayload {
  const CallIncomingPayload({
    required this.callId,
    required this.callEpoch,
    required this.callerId,
    required this.callerName,
    required this.callMode,
    required this.expiresAt,
  });

  final String callId;
  final String callEpoch;
  final int callerId;
  final String callerName;
  final String callMode;
  final int expiresAt;

  factory CallIncomingPayload.fromJson(Map<String, dynamic> json) {
    return CallIncomingPayload(
      callId: json['call_id'] as String,
      callEpoch: (json['call_epoch'] as String?) ?? '',
      callerId: (json['caller_id'] as num).toInt(),
      callerName: (json['caller_name'] as String?) ?? '',
      callMode: (json['call_mode'] as String?) ?? 'voice',
      expiresAt: (json['expires_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'call_id': callId,
        'call_epoch': callEpoch,
        'caller_id': callerId,
        'caller_name': callerName,
        'call_mode': callMode,
        'expires_at': expiresAt,
      };
}

class CallEndedPayload {
  const CallEndedPayload({
    required this.callId,
    required this.reason,
  });

  final String callId;
  final String reason;

  factory CallEndedPayload.fromJson(Map<String, dynamic> json) {
    return CallEndedPayload(
      callId: (json['call_id'] as String?) ?? '',
      reason: (json['reason'] as String?) ?? 'ended',
    );
  }

  Map<String, dynamic> toJson() => {
        'call_id': callId,
        'reason': reason,
      };
}

class RtcDescriptionPayload {
  const RtcDescriptionPayload({
    required this.callEpoch,
    required this.fromUserId,
    required this.sdpType,
    required this.sdp,
  });

  final String callEpoch;
  final int fromUserId;
  final String sdpType;
  final String sdp;

  factory RtcDescriptionPayload.fromJson(Map<String, dynamic> json) {
    return RtcDescriptionPayload(
      callEpoch: (json['call_epoch'] as String?) ?? '',
      fromUserId: (json['from_user_id'] as num?)?.toInt() ?? 0,
      sdpType: json['sdp_type'] as String,
      sdp: json['sdp'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'call_epoch': callEpoch,
        'from_user_id': fromUserId,
        'sdp_type': sdpType,
        'sdp': sdp,
      };
}

class RtcIceCandidatePayload {
  const RtcIceCandidatePayload({
    required this.callEpoch,
    required this.fromUserId,
    required this.candidate,
    this.sdpMid,
    this.sdpMlineIndex,
  });

  final String callEpoch;
  final int fromUserId;
  final String candidate;
  final String? sdpMid;
  final int? sdpMlineIndex;

  factory RtcIceCandidatePayload.fromJson(Map<String, dynamic> json) {
    return RtcIceCandidatePayload(
      callEpoch: (json['call_epoch'] as String?) ?? '',
      fromUserId: (json['from_user_id'] as num?)?.toInt() ?? 0,
      candidate: json['candidate'] as String,
      sdpMid: json['sdp_mid'] as String?,
      sdpMlineIndex: (json['sdp_mline_index'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'call_epoch': callEpoch,
        'from_user_id': fromUserId,
        'candidate': candidate,
        'sdp_mid': sdpMid,
        'sdp_mline_index': sdpMlineIndex,
      };
}

class RtcTrackMetaPayload {
  const RtcTrackMetaPayload({
    required this.callEpoch,
    required this.fromUserId,
    required this.streamId,
    required this.trackId,
    required this.purpose,
    this.contentHint = '',
  });

  final String callEpoch;
  final int fromUserId;
  final String streamId;
  final String trackId;
  final String purpose;
  final String contentHint;

  factory RtcTrackMetaPayload.fromJson(Map<String, dynamic> json) {
    return RtcTrackMetaPayload(
      callEpoch: (json['call_epoch'] as String?) ?? '',
      fromUserId: (json['from_user_id'] as num?)?.toInt() ?? 0,
      streamId: (json['stream_id'] as String?) ?? '',
      trackId: (json['track_id'] as String?) ?? '',
      purpose: (json['purpose'] as String?) ?? 'voice',
      contentHint: (json['content_hint'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'call_epoch': callEpoch,
        'from_user_id': fromUserId,
        'stream_id': streamId,
        'track_id': trackId,
        'purpose': purpose,
        'content_hint': contentHint,
      };
}

class ServerTelemetryStats {
  const ServerTelemetryStats({
    required this.goroutines,
    required this.memAllocMb,
    required this.turnActiveAllocs,
    required this.turnRxBps,
    required this.turnTxBps,
    required this.wsRttMs,
    required this.connectedDevices,
    required this.uptimeSec,
  });

  final int goroutines;
  final double memAllocMb;
  final int turnActiveAllocs;
  final int turnRxBps;
  final int turnTxBps;
  final int wsRttMs;
  final int connectedDevices;
  final int uptimeSec;

  factory ServerTelemetryStats.fromJson(Map<String, dynamic> json) {
    return ServerTelemetryStats(
      goroutines: (json['goroutines'] as num?)?.toInt() ?? 0,
      memAllocMb: (json['mem_alloc_mb'] as num?)?.toDouble() ?? 0.0,
      turnActiveAllocs: (json['turn_active_allocs'] as num?)?.toInt() ?? 0,
      turnRxBps: (json['turn_rx_bps'] as num?)?.toInt() ?? 0,
      turnTxBps: (json['turn_tx_bps'] as num?)?.toInt() ?? 0,
      wsRttMs: (json['ws_rtt_ms'] as num?)?.toInt() ?? 0,
      connectedDevices: (json['connected_devices'] as num?)?.toInt() ?? 0,
      uptimeSec: (json['uptime_sec'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'goroutines': goroutines,
        'mem_alloc_mb': memAllocMb,
        'turn_active_allocs': turnActiveAllocs,
        'turn_rx_bps': turnRxBps,
        'turn_tx_bps': turnTxBps,
        'ws_rtt_ms': wsRttMs,
        'connected_devices': connectedDevices,
        'uptime_sec': uptimeSec,
      };
}

/// Client-side immutable snapshot for the hidden Tech / WebRTC Inspector.
class RtcTelemetrySnapshot {
  const RtcTelemetrySnapshot({
    this.iceConnectionState = 'new',
    this.localCandidateType = 'unknown',
    this.remoteCandidateType = 'unknown',
    this.transportProtocol = '',
    this.isRelayed = false,
    this.turnCapActive = false,
    this.rttMs = 0,
    this.audioJitterMs = 0,
    this.packetLossPercent = 0,
    this.audioCodec = '',
    this.videoCodec = '',
    this.outboundVideoKbps = 0,
    this.inboundVideoKbps = 0,
    this.outboundAudioKbps = 0,
    this.inboundAudioKbps = 0,
    this.videoWidth = 0,
    this.videoHeight = 0,
    this.videoFps = 0,
    this.qualityLimitationReason = 'none',
    this.serverStats,
    this.sampledAtMs = 0,
  });

  final String iceConnectionState;
  final String localCandidateType;
  final String remoteCandidateType;
  final String transportProtocol;
  final bool isRelayed;
  final bool turnCapActive;
  final double rttMs;
  final double audioJitterMs;
  final double packetLossPercent;
  final String audioCodec;
  final String videoCodec;
  final double outboundVideoKbps;
  final double inboundVideoKbps;
  final double outboundAudioKbps;
  final double inboundAudioKbps;
  final int videoWidth;
  final int videoHeight;
  final double videoFps;
  final String qualityLimitationReason;
  final ServerTelemetryStats? serverStats;
  final int sampledAtMs;

  static const empty = RtcTelemetrySnapshot();

  String get resolutionLabel =>
      videoWidth > 0 && videoHeight > 0 ? '${videoWidth}x$videoHeight' : '—';

  String get routeLabel => isRelayed
      ? 'TURN Relay ($localCandidateType → $remoteCandidateType)'
      : 'Direct P2P ($localCandidateType → $remoteCandidateType)';

  RtcTelemetrySnapshot copyWith({
    String? iceConnectionState,
    String? localCandidateType,
    String? remoteCandidateType,
    String? transportProtocol,
    bool? isRelayed,
    bool? turnCapActive,
    double? rttMs,
    double? audioJitterMs,
    double? packetLossPercent,
    String? audioCodec,
    String? videoCodec,
    double? outboundVideoKbps,
    double? inboundVideoKbps,
    double? outboundAudioKbps,
    double? inboundAudioKbps,
    int? videoWidth,
    int? videoHeight,
    double? videoFps,
    String? qualityLimitationReason,
    ServerTelemetryStats? serverStats,
    int? sampledAtMs,
  }) {
    return RtcTelemetrySnapshot(
      iceConnectionState: iceConnectionState ?? this.iceConnectionState,
      localCandidateType: localCandidateType ?? this.localCandidateType,
      remoteCandidateType: remoteCandidateType ?? this.remoteCandidateType,
      transportProtocol: transportProtocol ?? this.transportProtocol,
      isRelayed: isRelayed ?? this.isRelayed,
      turnCapActive: turnCapActive ?? this.turnCapActive,
      rttMs: rttMs ?? this.rttMs,
      audioJitterMs: audioJitterMs ?? this.audioJitterMs,
      packetLossPercent: packetLossPercent ?? this.packetLossPercent,
      audioCodec: audioCodec ?? this.audioCodec,
      videoCodec: videoCodec ?? this.videoCodec,
      outboundVideoKbps: outboundVideoKbps ?? this.outboundVideoKbps,
      inboundVideoKbps: inboundVideoKbps ?? this.inboundVideoKbps,
      outboundAudioKbps: outboundAudioKbps ?? this.outboundAudioKbps,
      inboundAudioKbps: inboundAudioKbps ?? this.inboundAudioKbps,
      videoWidth: videoWidth ?? this.videoWidth,
      videoHeight: videoHeight ?? this.videoHeight,
      videoFps: videoFps ?? this.videoFps,
      qualityLimitationReason:
          qualityLimitationReason ?? this.qualityLimitationReason,
      serverStats: serverStats ?? this.serverStats,
      sampledAtMs: sampledAtMs ?? this.sampledAtMs,
    );
  }
}

/// Non-tech friendly advisory state emitted when TURN relay cap activates.
class RelayAdvisoryState {
  const RelayAdvisoryState({
    this.isRelayed = false,
    this.turnCapActive = false,
    this.suggestWatchSync = false,
    this.cappedBitrateKbps = 2800,
  });

  final bool isRelayed;
  final bool turnCapActive;
  final bool suggestWatchSync;
  final int cappedBitrateKbps;

  static const none = RelayAdvisoryState();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RelayAdvisoryState &&
          isRelayed == other.isRelayed &&
          turnCapActive == other.turnCapActive &&
          suggestWatchSync == other.suggestWatchSync &&
          cappedBitrateKbps == other.cappedBitrateKbps;

  @override
  int get hashCode =>
      Object.hash(isRelayed, turnCapActive, suggestWatchSync, cappedBitrateKbps);
}

/// High-frequency isolated audio level & auto-ducking indicator for leaf VU widgets.
class AudioLevelsSnapshot {
  const AudioLevelsSnapshot({
    this.partnerVoiceLevel = 0.0,
    this.localMicLevel = 0.0,
    this.partnerSpeaking = false,
    this.localSpeaking = false,
    this.isDucking = false,
    this.duckMultiplier = 1.0,
  });

  final double partnerVoiceLevel;
  final double localMicLevel;
  final bool partnerSpeaking;
  final bool localSpeaking;
  final bool isDucking;
  final double duckMultiplier;

  static const silent = AudioLevelsSnapshot();
}
