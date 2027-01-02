package httpapi

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"time"

	"ridhotasa/backend/internal/push"
	"ridhotasa/backend/internal/storage"
)

func (s *Server) handleGetMe(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	me, err := s.store.GetUserByID(r.Context(), claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	partner, err := s.store.GetPartnerByUserID(r.Context(), claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"user":    me.ToProfile(s.isOnline(me.ID)),
		"partner": partner.ToProfile(s.isOnline(partner.ID)),
	})
}

func (s *Server) handleGetPartner(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	partner, err := s.store.GetPartnerByUserID(r.Context(), claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, partner.ToProfile(s.isOnline(partner.ID)))
}

func (s *Server) handleUpdateProfile(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		DisplayName   *string `json:"display_name"`
		AvatarMediaID *string `json:"avatar_media_id"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	updated, err := s.store.UpdateUserProfile(r.Context(), claims.UserID, req.DisplayName, req.AvatarMediaID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	prof := updated.ToProfile(s.isOnline(updated.ID))
	s.broadcast("presence.changed", map[string]any{
		"user_id":       prof.ID,
		"display_name":  prof.DisplayName,
		"avatar_url":    prof.AvatarURL,
		"is_online":     prof.IsOnline,
		"status_preset": prof.StatusPreset,
		"status_text":   prof.StatusText,
		"last_seen_at":  prof.LastSeenAt,
	})
	s.pushWidgetUpdate(r.Context(), partnerIDOf(claims.UserID))
	writeJSON(w, http.StatusOK, prof)
}

func (s *Server) handleUpdateStatus(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		StatusPreset     string `json:"status_preset"`
		StatusText       string `json:"status_text"`
		ExpiresInMinutes *int   `json:"expires_in_minutes"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	var expiresAt *int64
	if req.ExpiresInMinutes != nil && *req.ExpiresInMinutes > 0 {
		exp := time.Now().Add(time.Duration(*req.ExpiresInMinutes) * time.Minute).UnixMilli()
		expiresAt = &exp
	}
	updated, err := s.store.UpdateUserStatusWithExpiry(r.Context(), claims.UserID, strings.TrimSpace(req.StatusPreset), strings.TrimSpace(req.StatusText), expiresAt)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	prof := updated.ToProfile(s.isOnline(updated.ID))
	s.broadcast("presence.changed", map[string]any{
		"user_id":           prof.ID,
		"is_online":         prof.IsOnline,
		"status_preset":     prof.StatusPreset,
		"status_text":       prof.StatusText,
		"status_expires_at": prof.StatusExpiresAt,
		"last_seen_at":      prof.LastSeenAt,
	})

	partnerID := partnerIDOf(claims.UserID)
	s.pushWidgetUpdate(r.Context(), partnerID)
	writeJSON(w, http.StatusOK, prof)
}

func (s *Server) handleUpdateMood(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		MoodEmoji string `json:"mood_emoji"`
		MoodLabel string `json:"mood_label"`
		MoodNote  string `json:"mood_note"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	updated, err := s.store.UpdateUserMood(r.Context(), claims.UserID, strings.TrimSpace(req.MoodEmoji), strings.TrimSpace(req.MoodLabel), strings.TrimSpace(req.MoodNote))
	if err != nil {
		writeStoreError(w, err)
		return
	}
	prof := updated.ToProfile(s.isOnline(updated.ID))
	s.broadcast("presence.changed", map[string]any{
		"user_id":         prof.ID,
		"is_online":       prof.IsOnline,
		"status_preset":   prof.StatusPreset,
		"status_text":     prof.StatusText,
		"mood_emoji":      prof.MoodEmoji,
		"mood_label":      prof.MoodLabel,
		"mood_note":       prof.MoodNote,
		"mood_updated_at": prof.MoodUpdatedAt,
		"last_seen_at":    prof.LastSeenAt,
	})
	s.pushWidgetUpdate(r.Context(), partnerIDOf(claims.UserID))
	writeJSON(w, http.StatusOK, prof)
}

// --- Channels ---

func (s *Server) handleListChannels(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	channels, err := s.store.ListChannels(r.Context(), claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, storage.ChannelsListResponse{Channels: channels})
}

func (s *Server) handleCreateChannel(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name string `json:"name"`
		Kind string `json:"kind"`
		Icon string `json:"icon"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	ch, err := s.store.CreateChannel(r.Context(), req.Name, req.Kind, req.Icon)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "channel", "action": "created", "channel": ch})
	writeJSON(w, http.StatusCreated, ch)
}

