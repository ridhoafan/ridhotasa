/// LDR widget snapshot, Locket photo, and Kangen nudge models.
library;

import 'user_models.dart';

class LocketPhoto {
  const LocketPhoto({
    required this.mediaId,
    required this.url,
    this.thumbUrl,
    required this.caption,
    required this.senderId,
    required this.sentAt,
  });

  final String mediaId;
  final String url;
  final String? thumbUrl;
  final String caption;
  final int senderId;
  final int sentAt;

  factory LocketPhoto.fromJson(Map<String, dynamic> json) {
    return LocketPhoto(
      mediaId: json['media_id'] as String,
      url: json['url'] as String,
      thumbUrl: json['thumb_url'] as String?,
      caption: (json['caption'] as String?) ?? '',
      senderId: (json['sender_id'] as num).toInt(),
      sentAt: (json['sent_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'media_id': mediaId,
        'url': url,
        'thumb_url': thumbUrl,
        'caption': caption,
        'sender_id': senderId,
        'sent_at': sentAt,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocketPhoto &&
          mediaId == other.mediaId &&
          url == other.url &&
          thumbUrl == other.thumbUrl &&
          caption == other.caption &&
          senderId == other.senderId &&
          sentAt == other.sentAt;

  @override
  int get hashCode =>
      Object.hash(mediaId, url, thumbUrl, caption, senderId, sentAt);
}

class WidgetSnapshotResponse {
  const WidgetSnapshotResponse({
    required this.partner,
    required this.inVoiceRoom,
    required this.pinnedNote,
    this.pinnedNoteBy,
    this.anniversaryDate,
    required this.dayCount,
    this.nextMeetupAt,
    this.nextMeetupLabel = '',
    this.locketPhoto,
    required this.updatedAt,
  });

  final UserProfile partner;
  final bool inVoiceRoom;
  final String pinnedNote;
  final int? pinnedNoteBy;
  final String? anniversaryDate;
  final int dayCount;
  final int? nextMeetupAt;
  final String nextMeetupLabel;
  final LocketPhoto? locketPhoto;
  final int updatedAt;

  factory WidgetSnapshotResponse.fromJson(Map<String, dynamic> json) {
    final locketJson = json['locket_photo'];
    return WidgetSnapshotResponse(
      partner: UserProfile.fromJson(json['partner'] as Map<String, dynamic>),
      inVoiceRoom: (json['in_voice_room'] as bool?) ?? false,
      pinnedNote: (json['pinned_note'] as String?) ?? '',
      pinnedNoteBy: (json['pinned_note_by'] as num?)?.toInt(),
      anniversaryDate: json['anniversary_date'] as String?,
      dayCount: (json['day_count'] as num?)?.toInt() ?? 0,
      nextMeetupAt: (json['next_meetup_at'] as num?)?.toInt(),
      nextMeetupLabel: (json['next_meetup_label'] as String?) ?? '',
      locketPhoto: locketJson is Map<String, dynamic>
          ? LocketPhoto.fromJson(locketJson)
          : null,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'partner': partner.toJson(),
        'in_voice_room': inVoiceRoom,
        'pinned_note': pinnedNote,
        'pinned_note_by': pinnedNoteBy,
        'anniversary_date': anniversaryDate,
        'day_count': dayCount,
        'next_meetup_at': nextMeetupAt,
        'next_meetup_label': nextMeetupLabel,
        'locket_photo': locketPhoto?.toJson(),
        'updated_at': updatedAt,
      };
}

class LocketHistoryItem {
  const LocketHistoryItem({
    required this.id,
    required this.mediaId,
    required this.url,
    this.thumbUrl,
    required this.caption,
    required this.senderId,
    required this.createdAt,
  });

  final int id;
  final String mediaId;
  final String url;
  final String? thumbUrl;
  final String caption;
  final int senderId;
  final int createdAt;

  factory LocketHistoryItem.fromJson(Map<String, dynamic> json) {
    final mediaId = (json['media_id'] as String?) ?? '';
    return LocketHistoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      mediaId: mediaId,
      url: (json['url'] as String?) ??
          (mediaId.isNotEmpty ? '/api/media/$mediaId' : ''),
      thumbUrl: (json['thumb_url'] as String?) ??
          (mediaId.isNotEmpty ? '/api/media/$mediaId/thumb' : null),
      caption: (json['caption'] as String?) ?? '',
      senderId: (json['sender_id'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as num?)?.toInt() ??
          (json['sent_at'] as num?)?.toInt() ??
          0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'media_id': mediaId,
        'url': url,
        'thumb_url': thumbUrl,
        'caption': caption,
        'sender_id': senderId,
        'created_at': createdAt,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocketHistoryItem &&
          id == other.id &&
          mediaId == other.mediaId &&
          url == other.url &&
          thumbUrl == other.thumbUrl &&
          caption == other.caption &&
          senderId == other.senderId &&
          createdAt == other.createdAt;

  @override
  int get hashCode =>
      Object.hash(id, mediaId, url, thumbUrl, caption, senderId, createdAt);
}

class CoupleMilestone {
  const CoupleMilestone({
    required this.id,
    required this.title,
    required this.targetDate,
    this.icon = 'heart',
    this.kind = 'countdown',
    this.isPinnedWidget = false,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;

  /// ISO date `YYYY-MM-DD`.
  final String targetDate;
  final String icon;

  /// `countdown` or `anniversary`.
  final String kind;
  final bool isPinnedWidget;
  final int createdBy;
  final int createdAt;
  final int updatedAt;

  DateTime? get parsedDate => DateTime.tryParse(targetDate);

  /// Signed days difference from today: positive = days remaining (countdown),
  /// zero = today, negative = days elapsed since date.
  int daysFromNow([DateTime? now]) {
    final target = parsedDate;
    if (target == null) return 0;
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final dest = DateTime(target.year, target.month, target.day);
    return dest.difference(today).inDays;
  }

  factory CoupleMilestone.fromJson(Map<String, dynamic> json) {
    return CoupleMilestone(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? '',
      targetDate: (json['target_date'] as String?) ?? '',
      icon: (json['icon'] as String?) ?? 'heart',
      kind: (json['kind'] as String?) ?? 'countdown',
      isPinnedWidget: (json['is_pinned_widget'] as bool?) ?? false,
      createdBy: (json['created_by'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'target_date': targetDate,
        'icon': icon,
        'kind': kind,
        'is_pinned_widget': isPinnedWidget,
        'created_by': createdBy,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  CoupleMilestone copyWith({
    String? title,
    String? targetDate,
    String? icon,
    String? kind,
    bool? isPinnedWidget,
    int? updatedAt,
  }) {
    return CoupleMilestone(
      id: id,
      title: title ?? this.title,
      targetDate: targetDate ?? this.targetDate,
      icon: icon ?? this.icon,
      kind: kind ?? this.kind,
      isPinnedWidget: isPinnedWidget ?? this.isPinnedWidget,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoupleMilestone &&
          id == other.id &&
          title == other.title &&
          targetDate == other.targetDate &&
          icon == other.icon &&
          kind == other.kind &&
          isPinnedWidget == other.isPinnedWidget &&
          createdBy == other.createdBy &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        targetDate,
        icon,
        kind,
        isPinnedWidget,
        createdBy,
        createdAt,
        updatedAt,
      );
}

class NudgePayload {
  const NudgePayload({
    required this.id,
    required this.senderId,
    required this.kind,
    required this.message,
    required this.createdAt,
  });

  final int id;
  final int senderId;
  final String kind;
  final String message;
  final int createdAt;

  factory NudgePayload.fromJson(Map<String, dynamic> json) {
    return NudgePayload(
      id: (json['id'] as num).toInt(),
      senderId: (json['sender_id'] as num).toInt(),
      kind: (json['kind'] as String?) ?? 'kangen',
      message: (json['message'] as String?) ?? '',
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender_id': senderId,
        'kind': kind,
        'message': message,
        'created_at': createdAt,
      };
}
