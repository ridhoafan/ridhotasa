package ws

import (
	"encoding/json"

	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/syncengine"
)

const ProtocolVersion = 1

// Envelope is the standard v1 WebSocket wire frame matching contracts/ws-signaling.md.
type Envelope struct {
	V       int             `json:"v"`
	Type    string          `json:"type"`
	ID      string          `json:"id,omitempty"`
	Ts      int64           `json:"ts"`
	Payload json.RawMessage `json:"payload"`
}

// OutgoingEnvelope is used when marshaling typed payloads into a v1 WS frame.
type OutgoingEnvelope struct {
	V       int    `json:"v"`
	Type    string `json:"type"`
	ID      string `json:"id,omitempty"`
	Ts      int64  `json:"ts"`
	Payload any    `json:"payload"`
}

// UserProfile matches contracts/openapi.yaml UserProfile & ws_state_snapshot.json.
type UserProfile struct {
	ID              int     `json:"id"`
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

// StateSnapshotPayload matches contracts/examples/ws_state_snapshot.json.
type StateSnapshotPayload struct {
	Self       UserProfile              `json:"self"`
	Partner    UserProfile              `json:"partner"`
	Room       rtc.RoomState            `json:"room"`
	ActiveRing *rtc.CallIncomingPayload `json:"active_ring"`
	Sync       syncengine.State         `json:"sync"`
	ICEConfig  rtc.ICEConfigResponse    `json:"ice_config"`
	Widget     any                      `json:"widget,omitempty"`
}

// SessionResumePayload is sent by clients on reconnect/resume.
type SessionResumePayload struct {
	DeviceID string `json:"device_id"`
}

// ClockPingPayload is sent by clients for NTP-like clock offset & RTT measurement.
type ClockPingPayload struct {
	ClientSendMs int64 `json:"client_send_ms"`
}

// ClockPongPayload is the server response to clock.ping.
type ClockPongPayload struct {
	ClientSendMs int64 `json:"client_send_ms"`
	ServerRecvMs int64 `json:"server_recv_ms"`
	ServerSendMs int64 `json:"server_send_ms"`
}

// SystemShutdownPayload is broadcast before graceful server shutdown.
type SystemShutdownPayload struct {
	Reason           string `json:"reason"`
	ReconnectAfterMs int64  `json:"reconnect_after_ms"`
}

// ErrorPayload is sent on protocol or authorization errors.
type ErrorPayload struct {
	Code    string `json:"code"`
	Message string `json:"message"`
	RefID   string `json:"ref_id,omitempty"`
}

// PresenceUpdatePayload is sent by clients on presence.update.
type PresenceUpdatePayload struct {
	StatusPreset string `json:"status_preset"`
	StatusText   string `json:"status_text"`
}

// PresenceChangedPayload is broadcast on presence.changed.
type PresenceChangedPayload struct {
	UserID       int    `json:"user_id"`
	IsOnline     bool   `json:"is_online"`
	StatusPreset string `json:"status_preset"`
	StatusText   string `json:"status_text"`
	LastSeenAt   int64  `json:"last_seen_at"`
}

// NudgeSendPayload is sent by clients on nudge.send.
type NudgeSendPayload struct {
	Kind    string `json:"kind"`
	Message string `json:"message"`
}

// NudgeReceivedPayload matches contracts/examples/ws_nudge_received.json.
type NudgeReceivedPayload struct {
	ID        int64  `json:"id"`
	SenderID  int    `json:"sender_id"`
	Kind      string `json:"kind"`
	Message   string `json:"message"`
	CreatedAt int64  `json:"created_at"`
}

// NobarReactionPayload is relayed on nobar.reaction.
type NobarReactionPayload struct {
	SenderID int    `json:"sender_id"`
	Emoji    string `json:"emoji"`
}

// ChatTypingPayload is relayed on chat.typing.
type ChatTypingPayload struct {
	ChannelID string `json:"channel_id"`
	UserID    int    `json:"user_id"`
	IsTyping  bool   `json:"is_typing"`
}

// ChatReadPayload is relayed on chat.read.
type ChatReadPayload struct {
	ChannelID     string `json:"channel_id"`
	UserID        int    `json:"user_id"`
	LastMessageID int64  `json:"last_message_id"`
}

// TelemetrySubscribePayload toggles opt-in 1Hz telemetry.server_stats push.
type TelemetrySubscribePayload struct {
	Enabled bool `json:"enabled"`
}
