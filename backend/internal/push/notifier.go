package push

import (
	"context"
	"log/slog"
	"os"
	"strings"

	"ridhotasa/backend/internal/storage"
)

// CallPushPayload wakes a sleeping Android device for an incoming voice/video/nobar call.
type CallPushPayload struct {
	CallID     string
	CallerID   int64
	CallerName string
	CallMode   string // voice | video | nobar
	SentAtMs   int64
}

// CallCancelPayload stops ringing on Android if caller cancels or another device answers.
type CallCancelPayload struct {
	CallID string
	Reason string // hangup | answered_elsewhere | canceled | timeout
}

// ChatPushPayload delivers a chat notification when partner is offline/backgrounded.
type ChatPushPayload struct {
	ChannelID  string
	SenderName string
	Preview    string
	SentAtMs   int64
}

// NudgePushPayload delivers a warm "Kangen" poke wake-up push.
type NudgePushPayload struct {
	NudgeID    int64
	SenderName string
	Kind       string
	Message    string
	SentAtMs   int64
}

// WidgetSyncPayload pushes status/note/locket photo updates to refresh the Android home widget.
type WidgetSyncPayload struct {
	StatusPreset  string
	StatusText    string
	PinnedNote    string
	LocketMediaID string
	UpdatedAtMs   int64
}

// LocketPushPayload notifies the partner with a dedicated high-priority Locket photo push (v1.2.0+).
type LocketPushPayload struct {
	MediaID           string
	URL               string
	ThumbURL          string
	SecondaryMediaID  string
	SecondaryThumbURL string
	Caption           string
	SenderName        string
	SentAtMs          int64
}

// BeRealPromptPayload notifies the partner to snap a dual-camera BeReal moment (v1.3.0).
type BeRealPromptPayload struct {
	SenderID   int64
	SenderName string
	Message    string
	ExpiresAt  int64
	CreatedAt  int64
}

// Notifier dispatches push wake-ups (FCM HTTP v1 in prod, NoopNotifier in local dev).
type Notifier interface {
	SendIncomingCall(ctx context.Context, targetUserID int64, p CallPushPayload) error
	SendCallCancel(ctx context.Context, targetUserID int64, p CallCancelPayload) error
	SendChatMessage(ctx context.Context, targetUserID int64, p ChatPushPayload) error
	SendNudge(ctx context.Context, targetUserID int64, p NudgePushPayload) error
	SendWidgetSync(ctx context.Context, targetUserID int64, p WidgetSyncPayload) error
	SendLocketPhoto(ctx context.Context, targetUserID int64, p LocketPushPayload) error
	SendBeRealPrompt(ctx context.Context, targetUserID int64, p BeRealPromptPayload) error
	Mode() string
}

// NewNotifier returns an FCMNotifier when credentialsFile exists and is valid,
// or gracefully falls back to NoopNotifier with zero error during local dev.
func NewNotifier(store *storage.Store, credentialsFile string, logger *slog.Logger) (Notifier, error) {
	if logger == nil {
		logger = slog.Default()
	}
	credentialsFile = strings.TrimSpace(credentialsFile)
	if credentialsFile == "" {
		logger.Info("FCM_CREDENTIALS_FILE not configured; using NoopNotifier fallback")
		return NewNoopNotifier(logger), nil
	}
	if _, err := os.Stat(credentialsFile); err != nil {
		logger.Warn("FCM credentials file missing; falling back to NoopNotifier", "path", credentialsFile, "err", err)
		return NewNoopNotifier(logger), nil
	}
	fcm, err := NewFCMNotifier(store, credentialsFile, logger)
	if err != nil {
		return nil, err
	}
	logger.Info("FCM HTTP v1 notifier initialized", "project_id", fcm.projectID)
	return fcm, nil
}
