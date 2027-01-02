package httpapi

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"ridhotasa/backend/internal/push"
	"ridhotasa/backend/internal/storage"
	"ridhotasa/backend/internal/updater"
)

// --- Watchlist ---

func (s *Server) handleListWatchlist(w http.ResponseWriter, r *http.Request) {
	items, err := s.store.ListWatchlist(r.Context())
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) handleCreateWatchlist(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		Title      string `json:"title"`
		SourceKind string `json:"source_kind"`
		SourceURL  string `json:"source_url"`
		Status     string `json:"status"`
		Rating     *int   `json:"rating"`
		Note       string `json:"note"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.CreateWatchlistItem(r.Context(), storage.WatchlistItem{
		Title:      req.Title,
		SourceKind: req.SourceKind,
		SourceURL:  req.SourceURL,
		Status:     req.Status,
		AddedBy:    claims.UserID,
		Rating:     req.Rating,
		Note:       req.Note,
	})
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "watchlist", "action": "created", "item": item})
	writeJSON(w, http.StatusCreated, item)
}

func (s *Server) handleUpdateWatchlist(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID watchlist tidak valid")
		return
	}
	var req struct {
		Title      *string `json:"title"`
		SourceKind *string `json:"source_kind"`
		SourceURL  *string `json:"source_url"`
		Status     *string `json:"status"`
		Rating     *int    `json:"rating"`
		Note       *string `json:"note"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.UpdateWatchlistItem(r.Context(), id, req.Title, req.SourceKind, req.SourceURL, req.Status, req.Note, req.Rating)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "watchlist", "action": "updated", "item": item})
	writeJSON(w, http.StatusOK, item)
}

func (s *Server) handleDeleteWatchlist(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID watchlist tidak valid")
		return
	}
	if err := s.store.DeleteWatchlistItem(r.Context(), id); err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "watchlist", "action": "deleted", "id": id})
	w.WriteHeader(http.StatusNoContent)
}

// --- LDR Widget Snapshot, Couple Meta, Locket Photo, Nudges & Checklist ---

