package storage

import "time"

// UserProfile matches contracts/openapi.yaml#/components/schemas/UserProfile.
type UserProfile struct {
	ID              int64   `json:"id"`
	Username        string  `json:"username"`
	DisplayName     string  `json:"display_name"`
	Role            string  `json:"role"`
	AvatarURL       *string `json:"avatar_url"`
	StatusPreset    string  `json:"status_preset"`
	StatusText      string  `json:"status_text"`
	IsOnline        bool    `json:"is_online"`
	LastSeenAt      int64   `json:"last_seen_at"`
	MoodEmoji       string  `json:"mood_emoji,omitempty"`
	MoodLabel       string  `json:"mood_label,omitempty"`
	MoodNote        string  `json:"mood_note,omitempty"`
	MoodUpdatedAt   int64   `json:"mood_updated_at,omitempty"`
	StatusExpiresAt *int64  `json:"status_expires_at,omitempty"`
}

// UserRecord holds internal user fields including password hash.
type UserRecord struct {
	ID              int64
	Username        string
	DisplayName     string
	PasswordHash    string
	Role            string
	AvatarMediaID   *string
	StatusPreset    string
	StatusText      string
	StatusUpdatedAt int64
	StatusExpiresAt *int64
	MoodEmoji       string
	MoodLabel       string
	MoodNote        string
	MoodUpdatedAt   int64
	LastSeenAt      int64
	CreatedAt       int64
}

// ToProfile converts a DB user record into the wire UserProfile schema.
func (u UserRecord) ToProfile(isOnline bool) UserProfile {
	var avatarURL *string
	if u.AvatarMediaID != nil && *u.AvatarMediaID != "" {
		s := "/api/media/" + *u.AvatarMediaID + "/thumb"
		avatarURL = &s
	}
	statusPreset := u.StatusPreset
	statusText := u.StatusText
	statusExpiresAt := u.StatusExpiresAt
	if statusExpiresAt != nil && *statusExpiresAt > 0 && time.Now().UnixMilli() > *statusExpiresAt {
		statusPreset = "online"
		statusText = ""
		statusExpiresAt = nil
	}
	return UserProfile{
		ID:              u.ID,
		Username:        u.Username,
		DisplayName:     u.DisplayName,
		Role:            u.Role,
		AvatarURL:       avatarURL,
		StatusPreset:    statusPreset,
		StatusText:      statusText,
		IsOnline:        isOnline,
		LastSeenAt:      u.LastSeenAt,
		MoodEmoji:       u.MoodEmoji,
		MoodLabel:       u.MoodLabel,
		MoodNote:        u.MoodNote,
		MoodUpdatedAt:   u.MoodUpdatedAt,
		StatusExpiresAt: statusExpiresAt,
	}
}

