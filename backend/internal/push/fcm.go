package push

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"time"

	"golang.org/x/oauth2/jwt"

	"ridhotasa/backend/internal/storage"
)

const (
	fcmScope        = "https://www.googleapis.com/auth/firebase.messaging"
	defaultTokenURL = "https://oauth2.googleapis.com/token"
)

type serviceAccountJSON struct {
	ProjectID    string `json:"project_id"`
	ClientEmail  string `json:"client_email"`
	PrivateKey   string `json:"private_key"`
	PrivateKeyID string `json:"private_key_id"`
	TokenURI     string `json:"token_uri"`
}

type fcmRequest struct {
	Message fcmMessage `json:"message"`
}

type fcmMessage struct {
	Token   string            `json:"token"`
	Data    map[string]string `json:"data"`
	Android *fcmAndroidConfig `json:"android,omitempty"`
}

type fcmAndroidConfig struct {
	Priority string `json:"priority"`
	TTL      string `json:"ttl,omitempty"`
}

type fcmErrorEnvelope struct {
	Error struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
		Status  string `json:"status"`
		Details []struct {
			ErrorCode string `json:"errorCode"`
		} `json:"details"`
	} `json:"error"`
}

// FCMNotifier sends direct FCM HTTP v1 high-priority Android data messages via golang.org/x/oauth2.
type FCMNotifier struct {
	store      *storage.Store
	projectID  string
	httpClient *http.Client
	endpoint   string
	logger     *slog.Logger
}

// NewFCMNotifier reads a Google service account JSON file and builds an OAuth2-authenticated HTTP client.
func NewFCMNotifier(store *storage.Store, credentialsFile string, logger *slog.Logger) (*FCMNotifier, error) {
	raw, err := os.ReadFile(credentialsFile)
	if err != nil {
		return nil, fmt.Errorf("read fcm credentials: %w", err)
	}
	var sa serviceAccountJSON
	if err := json.Unmarshal(raw, &sa); err != nil || sa.ProjectID == "" || sa.ClientEmail == "" || sa.PrivateKey == "" {
		return nil, fmt.Errorf("parse service account json: missing project_id, client_email, or private_key")
	}
	tokenURL := sa.TokenURI
	if tokenURL == "" {
		tokenURL = defaultTokenURL
	}
	conf := &jwt.Config{
		Email:        sa.ClientEmail,
		PrivateKey:   []byte(sa.PrivateKey),
		PrivateKeyID: sa.PrivateKeyID,
		Scopes:       []string{fcmScope},
		TokenURL:     tokenURL,
	}
	client := conf.Client(context.Background())
	client.Timeout = 10 * time.Second
	if logger == nil {
		logger = slog.Default()
	}
	return &FCMNotifier{
		store:      store,
		projectID:  sa.ProjectID,
		httpClient: client,
		endpoint:   fmt.Sprintf("https://fcm.googleapis.com/v1/projects/%s/messages:send", sa.ProjectID),
		logger:     logger,
	}, nil
}

func (f *FCMNotifier) Mode() string { return "fcm" }

func (f *FCMNotifier) SendIncomingCall(ctx context.Context, targetUserID int64, p CallPushPayload) error {
	return f.sendToUser(ctx, targetUserID, "30s", map[string]string{
		"type":        "incoming_call",
		"call_id":     p.CallID,
		"caller_id":   strconv.FormatInt(p.CallerID, 10),
		"caller_name": p.CallerName,
		"call_mode":   p.CallMode,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (f *FCMNotifier) SendCallCancel(ctx context.Context, targetUserID int64, p CallCancelPayload) error {
	return f.sendToUser(ctx, targetUserID, "30s", map[string]string{
		"type":    "call_cancel",
		"call_id": p.CallID,
		"reason":  p.Reason,
	})
}

func (f *FCMNotifier) SendChatMessage(ctx context.Context, targetUserID int64, p ChatPushPayload) error {
	return f.sendToUser(ctx, targetUserID, "300s", map[string]string{
		"type":        "chat_message",
		"channel_id":  p.ChannelID,
		"sender_name": p.SenderName,
		"preview":     p.Preview,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (f *FCMNotifier) SendNudge(ctx context.Context, targetUserID int64, p NudgePushPayload) error {
	return f.sendToUser(ctx, targetUserID, "300s", map[string]string{
		"type":        "nudge",
		"nudge_id":    strconv.FormatInt(p.NudgeID, 10),
		"sender_name": p.SenderName,
		"kind":        p.Kind,
		"message":     p.Message,
		"sent_at_ms":  strconv.FormatInt(p.SentAtMs, 10),
	})
}

func (f *FCMNotifier) SendWidgetSync(ctx context.Context, targetUserID int64, p WidgetSyncPayload) error {
	return f.sendToUser(ctx, targetUserID, "3600s", map[string]string{
		"type":            "widget_sync",
		"status_preset":   p.StatusPreset,
		"status_text":     p.StatusText,
		"pinned_note":     p.PinnedNote,
		"locket_media_id": p.LocketMediaID,
		"updated_at_ms":   strconv.FormatInt(p.UpdatedAtMs, 10),
	})
}

func (f *FCMNotifier) SendLocketPhoto(ctx context.Context, targetUserID int64, p LocketPushPayload) error {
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
	return f.sendToUser(ctx, targetUserID, "3600s", data)
}

func (f *FCMNotifier) SendBeRealPrompt(ctx context.Context, targetUserID int64, p BeRealPromptPayload) error {
	return f.sendToUser(ctx, targetUserID, "180s", map[string]string{
		"type":        "bereal_prompt",
		"sender_id":   strconv.FormatInt(p.SenderID, 10),
		"sender_name": p.SenderName,
		"message":     p.Message,
		"expires_at":  strconv.FormatInt(p.ExpiresAt, 10),
		"created_at":  strconv.FormatInt(p.CreatedAt, 10),
	})
}

func (f *FCMNotifier) sendToUser(ctx context.Context, targetUserID int64, ttl string, data map[string]string) error {
	if f.store == nil {
		return nil
	}
	tokens, err := f.store.ListActiveFCMTokens(ctx, targetUserID)
	if err != nil {
		return err
	}
	var lastErr error
	for _, token := range tokens {
		if err := f.sendOne(ctx, token, ttl, data); err != nil {
			lastErr = err
		}
	}
	return lastErr
}

func (f *FCMNotifier) sendOne(ctx context.Context, token, ttl string, data map[string]string) error {
	bodyBytes, err := json.Marshal(fcmRequest{
		Message: fcmMessage{
			Token: token,
			Data:  data,
			Android: &fcmAndroidConfig{
				Priority: "high",
				TTL:      ttl,
			},
		},
	})
	if err != nil {
		return err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, f.endpoint, bytes.NewReader(bodyBytes))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := f.httpClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return nil
	}

	respBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
	if isUnregisteredError(resp.StatusCode, respBytes) && f.store != nil {
		f.logger.Info("pruning unregistered FCM token")
		_ = f.store.ClearDeviceFCMToken(ctx, token)
		return nil
	}
	return fmt.Errorf("fcm http %d: %s", resp.StatusCode, string(respBytes))
}

func isUnregisteredError(statusCode int, body []byte) bool {
	if statusCode != http.StatusNotFound && statusCode != http.StatusBadRequest {
		return false
	}
	var env fcmErrorEnvelope
	if err := json.Unmarshal(body, &env); err != nil {
		return false
	}
	for _, d := range env.Error.Details {
		if d.ErrorCode == "UNREGISTERED" {
			return true
		}
	}
	return statusCode == http.StatusNotFound && env.Error.Status == "NOT_FOUND"
}