func (s *Server) handleGetWidgetSnapshot(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	partnerID := partnerIDOf(claims.UserID)
	snap, err := s.store.GetWidgetSnapshot(r.Context(), claims.UserID, s.isOnline(partnerID), s.isInVoice(partnerID))
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleUpdateCoupleMeta(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		AnniversaryDate *string `json:"anniversary_date"`
		NextMeetupAt    *int64  `json:"next_meetup_at"`
		NextMeetupLabel *string `json:"next_meetup_label"`
		PinnedNote      *string `json:"pinned_note"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	if _, err := s.store.UpdateCoupleMeta(r.Context(), storage.UpdateCoupleMetaInput{
		AnniversaryDate: req.AnniversaryDate,
		NextMeetupAt:    req.NextMeetupAt,
		NextMeetupLabel: req.NextMeetupLabel,
		PinnedNote:      req.PinnedNote,
		ActorUserID:     claims.UserID,
	}); err != nil {
		writeStoreError(w, err)
		return
	}

	partnerID := partnerIDOf(claims.UserID)
	s.broadcast("space.updated", map[string]any{"entity": "couple_meta", "action": "updated"})
	s.pushWidgetUpdate(r.Context(), partnerID)

	senderName := "Pasanganmu"
	if u, err := s.store.GetUserByID(r.Context(), claims.UserID); err == nil {
		senderName = u.DisplayName
	}
	snap, err := s.store.GetWidgetSnapshot(r.Context(), claims.UserID, s.isOnline(partnerID), s.isInVoice(partnerID))
	if err != nil {
		writeStoreError(w, err)
		return
	}
	if snap.LocketPhoto != nil {
		thumbURL := ""
		if snap.LocketPhoto.ThumbURL != nil {
			thumbURL = *snap.LocketPhoto.ThumbURL
		}
		lp := push.LocketPushPayload{
			MediaID:    snap.LocketPhoto.MediaID,
			URL:        snap.LocketPhoto.URL,
			ThumbURL:   thumbURL,
			Caption:    snap.LocketPhoto.Caption,
			SenderName: senderName,
			SentAtMs:   snap.LocketPhoto.SentAt,
		}
		go func() {
			pctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = s.push.SendLocketPhoto(pctx, partnerID, lp)
		}()
	}
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleSendLocket(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		MediaID          string  `json:"media_id"`
		SecondaryMediaID *string `json:"secondary_media_id"`
		Caption          string  `json:"caption"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	req.MediaID = strings.TrimSpace(req.MediaID)
	if req.MediaID == "" {
		writeError(w, http.StatusBadRequest, "invalid_input", "media_id wajib diisi")
		return
	}
	if _, err := s.store.UpdateLocketPhotoWithSecondary(r.Context(), req.MediaID, req.SecondaryMediaID, req.Caption, claims.UserID); err != nil {
		writeStoreError(w, err)
		return
	}

	partnerID := partnerIDOf(claims.UserID)
	s.broadcast("space.updated", map[string]any{"entity": "couple_meta", "action": "updated"})
	s.pushWidgetUpdate(r.Context(), partnerID)

	senderName := "Pasanganmu"
	if u, err := s.store.GetUserByID(r.Context(), claims.UserID); err == nil {
		senderName = u.DisplayName
	}
	snap, err := s.store.GetWidgetSnapshot(r.Context(), claims.UserID, s.isOnline(partnerID), s.isInVoice(partnerID))
	if err != nil {
		writeStoreError(w, err)
		return
	}
	if snap.LocketPhoto != nil {
		thumbURL := ""
		if snap.LocketPhoto.ThumbURL != nil {
			thumbURL = *snap.LocketPhoto.ThumbURL
		}
		secThumbURL := ""
		if snap.LocketPhoto.SecondaryThumbURL != nil {
			secThumbURL = *snap.LocketPhoto.SecondaryThumbURL
		}
		lp := push.LocketPushPayload{
			MediaID:           snap.LocketPhoto.MediaID,
			URL:               snap.LocketPhoto.URL,
			ThumbURL:          thumbURL,
			SecondaryMediaID:  snap.LocketPhoto.SecondaryMediaID,
			SecondaryThumbURL: secThumbURL,
			Caption:           snap.LocketPhoto.Caption,
			SenderName:        senderName,
			SentAtMs:          snap.LocketPhoto.SentAt,
		}
		go func() {
			pctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = s.push.SendLocketPhoto(pctx, partnerID, lp)
		}()
	}
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleListLocketHistory(w http.ResponseWriter, r *http.Request) {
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
	items, err := s.store.ListLocketHistory(r.Context(), beforeID, limit)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

// --- Memory Albums & Memories (v1.1.0) ---

func (s *Server) handleListMemoryAlbums(w http.ResponseWriter, r *http.Request) {
	albums, err := s.store.ListMemoryAlbums(r.Context())
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"albums": albums})
}

func (s *Server) handleCreateMemoryAlbum(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		Title        string  `json:"title"`
		CoverMediaID *string `json:"cover_media_id"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	album, err := s.store.CreateMemoryAlbum(r.Context(), req.Title, req.CoverMediaID, claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "memory_album", "action": "created", "album": album})
	writeJSON(w, http.StatusCreated, album)
}

func (s *Server) handleUpdateMemoryAlbum(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID album tidak valid")
		return
	}
	var req struct {
		Title        *string `json:"title"`
		CoverMediaID *string `json:"cover_media_id"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	album, err := s.store.UpdateMemoryAlbum(r.Context(), id, req.Title, req.CoverMediaID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "memory_album", "action": "updated", "album": album})
	writeJSON(w, http.StatusOK, album)
}

func (s *Server) handleDeleteMemoryAlbum(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID album tidak valid")
		return
	}
	if err := s.store.DeleteMemoryAlbum(r.Context(), id); err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "memory_album", "action": "deleted", "id": id})
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handleListMemories(w http.ResponseWriter, r *http.Request) {
	var albumID *int64
	if raw := strings.TrimSpace(r.URL.Query().Get("album_id")); raw != "" {
		if n, err := strconv.ParseInt(raw, 10, 64); err == nil && n > 0 {
			albumID = &n
		}
	}
	sortOrder := r.URL.Query().Get("sort")
	limit := 100
	if raw := r.URL.Query().Get("limit"); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			limit = n
		}
	}
	msgs, err := s.store.ListMemories(r.Context(), albumID, sortOrder, limit)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"messages": msgs})
}

