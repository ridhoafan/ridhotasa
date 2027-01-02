/// WebSocket envelope, event constants, and snapshot models aligned with
/// `contracts/ws-signaling.md`.
library;

import 'ldr_models.dart';
import 'rtc_models.dart';
import 'sync_models.dart';
import 'user_models.dart';

abstract final class WsEventTypes {
  // Session & Clock
  static const sessionResume = 'session.resume';
  static const stateSnapshot = 'state.snapshot';
  static const clockPing = 'clock.ping';
  static const clockPong = 'clock.pong';
  static const systemShutdown = 'system.shutdown';
  static const error = 'error';

  // Presence, Rituals & Widget
  static const presenceUpdate = 'presence.update';
  static const presenceChanged = 'presence.changed';
  static const nudgeSend = 'nudge.send';
  static const nudgeReceived = 'nudge.received';
  static const nobarReaction = 'nobar.reaction';
  static const widgetUpdated = 'widget.updated';
  static const beRealPrompt = 'bereal.prompt';

  // Ruang Berdua & Call Signaling
  static const roomJoin = 'room.join';
  static const roomLeave = 'room.leave';
  static const roomMediaState = 'room.media_state';
  static const roomState = 'room.state';
  static const callRing = 'call.ring';
  static const callIncoming = 'call.incoming';
  static const callAccept = 'call.accept';
  static const callReject = 'call.reject';
  static const callCancel = 'call.cancel';
  static const callHangup = 'call.hangup';
  static const callEnded = 'call.ended';

  // WebRTC Perfect Negotiation
  static const rtcDescription = 'rtc.description';
  static const rtcIceCandidate = 'rtc.ice_candidate';
  static const rtcTrackMeta = 'rtc.track_meta';
  static const rtcIceRestart = 'rtc.ice_restart';
  static const rtcIceConfigRequest = 'rtc.ice_config_request';
  static const rtcIceConfig = 'rtc.ice_config';

  // Watch-Sync
  static const syncLoad = 'sync.load';
  static const syncReady = 'sync.ready';
  static const syncPlay = 'sync.play';
  static const syncPause = 'sync.pause';
  static const syncSeek = 'sync.seek';
  static const syncRate = 'sync.rate';
  static const syncBuffer = 'sync.buffer';
  static const syncClose = 'sync.close';
  static const syncState = 'sync.state';
  static const syncTick = 'sync.tick';

  // Chat, Spaces & Telemetry
  static const chatTyping = 'chat.typing';
  static const chatRead = 'chat.read';
  static const chatReadReceipt = 'chat.read_receipt';
  static const chatMessageCreated = 'chat.message_created';
  static const chatMessageUpdated = 'chat.message_updated';
  static const chatMessageDeleted = 'chat.message_deleted';
  static const chatReactionUpdated = 'chat.reaction_updated';
  static const spaceUpdated = 'space.updated';
  static const telemetrySubscribe = 'telemetry.subscribe';
  static const telemetryServerStats = 'telemetry.server_stats';
}

class WsEnvelope {
  const WsEnvelope({
    this.v = 1,
    required this.type,
    this.id,
    required this.ts,
    required this.payload,
  });

  final int v;
  final String type;
  final String? id;
  final int ts;
  final Map<String, dynamic> payload;

  factory WsEnvelope.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return WsEnvelope(
      v: (json['v'] as num?)?.toInt() ?? 1,
      type: json['type'] as String,
      id: json['id'] as String?,
      ts: (json['ts'] as num?)?.toInt() ?? 0,
      payload: rawPayload is Map<String, dynamic>
          ? rawPayload
          : const <String, dynamic>{},
    );
  }

  Map<String, dynamic> toJson() => {
        'v': v,
        'type': type,
        if (id != null) 'id': id,
        'ts': ts,
        'payload': payload,
      };
}

class StateSnapshotPayload {
  const StateSnapshotPayload({
    required this.self,
    required this.partner,
    required this.room,
    this.activeRing,
    required this.sync,
    required this.iceConfig,
    this.widget,
  });

  final UserProfile self;
  final UserProfile partner;
  final RoomStatePayload room;
  final CallIncomingPayload? activeRing;
  final SyncStatePayload sync;
  final RtcIceConfigResponse iceConfig;
  final WidgetSnapshotResponse? widget;

  factory StateSnapshotPayload.fromJson(Map<String, dynamic> json) {
    final ringJson = json['active_ring'];
    final widgetJson = json['widget'];
    return StateSnapshotPayload(
      self: UserProfile.fromJson(json['self'] as Map<String, dynamic>),
      partner: UserProfile.fromJson(json['partner'] as Map<String, dynamic>),
      room: RoomStatePayload.fromJson(json['room'] as Map<String, dynamic>),
      activeRing: ringJson is Map<String, dynamic>
          ? CallIncomingPayload.fromJson(ringJson)
          : null,
      sync: SyncStatePayload.fromJson(json['sync'] as Map<String, dynamic>),
      iceConfig: RtcIceConfigResponse.fromJson(
        json['ice_config'] as Map<String, dynamic>,
      ),
      widget: widgetJson is Map<String, dynamic>
          ? WidgetSnapshotResponse.fromJson(widgetJson)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'self': self.toJson(),
        'partner': partner.toJson(),
        'room': room.toJson(),
        'active_ring': activeRing?.toJson(),
        'sync': sync.toJson(),
        'ice_config': iceConfig.toJson(),
        if (widget != null) 'widget': widget!.toJson(),
      };
}

class ClockPongPayload {
  const ClockPongPayload({
    required this.clientSendMs,
    required this.serverRecvMs,
    required this.serverSendMs,
  });