func (s *Server) handleUpdateChannel(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Name     *string `json:"name"`
		Icon     *string `json:"icon"`
		Topic    *string `json:"topic"`
		Position *int    `json:"position"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	ch, err := s.store.UpdateChannelWithTopic(r.Context(), id, req.Name, req.Icon, req.Topic, req.Position)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "channel", "action": "updated", "channel": ch})
	writeJSON(w, http.StatusOK, ch)
}

func (s *Server) handleDeleteChannel(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if err := s.store.DeleteChannel(r.Context(), id); err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "channel", "action": "deleted", "id": id})
	w.WriteHeader(http.StatusNoContent)
}

// --- Messages ---

func (s *Server) handleListMessages(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	channelID := r.PathValue("id")
	ch, err := s.store.GetChannel(r.Context(), channelID)
	if err != nil {
		writeStoreError(w, err)
		return
	}

	var beforeID int64
	if raw := r.URL.Query().Get("before_id"); raw != "" {
		beforeID, _ = strconv.ParseInt(raw, 10, 64)
	}
	limit := 50
	if raw := r.URL.Query().Get("limit"); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			limit = n
		}
	}

	query := strings.TrimSpace(r.URL.Query().Get("q"))
	msgs, err := s.store.ListMessagesFiltered(r.Context(), ch.ID, query, beforeID, limit)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	if len(msgs) > 0 && beforeID == 0 && query == "" {
		_ = s.store.MarkChannelRead(r.Context(), ch.ID, claims.UserID, msgs[0].ID)
	}
	writeJSON(w, http.StatusOK, map[string]any{"messages": msgs})
}

func (s *Server) handleListChannelMedia(w http.ResponseWriter, r *http.Request) {
	channelID := r.PathValue("id")
	ch, err := s.store.GetChannel(r.Context(), channelID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	kind := strings.TrimSpace(r.URL.Query().Get("kind"))
	limit := 60
	if raw := r.URL.Query().Get("limit"); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			limit = n
		}
	}
	msgs, err := s.store.ListChannelMedia(r.Context(), ch.ID, kind, limit)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"messages": msgs})
}

func (s *Server) handleCreateMessage(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	channelID := r.PathValue("id")
	ch, err := s.store.GetChannel(r.Context(), channelID)
	if err != nil {
		writeStoreError(w, err)
		return
	}

	var req struct {
		ReplyToID        *int64  `json:"reply_to_id"`
		Kind             string  `json:"kind"`
		Body             string  `json:"body"`
		MediaID          *string `json:"media_id"`
		SecondaryMediaID *string `json:"secondary_media_id"`
		AlbumID          *int64  `json:"album_id"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}

	msg, err := s.store.CreateMessage(r.Context(), storage.CreateMessageInput{
		ChannelID:        ch.ID,
		SenderID:         claims.UserID,
		ReplyToID:        req.ReplyToID,
		Kind:             req.Kind,
		Body:             req.Body,
		MediaID:          req.MediaID,
		SecondaryMediaID: req.SecondaryMediaID,
		AlbumID:          req.AlbumID,
	})
	if err != nil {
		writeStoreError(w, err)
		return
	}

	s.broadcast("chat.message_created", msg)

	partnerID := partnerIDOf(claims.UserID)
	if !s.isOnline(partnerID) {
		senderName := "Pasanganmu"
		if u, err := s.store.GetUserByID(r.Context(), claims.UserID); err == nil {
			senderName = u.DisplayName
		}
		preview := msg.Body
		if preview == "" && msg.Media != nil {
			preview = "Mengirim media"
		}
		if len(preview) > 120 {
			preview = preview[:120]
		}
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = s.push.SendChatMessage(ctx, partnerID, push.ChatPushPayload{
				ChannelID:  ch.ID,
				SenderName: senderName,
				Preview:    preview,
				SentAtMs:   msg.CreatedAt,
			})
		}()
	}

	writeJSON(w, http.StatusCreated, msg)
}

func (s *Server) handleUpdateMessage(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID pesan tidak valid")
		return
	}
	var req struct {
		Body string `json:"body"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	msg, err := s.store.UpdateMessageBody(r.Context(), id, claims.UserID, req.Body)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("chat.message_updated", msg)
	writeJSON(w, http.StatusOK, msg)
}

func (s *Server) handleDeleteMessage(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID pesan tidak valid")
		return
	}
	chID, err := s.store.SoftDeleteMessage(r.Context(), id, claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("chat.message_deleted", map[string]any{
		"channel_id": chID,
		"message_id": id,
	})
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handlePinMessage(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID pesan tidak valid")
		return
	}
	var req struct {
		IsPinned *bool `json:"is_pinned"`
	}
	_ = decodeJSON(w, r, &req)
	msg, err := s.store.SetMessagePin(r.Context(), id, req.IsPinned)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("chat.message_updated", msg)
	writeJSON(w, http.StatusOK, msg)
}

func (s *Server) handleToggleReaction(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID pesan tidak valid")
		return
	}
	var req struct {
		Emoji string `json:"emoji"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	chID, reactions, err := s.store.ToggleReaction(r.Context(), id, claims.UserID, req.Emoji)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	payload := map[string]any{
		"channel_id": chID,
		"message_id": id,
		"reactions":  reactions,
	}
	s.broadcast("chat.reaction_updated", payload)
	writeJSON(w, http.StatusOK, payload)
}