func (s *Server) handleSetMessageAlbum(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID pesan tidak valid")
		return
	}
	var req struct {
		AlbumID *int64 `json:"album_id"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	msg, err := s.store.SetMessageAlbum(r.Context(), id, req.AlbumID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("chat.message_updated", msg)
	s.broadcast("space.updated", map[string]any{"entity": "memory_album", "action": "updated"})
	writeJSON(w, http.StatusOK, msg)
}

func (s *Server) handleSendNudge(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	if !s.nudgeLimiter.Allow(fmt.Sprintf("nudge:%d", claims.UserID)) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "Sabar ya, pelukannya baru aja sampai")
		return
	}
	var req struct {
		Kind    string `json:"kind"`
		Message string `json:"message"`
	}
	_ = decodeJSON(w, r, &req)
	if strings.TrimSpace(req.Kind) == "" {
		req.Kind = "kangen"
	}
	if strings.TrimSpace(req.Message) == "" {
		req.Message = "Kangen nih~"
	}

	nudge, err := s.store.CreateNudge(r.Context(), claims.UserID, req.Kind, req.Message)
	if err != nil {
		writeStoreError(w, err)
		return
	}

	partnerID := partnerIDOf(claims.UserID)
	s.broadcastToUser(partnerID, "nudge.received", nudge)

	senderName := "Pasanganmu"
	if u, err := s.store.GetUserByID(r.Context(), claims.UserID); err == nil {
		senderName = u.DisplayName
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = s.push.SendNudge(ctx, partnerID, push.NudgePushPayload{
			NudgeID:    nudge.ID,
			SenderName: senderName,
			Kind:       nudge.Kind,
			Message:    nudge.Message,
			SentAtMs:   nudge.CreatedAt,
		})
	}()

	writeJSON(w, http.StatusOK, nudge)
}

func (s *Server) handleBeRealPrompt(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	if !s.beRealLimiter.Allow(fmt.Sprintf("bereal:%d", claims.UserID)) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "Tunggu sebentar ya sebelum ajak BeReal lagi")
		return
	}
	var req struct {
		Message string `json:"message"`
	}
	_ = decodeJSON(w, r, &req)
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		msg = "Waktunya BeReal bareng! Ambil foto sekarang"
	}
	if len(msg) > 160 {
		msg = msg[:160]
	}

	senderName := "Pasanganmu"
	if u, err := s.store.GetUserByID(r.Context(), claims.UserID); err == nil {
		senderName = u.DisplayName
	}

	now := time.Now()
	createdAt := now.UnixMilli()
	expiresAt := now.Add(2 * time.Minute).UnixMilli()
	payload := map[string]any{
		"sender_id":   claims.UserID,
		"sender_name": senderName,
		"message":     msg,
		"expires_at":  expiresAt,
		"created_at":  createdAt,
	}

	partnerID := partnerIDOf(claims.UserID)
	s.broadcastToUser(partnerID, "bereal.prompt", payload)

	go func() {
		pctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = s.push.SendBeRealPrompt(pctx, partnerID, push.BeRealPromptPayload{
			SenderID:   claims.UserID,
			SenderName: senderName,
			Message:    msg,
			ExpiresAt:  expiresAt,
			CreatedAt:  createdAt,
		})
	}()

	writeJSON(w, http.StatusOK, payload)
}

func (s *Server) handleStreakNudge(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	if !s.nudgeLimiter.Allow(fmt.Sprintf("streak_%d", claims.UserID)) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "Colekan Locket baru saja terkirim, tunggu sebentar ya")
		return
	}
	var req struct {
		Message string `json:"message"`
	}
	_ = decodeJSON(w, r, &req)

	sender, _ := s.store.GetUserByID(r.Context(), claims.UserID)
	senderName := sender.DisplayName
	if senderName == "" {
		senderName = "Pasanganmu"
	}
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		msg = fmt.Sprintf("%s udah kirim Locket hari ini, giliran kamu biar apinya nyala!", senderName)
	}
	nudge, err := s.store.CreateNudge(r.Context(), claims.UserID, "streak_locket", msg)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	partnerID := partnerIDOf(claims.UserID)
	s.broadcastToUser(partnerID, "nudge.received", nudge)

	go func() {
		pctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = s.push.SendNudge(pctx, partnerID, push.NudgePushPayload{
			SenderName: senderName,
			Kind:       "streak_locket",
			Message:    msg,
			SentAtMs:   nudge.CreatedAt,
		})
	}()

	writeJSON(w, http.StatusOK, nudge)
}

func (s *Server) pushWidgetUpdate(ctx context.Context, targetUserID int64) {
	otherID := partnerIDOf(targetUserID)
	snap, err := s.store.GetWidgetSnapshot(ctx, targetUserID, s.isOnline(otherID), s.isInVoice(otherID))
	if err != nil {
		return
	}
	s.broadcastToUser(targetUserID, "widget.updated", snap)

	locketMediaID := ""
	if snap.LocketPhoto != nil {
		locketMediaID = snap.LocketPhoto.MediaID
	}
	go func() {
		pctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = s.push.SendWidgetSync(pctx, targetUserID, push.WidgetSyncPayload{
			StatusPreset:  snap.Partner.StatusPreset,
			StatusText:    snap.Partner.StatusText,
			PinnedNote:    snap.PinnedNote,
			LocketMediaID: locketMediaID,
			UpdatedAtMs:   snap.UpdatedAt,
		})
	}()
}

// --- Checklist ---

func (s *Server) handleListChecklist(w http.ResponseWriter, r *http.Request) {
	items, err := s.store.ListChecklist(r.Context())
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) handleCreateChecklist(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		Title string `json:"title"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.CreateChecklistItem(r.Context(), req.Title, claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "checklist", "action": "created", "item": item})
	writeJSON(w, http.StatusCreated, item)
}