  final int clientSendMs;
  final int serverRecvMs;
  final int serverSendMs;

  factory ClockPongPayload.fromJson(Map<String, dynamic> json) {
    return ClockPongPayload(
      clientSendMs: (json['client_send_ms'] as num).toInt(),
      serverRecvMs: (json['server_recv_ms'] as num).toInt(),
      serverSendMs: (json['server_send_ms'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'client_send_ms': clientSendMs,
        'server_recv_ms': serverRecvMs,
        'server_send_ms': serverSendMs,
      };
}

class PresenceChangedPayload {
  const PresenceChangedPayload({
    required this.userId,
    required this.isOnline,
    required this.statusPreset,
    required this.statusText,
    required this.lastSeenAt,
    this.displayName,
    this.avatarUrl,
    this.moodEmoji,
    this.moodLabel,
    this.moodNote,
    this.moodUpdatedAt,
  });

  final int userId;
  final bool isOnline;
  final String statusPreset;
  final String statusText;
  final int lastSeenAt;
  final String? displayName;
  final String? avatarUrl;
  final String? moodEmoji;
  final String? moodLabel;
  final String? moodNote;
  final int? moodUpdatedAt;

  factory PresenceChangedPayload.fromJson(Map<String, dynamic> json) {
    return PresenceChangedPayload(
      userId: (json['user_id'] as num).toInt(),
      isOnline: (json['is_online'] as bool?) ?? false,
      statusPreset: (json['status_preset'] as String?) ?? 'offline',
      statusText: (json['status_text'] as String?) ?? '',
      lastSeenAt: (json['last_seen_at'] as num?)?.toInt() ?? 0,
      displayName: json['display_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      moodEmoji: json['mood_emoji'] as String?,
      moodLabel: json['mood_label'] as String?,
      moodNote: json['mood_note'] as String?,
      moodUpdatedAt: (json['mood_updated_at'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'is_online': isOnline,
        'status_preset': statusPreset,
        'status_text': statusText,
        'last_seen_at': lastSeenAt,
        if (displayName != null) 'display_name': displayName,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        if (moodEmoji != null) 'mood_emoji': moodEmoji,
        if (moodLabel != null) 'mood_label': moodLabel,
        if (moodNote != null) 'mood_note': moodNote,
        if (moodUpdatedAt != null) 'mood_updated_at': moodUpdatedAt,
      };
}

class NobarReactionPayload {
  const NobarReactionPayload({
    required this.senderId,
    required this.emoji,
  });

  final int senderId;
  final String emoji;

  factory NobarReactionPayload.fromJson(Map<String, dynamic> json) {
    return NobarReactionPayload(
      senderId: (json['sender_id'] as num?)?.toInt() ?? 0,
      emoji: (json['emoji'] as String?) ?? '❤️',
    );
  }

  Map<String, dynamic> toJson() => {
        'sender_id': senderId,
        'emoji': emoji,
      };
}

class ChatTypingPayload {
  const ChatTypingPayload({
    required this.channelId,
    required this.userId,
    required this.isTyping,
  });

  final String channelId;
  final int userId;
  final bool isTyping;

  factory ChatTypingPayload.fromJson(Map<String, dynamic> json) {
    return ChatTypingPayload(
      channelId: (json['channel_id'] as String?) ?? '',
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      isTyping: (json['is_typing'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'channel_id': channelId,
        'user_id': userId,
        'is_typing': isTyping,
      };
}

class ChatReadPayload {
  const ChatReadPayload({
    required this.channelId,
    required this.userId,
    required this.lastMessageId,
  });

  final String channelId;
  final int userId;
  final int lastMessageId;

  factory ChatReadPayload.fromJson(Map<String, dynamic> json) {
    return ChatReadPayload(
      channelId: (json['channel_id'] as String?) ?? '',
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      lastMessageId: (json['last_message_id'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'channel_id': channelId,
        'user_id': userId,
        'last_message_id': lastMessageId,
      };
}

class SpaceUpdatedPayload {
  const SpaceUpdatedPayload({
    required this.entity,
    required this.action,
  });

  final String entity;
  final String action;

  factory SpaceUpdatedPayload.fromJson(Map<String, dynamic> json) {
    return SpaceUpdatedPayload(
      entity: (json['entity'] as String?) ?? '',
      action: (json['action'] as String?) ?? 'updated',
    );
  }

  Map<String, dynamic> toJson() => {
        'entity': entity,
        'action': action,
      };
}
