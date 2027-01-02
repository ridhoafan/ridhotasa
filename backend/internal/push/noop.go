package push

import (
	"context"
	"log/slog"
	"strconv"
	"sync"
	"time"
)

// RecordedPush captures a push payload sent through NoopNotifier for tests and dev inspection.
type RecordedPush struct {
	TargetUserID int64             `json:"target_user_id"`
	Type         string            `json:"type"`
	TTL          string            `json:"ttl"`
	Data         map[string]string `json:"data"`
	SentAt       int64             `json:"sent_at"`
}

// NoopNotifier logs push payloads cleanly and keeps a bounded ring buffer in memory.
type NoopNotifier struct {
	logger *slog.Logger
	mu     sync.Mutex
	items  []RecordedPush
	maxLen int
}

// NewNoopNotifier creates a local-dev / test notifier that never requires Firebase credentials.
func NewNoopNotifier(logger *slog.Logger) *NoopNotifier {
	if logger == nil {
		logger = slog.Default()
	}
	return &NoopNotifier{
		logger: logger,
		maxLen: 50,
	}
}

func (n *NoopNotifier) Mode() string { return "noop" }

func (n *NoopNotifier) SendIncomingCall(_ context.Context, targetUserID int64, p CallPushPayload) error {
	return n.record(targetUserID, "incoming_call", "30s", map[string]string{
		"type":        "incoming_call",
		"call_id":     p.CallID,
		"caller_id":   strconv.FormatInt(p.CallerID, 10),
		"caller_name": p.CallerName,
		"call_mode":   p.CallMode,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (n *NoopNotifier) SendCallCancel(_ context.Context, targetUserID int64, p CallCancelPayload) error {
	return n.record(targetUserID, "call_cancel", "30s", map[string]string{
		"type":    "call_cancel",
		"call_id": p.CallID,
		"reason":  p.Reason,
	})
}

func (n *NoopNotifier) SendChatMessage(_ context.Context, targetUserID int64, p ChatPushPayload) error {
	return n.record(targetUserID, "chat_message", "300s", map[string]string{
		"type":        "chat_message",
		"channel_id":  p.ChannelID,
		"sender_name": p.SenderName,
		"preview":     p.Preview,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (n *NoopNotifier) SendNudge(_ context.Context, targetUserID int64, p NudgePushPayload) error {
	return n.record(targetUserID, "nudge", "300s", map[string]string{
		"type":        "nudge",
		"nudge_id":    strconv.FormatInt(p.NudgeID, 10),
		"sender_name": p.SenderName,
		"kind":        p.Kind,
		"message":     p.Message,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (n *NoopNotifier) SendWidgetSync(_ context.Context, targetUserID int64, p WidgetSyncPayload) error {
	return n.record(targetUserID, "widget_sync", "3600s", map[string]string{
		"type":            "widget_sync",
		"status_preset":   p.StatusPreset,
		"status_text":     p.StatusText,
		"pinned_note":     p.PinnedNote,
		"locket_media_id": p.LocketMediaID,
		"updated_at_ms":   strconv.FormatInt(p.UpdatedAtMs, 10),
	})
}

func (n *NoopNotifier) SendLocketPhoto(_ context.Context, targetUserID int64, p LocketPushPayload) error {
	data := map[string]string{
		"type":        "locket_photo",
		"media_id":    p.MediaID,
		"url":         p.URL,
		"thumb_url":   p.ThumbURL,
		"caption":     p.Caption,
		"sender_name": p.SenderName,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	}
	if p.SecondaryMediaID != "" {
		data["secondary_media_id"] = p.SecondaryMediaID
		data["secondary_thumb_url"] = p.SecondaryThumbURL
	}
	return n.record(targetUserID, "locket_photo", "3600s", data)
}

func (n *NoopNotifier) SendBeRealPrompt(_ context.Context, targetUserID int64, p BeRealPromptPayload) error {
	return n.record(targetUserID, "bereal_prompt", "180s", map[string]string{
		"type":        "bereal_prompt",
		"sender_id":   strconv.FormatInt(p.SenderID, 10),
		"sender_name": p.SenderName,
		"message":     p.Message,
		"expires_at":  strconv.FormatInt(p.ExpiresAt, 10),
		"created_at":  strconv.FormatInt(p.CreatedAt, 10),
	})
}

func (n *NoopNotifier) record(targetUserID int64, pushType, ttl string, data map[string]string) error {
	entry := RecordedPush{
		TargetUserID: targetUserID,
		Type:         pushType,
		TTL:          ttl,
		Data:         data,
		SentAt:       time.Now().UnixMilli(),
	}
	n.mu.Lock()
	if len(n.items) >= n.maxLen {
		n.items = append(n.items[1:], entry)
	} else {
		n.items = append(n.items, entry)
	}
	n.mu.Unlock()

	n.logger.Info("noop push dispatched",
		"target_user_id", targetUserID,
		"type", pushType,
		"ttl", ttl,
		"data", data,
	)
	return nil
}

// Recorded returns a copy of the most recently dispatched noop pushes (for unit tests).
func (n *NoopNotifier) Recorded() []RecordedPush {
	n.mu.Lock()
	defer n.mu.Unlock()
	out := make([]RecordedPush, len(n.items))
	copy(out, n.items)
	return out
}