func (s *Server) handleUpdateChecklist(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID checklist tidak valid")
		return
	}
	var req struct {
		Title  *string `json:"title"`
		IsDone *bool   `json:"is_done"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.UpdateChecklistItem(r.Context(), id, req.Title, req.IsDone)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "checklist", "action": "updated", "item": item})
	writeJSON(w, http.StatusOK, item)
}

func (s *Server) handleDeleteChecklist(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID checklist tidak valid")
		return
	}
	if err := s.store.DeleteChecklistItem(r.Context(), id); err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "checklist", "action": "deleted", "id": id})
	w.WriteHeader(http.StatusNoContent)
}

// --- Couple Milestones (v1.2.0) ---

func (s *Server) handleListMilestones(w http.ResponseWriter, r *http.Request) {
	items, err := s.store.ListMilestones(r.Context())
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"milestones": items})
}

func (s *Server) handleCreateMilestone(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		Title          string `json:"title"`
		TargetDate     string `json:"target_date"`
		Icon           string `json:"icon"`
		Kind           string `json:"kind"`
		IsPinnedWidget bool   `json:"is_pinned_widget"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.CreateMilestone(r.Context(), storage.CoupleMilestone{
		Title:          req.Title,
		TargetDate:     req.TargetDate,
		Icon:           req.Icon,
		Kind:           req.Kind,
		IsPinnedWidget: req.IsPinnedWidget,
		CreatedBy:      claims.UserID,
	})
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "milestone", "action": "created", "milestone": item})
	if item.IsPinnedWidget {
		s.pushWidgetUpdate(r.Context(), partnerIDOf(claims.UserID))
		s.pushWidgetUpdate(r.Context(), claims.UserID)
	}
	writeJSON(w, http.StatusCreated, item)
}

