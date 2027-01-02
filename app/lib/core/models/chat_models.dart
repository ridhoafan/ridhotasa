/// Channel, chat message, media attachment, watchlist, and checklist models.
library;

class Channel {
  const Channel({
    required this.id,
    required this.slug,
    required this.name,
    required this.kind,
    required this.icon,
    this.topic = '',
    required this.isSystem,
    required this.position,
    this.unreadCount = 0,
    this.partnerLastReadId = 0,
    required this.createdAt,
  });

  final String id;
  final String slug;
  final String name;
  final String kind;
  final String icon;
  final String topic;
  final bool isSystem;
  final int position;
  final int unreadCount;
  final int partnerLastReadId;
  final int createdAt;

  factory Channel.fromJson(Map<String, dynamic> json) {
    return Channel(
      id: json['id'] as String,
      slug: (json['slug'] as String?) ?? (json['id'] as String),
      name: json['name'] as String,
      kind: (json['kind'] as String?) ?? 'chat',
      icon: (json['icon'] as String?) ?? 'chat_bubble',
      topic: (json['topic'] as String?) ?? '',
      isSystem: (json['is_system'] as bool?) ?? false,
      position: (json['position'] as num?)?.toInt() ?? 0,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      partnerLastReadId: (json['partner_last_read_id'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'name': name,
        'kind': kind,
        'icon': icon,
        if (topic.isNotEmpty) 'topic': topic,
        'is_system': isSystem,
        'position': position,
        'unread_count': unreadCount,
        if (partnerLastReadId > 0) 'partner_last_read_id': partnerLastReadId,
        'created_at': createdAt,
      };

  Channel copyWith({
    String? id,
    String? slug,
    String? name,
    String? kind,
    String? icon,
    String? topic,
    bool? isSystem,
    int? position,
    int? unreadCount,
    int? partnerLastReadId,
    int? createdAt,
  }) {
    return Channel(
      id: id ?? this.id,
      slug: slug ?? this.slug,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      icon: icon ?? this.icon,
      topic: topic ?? this.topic,
      isSystem: isSystem ?? this.isSystem,
      position: position ?? this.position,
      unreadCount: unreadCount ?? this.unreadCount,
      partnerLastReadId: partnerLastReadId ?? this.partnerLastReadId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Channel &&
          id == other.id &&
          slug == other.slug &&
          name == other.name &&
          kind == other.kind &&
          icon == other.icon &&
          topic == other.topic &&
          isSystem == other.isSystem &&
          position == other.position &&
          unreadCount == other.unreadCount &&
          partnerLastReadId == other.partnerLastReadId &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
        id,
        slug,
        name,
        kind,
        icon,
        topic,
        isSystem,
        position,
        unreadCount,
        partnerLastReadId,
        createdAt,
      );
}

class ChannelsListResponse {
  const ChannelsListResponse({required this.channels});

  final List<Channel> channels;

  factory ChannelsListResponse.fromJson(Map<String, dynamic> json) {
    final list = (json['channels'] as List<dynamic>? ?? const [])
        .map((e) => Channel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    return ChannelsListResponse(channels: list);
  }

  Map<String, dynamic> toJson() => {
        'channels': channels.map((c) => c.toJson()).toList(growable: false),
      };
}

class ReactionSummary {
  const ReactionSummary({
    required this.emoji,
    required this.userIds,
  });

  final String emoji;
  final List<int> userIds;

  factory ReactionSummary.fromJson(Map<String, dynamic> json) {
    return ReactionSummary(
      emoji: json['emoji'] as String,
      userIds: (json['user_ids'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
        'emoji': emoji,
        'user_ids': userIds,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ReactionSummary || emoji != other.emoji) return false;
    if (userIds.length != other.userIds.length) return false;
    for (var i = 0; i < userIds.length; i++) {
      if (userIds[i] != other.userIds[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(emoji, Object.hashAll(userIds));
}

class MediaAttachment {
  const MediaAttachment({
    required this.id,
    required this.url,
    this.thumbUrl,
    required this.mimeType,
    required this.sizeBytes,
    required this.originalName,
    this.width,
    this.height,
    this.durationMs,
  });

  final String id;
  final String url;
  final String? thumbUrl;
  final String mimeType;
  final int sizeBytes;
  final String originalName;
  final int? width;
  final int? height;
  final int? durationMs;

  factory MediaAttachment.fromJson(Map<String, dynamic> json) {
    return MediaAttachment(
      id: json['id'] as String,
      url: json['url'] as String,
      thumbUrl: json['thumb_url'] as String?,
      mimeType: (json['mime_type'] as String?) ?? 'application/octet-stream',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      originalName: (json['original_name'] as String?) ?? '',
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      durationMs: (json['duration_ms'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'thumb_url': thumbUrl,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
        'original_name': originalName,
        'width': width,
        'height': height,
        'duration_ms': durationMs,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaAttachment &&
          id == other.id &&
          url == other.url &&
          thumbUrl == other.thumbUrl &&
          mimeType == other.mimeType &&
          sizeBytes == other.sizeBytes &&
          originalName == other.originalName &&
          width == other.width &&
          height == other.height &&
          durationMs == other.durationMs;

  @override
  int get hashCode => Object.hash(
        id,
        url,
        thumbUrl,
        mimeType,
        sizeBytes,
        originalName,
        width,
        height,
        durationMs,
      );
}

class Message {
  const Message({
    required this.id,
    required this.channelId,
    required this.senderId,
    this.replyToId,
    this.albumId,
    required this.kind,
    required this.body,
    this.media,
    this.secondaryMedia,
    required this.isPinned,
    required this.reactions,
    required this.createdAt,
    this.editedAt,
  });

  final int id;
  final String channelId;
  final int senderId;
  final int? replyToId;
  final int? albumId;
  final String kind;
  final String body;
  final MediaAttachment? media;
  final MediaAttachment? secondaryMedia;
  final bool isPinned;
  final List<ReactionSummary> reactions;
  final int createdAt;
  final int? editedAt;

  bool get isBeReal => media != null && secondaryMedia != null;

  factory Message.fromJson(Map<String, dynamic> json) {
    final mediaJson = json['media'];
    final secondaryMediaJson = json['secondary_media'];
    return Message(
      id: (json['id'] as num).toInt(),
      channelId: json['channel_id'] as String,
      senderId: (json['sender_id'] as num).toInt(),
      replyToId: (json['reply_to_id'] as num?)?.toInt(),
      albumId: (json['album_id'] as num?)?.toInt(),
      kind: (json['kind'] as String?) ?? 'text',
      body: (json['body'] as String?) ?? '',
      media: mediaJson is Map<String, dynamic>
          ? MediaAttachment.fromJson(mediaJson)
          : null,
      secondaryMedia: secondaryMediaJson is Map<String, dynamic>
          ? MediaAttachment.fromJson(secondaryMediaJson)
          : null,
      isPinned: (json['is_pinned'] as bool?) ?? false,
      reactions: (json['reactions'] as List<dynamic>? ?? const [])
          .map((e) => ReactionSummary.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
      editedAt: (json['edited_at'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'channel_id': channelId,
        'sender_id': senderId,
        'reply_to_id': replyToId,
        if (albumId != null) 'album_id': albumId,
        'kind': kind,
        'body': body,
        'media': media?.toJson(),
        if (secondaryMedia != null) 'secondary_media': secondaryMedia!.toJson(),
        'is_pinned': isPinned,
        'reactions': reactions.map((r) => r.toJson()).toList(growable: false),
        'created_at': createdAt,
        'edited_at': editedAt,
      };

  Message copyWith({
    String? body,
    bool? isPinned,
    List<ReactionSummary>? reactions,
    int? editedAt,
    Object? albumId = _msgSentinel,
    Object? secondaryMedia = _msgSentinel,
  }) {
    return Message(
      id: id,
      channelId: channelId,
      senderId: senderId,
      replyToId: replyToId,
      albumId: identical(albumId, _msgSentinel)
          ? this.albumId
          : albumId as int?,
      kind: kind,
      body: body ?? this.body,
      media: media,
      secondaryMedia: identical(secondaryMedia, _msgSentinel)
          ? this.secondaryMedia
          : secondaryMedia as MediaAttachment?,
      isPinned: isPinned ?? this.isPinned,
      reactions: reactions ?? this.reactions,
      createdAt: createdAt,
      editedAt: editedAt ?? this.editedAt,
    );
  }
}

const Object _msgSentinel = Object();

class MemoryAlbum {
  const MemoryAlbum({
    required this.id,
    required this.title,
    this.coverMediaId,
    this.coverUrl,
    this.coverThumbUrl,
    this.itemCount = 0,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final String? coverMediaId;
  final String? coverUrl;
  final String? coverThumbUrl;
  final int itemCount;
  final int createdBy;
  final int createdAt;
  final int updatedAt;

  factory MemoryAlbum.fromJson(Map<String, dynamic> json) {
    final coverMediaId = json['cover_media_id'] as String?;
    return MemoryAlbum(
      id: (json['id'] as num).toInt(),
      title: (json['title'] as String?) ?? '',
      coverMediaId: coverMediaId,
      coverUrl: (json['cover_url'] as String?) ??
          (coverMediaId != null && coverMediaId.isNotEmpty
              ? '/api/media/$coverMediaId'
              : null),
      coverThumbUrl: (json['cover_thumb_url'] as String?) ??
          (coverMediaId != null && coverMediaId.isNotEmpty
              ? '/api/media/$coverMediaId/thumb'
              : null),
      itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
      createdBy: (json['created_by'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'cover_media_id': coverMediaId,
        if (coverUrl != null) 'cover_url': coverUrl,
        if (coverThumbUrl != null) 'cover_thumb_url': coverThumbUrl,
        'item_count': itemCount,
        'created_by': createdBy,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  MemoryAlbum copyWith({
    String? title,
    Object? coverMediaId = _msgSentinel,
    Object? coverUrl = _msgSentinel,
    Object? coverThumbUrl = _msgSentinel,
    int? itemCount,
    int? updatedAt,
  }) {
    return MemoryAlbum(
      id: id,
      title: title ?? this.title,
      coverMediaId: identical(coverMediaId, _msgSentinel)
          ? this.coverMediaId
          : coverMediaId as String?,
      coverUrl: identical(coverUrl, _msgSentinel)
          ? this.coverUrl
          : coverUrl as String?,
      coverThumbUrl: identical(coverThumbUrl, _msgSentinel)
          ? this.coverThumbUrl
          : coverThumbUrl as String?,
      itemCount: itemCount ?? this.itemCount,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MemoryAlbum &&
          id == other.id &&
          title == other.title &&
          coverMediaId == other.coverMediaId &&
          itemCount == other.itemCount &&
          createdBy == other.createdBy &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        coverMediaId,
        itemCount,
        createdBy,
        createdAt,
        updatedAt,
      );
}

class WatchlistItem {
  const WatchlistItem({
    required this.id,
    required this.title,
    required this.sourceKind,
    this.sourceUrl = '',
    required this.status,
    required this.addedBy,
    this.rating,
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final String sourceKind;
  final String sourceUrl;
  final String status;
  final int addedBy;
  final int? rating;
  final String note;
  final int createdAt;
  final int updatedAt;

  factory WatchlistItem.fromJson(Map<String, dynamic> json) {
    return WatchlistItem(
      id: (json['id'] as num).toInt(),
      title: json['title'] as String,
      sourceKind: (json['source_kind'] as String?) ?? 'other',
      sourceUrl: (json['source_url'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'to_watch',
      addedBy: (json['added_by'] as num).toInt(),
      rating: (json['rating'] as num?)?.toInt(),
      note: (json['note'] as String?) ?? '',
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'source_kind': sourceKind,
        'source_url': sourceUrl,
        'status': status,
        'added_by': addedBy,
        'rating': rating,
        'note': note,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.title,
    required this.isDone,
    required this.createdBy,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final bool isDone;
  final int createdBy;
  final int updatedAt;

  factory ChecklistItem.fromJson(Map<String, dynamic> json) {
    return ChecklistItem(
      id: (json['id'] as num).toInt(),
      title: json['title'] as String,
      isDone: (json['is_done'] as bool?) ?? false,
      createdBy: (json['created_by'] as num).toInt(),
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'is_done': isDone,
        'created_by': createdBy,
        'updated_at': updatedAt,
      };
}