// SlotCard is the minimal public user card returned by GET /api/auth/slots.
type SlotCard struct {
	ID          int64   `json:"id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	Role        string  `json:"role"`
	AvatarURL   *string `json:"avatar_url"`
}

// Device represents an authenticated user device session.
type Device struct {
	ID                    string  `json:"id"`
	UserID                int64   `json:"user_id"`
	DeviceName            string  `json:"device_name"`
	Platform              string  `json:"platform"`
	AppVersion            string  `json:"app_version"`
	RefreshTokenHash      string  `json:"-"`
	PrevRefreshTokenHash  *string `json:"-"`
	PrevRefreshGraceUntil int64   `json:"-"`
	FCMToken              *string `json:"-"`
	HasFCMToken           bool    `json:"has_fcm_token"`
	FCMUpdatedAt          int64   `json:"fcm_updated_at"`
	LastActiveAt          int64   `json:"last_active_at"`
	ExpiresAt             int64   `json:"expires_at"`
	RevokedAt             *int64  `json:"revoked_at"`
	CreatedAt             int64   `json:"created_at"`
}

// AuthLoginResponse matches contracts/examples/rest_auth_login_response.json.
type AuthLoginResponse struct {
	AccessToken  string      `json:"access_token"`
	RefreshToken string      `json:"refresh_token"`
	ExpiresAt    int64       `json:"expires_at"`
	DeviceID     string      `json:"device_id"`
	User         UserProfile `json:"user"`
	Partner      UserProfile `json:"partner"`
}

// Channel matches contracts/openapi.yaml#/components/schemas/Channel.
type Channel struct {
	ID                string `json:"id"`
	Slug              string `json:"slug"`
	Name              string `json:"name"`
	Kind              string `json:"kind"`
	Icon              string `json:"icon"`
	Topic             string `json:"topic,omitempty"`
	IsSystem          bool   `json:"is_system"`
	Position          int    `json:"position"`
	UnreadCount       int    `json:"unread_count"`
	PartnerLastReadID int64  `json:"partner_last_read_id,omitempty"`
	CreatedAt         int64  `json:"created_at"`
}

// ChannelsListResponse matches contracts/examples/rest_channels_list_response.json.
type ChannelsListResponse struct {
	Channels []Channel `json:"channels"`
}

// ReactionSummary matches contracts/openapi.yaml#/components/schemas/ReactionSummary.
type ReactionSummary struct {
	Emoji   string  `json:"emoji"`
	UserIDs []int64 `json:"user_ids"`
}

// MediaAttachment matches contracts/openapi.yaml#/components/schemas/MediaAttachment.
type MediaAttachment struct {
	ID           string  `json:"id"`
	URL          string  `json:"url"`
	ThumbURL     *string `json:"thumb_url"`
	MimeType     string  `json:"mime_type"`
	SizeBytes    int64   `json:"size_bytes"`
	OriginalName string  `json:"original_name"`
	Width        *int    `json:"width"`
	Height       *int    `json:"height"`
	DurationMs   *int64  `json:"duration_ms"`
}

// MediaRecord represents a persisted file in media_files.
type MediaRecord struct {
	ID           string
	UploaderID   int64
	StoragePath  string
	ThumbPath    *string
	OriginalName string
	MimeType     string
	SizeBytes    int64
	SHA256       string
	Width        *int
	Height       *int
	DurationMs   *int64
	CreatedAt    int64
}

// ToAttachment converts MediaRecord to wire MediaAttachment.
func (m MediaRecord) ToAttachment() MediaAttachment {
	var thumbURL *string
	if m.ThumbPath != nil && *m.ThumbPath != "" {
		s := "/api/media/" + m.ID + "/thumb"
		thumbURL = &s
	}
	return MediaAttachment{
		ID:           m.ID,
		URL:          "/api/media/" + m.ID,
		ThumbURL:     thumbURL,
		MimeType:     m.MimeType,
		SizeBytes:    m.SizeBytes,
		OriginalName: m.OriginalName,
		Width:        m.Width,
		Height:       m.Height,
		DurationMs:   m.DurationMs,
	}
}

// Message matches contracts/examples/rest_message_response.json.
type Message struct {
	ID             int64             `json:"id"`
	ChannelID      string            `json:"channel_id"`
	SenderID       int64             `json:"sender_id"`
	ReplyToID      *int64            `json:"reply_to_id"`
	Kind           string            `json:"kind"`
	Body           string            `json:"body"`
	Media          *MediaAttachment  `json:"media"`
	SecondaryMedia *MediaAttachment  `json:"secondary_media,omitempty"`
	AlbumID        *int64            `json:"album_id,omitempty"`
	IsPinned       bool              `json:"is_pinned"`
	Reactions      []ReactionSummary `json:"reactions"`
	CreatedAt      int64             `json:"created_at"`
	EditedAt       *int64            `json:"edited_at"`
}

// MemoryAlbum represents a curated photo/moment album in # memori.
type MemoryAlbum struct {
	ID           int64   `json:"id"`
	Title        string  `json:"title"`
	CoverMediaID *string `json:"cover_media_id"`
	CoverURL     *string `json:"cover_url"`
	ItemCount    int     `json:"item_count"`
	CreatedBy    int64   `json:"created_by"`
	CreatedAt    int64   `json:"created_at"`
	UpdatedAt    int64   `json:"updated_at"`
}

// LocketHistoryItem represents a past or current Locket photo sent to the partner's widget.
type LocketHistoryItem struct {
	ID                int64   `json:"id"`
	MediaID           string  `json:"media_id"`
	URL               string  `json:"url"`
	ThumbURL          *string `json:"thumb_url"`
	SecondaryMediaID  string  `json:"secondary_media_id,omitempty"`
	SecondaryURL      string  `json:"secondary_url,omitempty"`
	SecondaryThumbURL *string `json:"secondary_thumb_url,omitempty"`
	Caption           string  `json:"caption"`
	SenderID          int64   `json:"sender_id"`
	CreatedAt         int64   `json:"created_at"`
}

// CoupleMilestone represents a special countdown or anniversary event (v1.2.0).
type CoupleMilestone struct {
	ID             int64  `json:"id"`
	Title          string `json:"title"`
	TargetDate     string `json:"target_date"`
	Icon           string `json:"icon"`
	Kind           string `json:"kind"`
	IsPinnedWidget bool   `json:"is_pinned_widget"`
	CreatedBy      int64  `json:"created_by"`
	CreatedAt      int64  `json:"created_at"`
	UpdatedAt      int64  `json:"updated_at"`
}

// WatchlistItem matches contracts/openapi.yaml#/components/schemas/WatchlistItem.
type WatchlistItem struct {
	ID         int64  `json:"id"`
	Title      string `json:"title"`
	SourceKind string `json:"source_kind"`
	SourceURL  string `json:"source_url"`
	Status     string `json:"status"`
	AddedBy    int64  `json:"added_by"`
	Rating     *int   `json:"rating"`
	Note       string `json:"note"`
	CreatedAt  int64  `json:"created_at"`
	UpdatedAt  int64  `json:"updated_at"`
}

// ChecklistItem matches contracts/openapi.yaml#/components/schemas/ChecklistItem.
type ChecklistItem struct {
	ID        int64  `json:"id"`
	Title     string `json:"title"`
	IsDone    bool   `json:"is_done"`
	CreatedBy int64  `json:"created_by"`
	UpdatedAt int64  `json:"updated_at"`
}

// LocketPhoto matches contracts/openapi.yaml#/components/schemas/LocketPhoto.
type LocketPhoto struct {
	MediaID           string  `json:"media_id"`
	URL               string  `json:"url"`
	ThumbURL          *string `json:"thumb_url"`
	SecondaryMediaID  string  `json:"secondary_media_id,omitempty"`
	SecondaryURL      string  `json:"secondary_url,omitempty"`
	SecondaryThumbURL *string `json:"secondary_thumb_url,omitempty"`
	Caption           string  `json:"caption"`
	SenderID          int64   `json:"sender_id"`
	SentAt            int64   `json:"sent_at"`
}

// LocketStreak represents the interactive daily dual-sender Locket streak (v1.4.0).
type LocketStreak struct {
	CurrentDays     int    `json:"current_days"`
	BestDays        int    `json:"best_days"`
	User1SentToday  bool   `json:"user1_sent_today"`
	User2SentToday  bool   `json:"user2_sent_today"`
	Last7Days       []bool `json:"last_7_days"`
	Tier            string `json:"tier"`
	FreezeLeft      int    `json:"freeze_left"`
	TotalPhotos     int    `json:"total_photos"`
	UsedFreezeToday bool   `json:"used_freeze_today,omitempty"`
}

// WidgetSnapshotResponse matches contracts/examples/rest_widget_snapshot_response.json.
type WidgetSnapshotResponse struct {
	Partner         UserProfile   `json:"partner"`
	InVoiceRoom     bool          `json:"in_voice_room"`
	PinnedNote      string        `json:"pinned_note"`
	PinnedNoteBy    *int64        `json:"pinned_note_by"`
	AnniversaryDate *string       `json:"anniversary_date"`
	DayCount        int           `json:"day_count"`
	NextMeetupAt    *int64        `json:"next_meetup_at"`
	NextMeetupLabel string        `json:"next_meetup_label"`
	LocketPhoto     *LocketPhoto  `json:"locket_photo"`
	LocketStreak    *LocketStreak `json:"locket_streak,omitempty"`
	UpdatedAt       int64         `json:"updated_at"`
}

// Nudge represents a persisted gentle "Kangen" nudge event.
type Nudge struct {
	ID        int64  `json:"id"`
	SenderID  int64  `json:"sender_id"`
	Kind      string `json:"kind"`
	Message   string `json:"message"`
	CreatedAt int64  `json:"created_at"`
}

// ReleaseRecord represents a stored app release artifact.
type ReleaseRecord struct {
	ID           string `json:"id"`
	Platform     string `json:"platform"`
	Version      string `json:"version"`
	VersionCode  int    `json:"version_code"`
	Mandatory    bool   `json:"mandatory"`
	ReleaseNotes string `json:"release_notes"`
	FilePath     string `json:"-"`
	FileName     string `json:"file_name"`
	SizeBytes    int64  `json:"size_bytes"`
	SHA256       string `json:"sha256"`
	CreatedAt    int64  `json:"published_at"`
}

// ReleaseLatestResponse matches contracts/examples/rest_release_latest_response.json.
type ReleaseLatestResponse struct {
	UpdateAvailable bool   `json:"update_available"`
	ID              string `json:"id,omitempty"`
	Platform        string `json:"platform"`
	Version         string `json:"version,omitempty"`
	VersionCode     int    `json:"version_code,omitempty"`
	Mandatory       bool   `json:"mandatory"`
	ReleaseNotes    string `json:"release_notes,omitempty"`
	FileName        string `json:"file_name,omitempty"`
	SizeBytes       int64  `json:"size_bytes,omitempty"`
	SHA256          string `json:"sha256,omitempty"`
	DownloadURL     string `json:"download_url,omitempty"`
	PublishedAt     int64  `json:"published_at,omitempty"`
}

// CoupleMeta holds singleton couple metadata row.
type CoupleMeta struct {
	AnniversaryDate        *string
	NextMeetupAt           *int64
	NextMeetupLabel        string
	PinnedNote             string
	PinnedNoteBy           *int64
	PinnedNoteAt           *int64
	LocketMediaID          *string
	LocketSecondaryMediaID *string
	LocketCaption          string
	LocketSenderID         *int64
	LocketSentAt           *int64
	UpdatedAt              int64
}