func (s *Server) handleUpdateMilestone(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID milestone tidak valid")
		return
	}
	var req struct {
		Title          *string `json:"title"`
		TargetDate     *string `json:"target_date"`
		Icon           *string `json:"icon"`
		Kind           *string `json:"kind"`
		IsPinnedWidget *bool   `json:"is_pinned_widget"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	item, err := s.store.UpdateMilestone(r.Context(), id, req.Title, req.TargetDate, req.Icon, req.Kind, req.IsPinnedWidget)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "milestone", "action": "updated", "milestone": item})
	if item.IsPinnedWidget {
		s.pushWidgetUpdate(r.Context(), partnerIDOf(claims.UserID))
		s.pushWidgetUpdate(r.Context(), claims.UserID)
	}
	writeJSON(w, http.StatusOK, item)
}

func (s *Server) handleDeleteMilestone(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "ID milestone tidak valid")
		return
	}
	if err := s.store.DeleteMilestone(r.Context(), id); err != nil {
		writeStoreError(w, err)
		return
	}
	s.broadcast("space.updated", map[string]any{"entity": "milestone", "action": "deleted", "id": id})
	s.pushWidgetUpdate(r.Context(), partnerIDOf(claims.UserID))
	w.WriteHeader(http.StatusNoContent)
}

// --- RTC & Telemetry ---

func (s *Server) handleGetICEConfig(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	if s.rtcConfig == nil {
		writeError(w, http.StatusServiceUnavailable, "rtc_unavailable", "Layanan RTC belum aktif")
		return
	}
	writeJSON(w, http.StatusOK, s.rtcConfig.GetICEConfig(int(claims.UserID)))
}

func (s *Server) handleGetTelemetry(w http.ResponseWriter, r *http.Request) {
	if s.telemetry == nil {
		writeJSON(w, http.StatusOK, map[string]any{"status": "unavailable"})
		return
	}
	writeJSON(w, http.StatusOK, s.telemetry.GetTelemetrySnapshot())
}

// --- In-App Auto-Updater ---

func (s *Server) handleReleaseLatest(w http.ResponseWriter, r *http.Request) {
	if s.updater == nil {
		writeError(w, http.StatusServiceUnavailable, "updater_unavailable", "Layanan update belum aktif")
		return
	}
	platform := r.URL.Query().Get("platform")
	currentCode, _ := strconv.Atoi(r.URL.Query().Get("current_code"))
	resp, err := s.updater.Latest(r.Context(), platform, currentCode)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleReleaseDownload(w http.ResponseWriter, r *http.Request) {
	if s.updater == nil {
		writeError(w, http.StatusServiceUnavailable, "updater_unavailable", "Layanan update belum aktif")
		return
	}
	id := r.PathValue("id")
	h, err := s.updater.OpenDownload(r.Context(), id)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	defer h.Close()

	w.Header().Set("Content-Type", h.ContentType)
	w.Header().Set("Content-Disposition", fmt.Sprintf("attachment; filename=%q", h.FileName))
	if h.SHA256 != "" {
		w.Header().Set("X-Checksum-SHA256", h.SHA256)
	}
	if h.File != nil {
		http.ServeContent(w, r, h.FileName, h.ModTime, h.File)
		return
	}
	if h.SizeBytes > 0 {
		w.Header().Set("Content-Length", strconv.FormatInt(h.SizeBytes, 10))
	}
	w.WriteHeader(http.StatusOK)
	_, _ = io.Copy(w, h.Stream)
}

func (s *Server) handleReleasePublish(w http.ResponseWriter, r *http.Request) {
	if s.updater == nil {
		writeError(w, http.StatusServiceUnavailable, "updater_unavailable", "Layanan update belum aktif")
		return
	}

	authorized := false
	if adminTok := strings.TrimSpace(r.Header.Get("X-Admin-Token")); adminTok != "" && s.updater.ValidateAdminToken(adminTok) {
		authorized = true
	} else if bearer := extractBearerToken(r); bearer != "" {
		if claims, err := s.auth.VerifyAccessToken(bearer); err == nil && claims.Role == "admin" && claims.UserID == 1 {
			authorized = true
		}
	}
	if !authorized {
		writeError(w, http.StatusUnauthorized, "unauthorized", "Hanya admin atau X-Admin-Token yang bisa merilis versi baru")
		return
	}

	// Cap release uploads at 300 MiB (large Windows zip or Android fat APK)
	r.Body = http.MaxBytesReader(w, r.Body, 300<<20)
	if err := r.ParseMultipartForm(16 << 20); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_multipart", "Format upload rilis tidak valid")
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeError(w, http.StatusBadRequest, "missing_file", "File rilis ('file') wajib diunggah")
		return
	}
	defer file.Close()

	versionCode, _ := strconv.Atoi(r.FormValue("version_code"))
	mandatory := strings.EqualFold(r.FormValue("mandatory"), "true") || r.FormValue("mandatory") == "1"

	rec, err := s.updater.Publish(r.Context(), updater.PublishInput{
		Platform:     r.FormValue("platform"),
		Version:      r.FormValue("version"),
		VersionCode:  versionCode,
		Mandatory:    mandatory,
		ReleaseNotes: r.FormValue("release_notes"),
		FileName:     header.Filename,
	}, file)
	if err != nil {
		writeStoreError(w, err)
		return
	}

	writeJSON(w, http.StatusCreated, storage.ReleaseLatestResponse{
		UpdateAvailable: true,
		ID:              rec.ID,
		Platform:        rec.Platform,
		Version:         rec.Version,
		VersionCode:     rec.VersionCode,
		Mandatory:       rec.Mandatory,
		ReleaseNotes:    rec.ReleaseNotes,
		FileName:        rec.FileName,
		SizeBytes:       rec.SizeBytes,
		SHA256:          rec.SHA256,
		DownloadURL:     "/api/releases/download/" + rec.ID,
		PublishedAt:     rec.CreatedAt,
	})
}

func (s *Server) handleReleaseList(w http.ResponseWriter, r *http.Request) {
	if s.updater == nil {
		writeError(w, http.StatusServiceUnavailable, "updater_unavailable", "Layanan update belum aktif")
		return
	}
	platform := r.URL.Query().Get("platform")
	list, err := s.updater.ListHistory(r.Context(), platform)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"releases": list})
}
