package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"
)

// --- Watchlist ---

// ListWatchlist returns all shared watchlist items ordered by status priority and updated_at DESC.
func (s *Store) ListWatchlist(ctx context.Context) ([]WatchlistItem, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, title, source_kind, source_url, status, added_by, rating, note, created_at, updated_at
		FROM watchlist_items
		ORDER BY CASE status WHEN 'watching' THEN 0 WHEN 'to_watch' THEN 1 ELSE 2 END, updated_at DESC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := make([]WatchlistItem, 0)
	for rows.Next() {
		var w WatchlistItem
		var rating sql.NullInt64
		if err := rows.Scan(&w.ID, &w.Title, &w.SourceKind, &w.SourceURL, &w.Status, &w.AddedBy, &rating, &w.Note, &w.CreatedAt, &w.UpdatedAt); err != nil {
			return nil, err
		}
		if rating.Valid {
			v := int(rating.Int64)
			w.Rating = &v
		}
		items = append(items, w)
	}
	return items, rows.Err()
}

// CreateWatchlistItem adds a new item to the shared watchlist.
func (s *Store) CreateWatchlistItem(ctx context.Context, item WatchlistItem) (WatchlistItem, error) {
	item.Title = strings.TrimSpace(item.Title)
	if item.Title == "" {
		return WatchlistItem{}, fmt.Errorf("%w: title is required", ErrInvalidInput)
	}
	if item.SourceKind == "" {
		item.SourceKind = "other"
	}
	switch item.SourceKind {
	case "youtube", "local", "stream", "other":
	default:
		return WatchlistItem{}, fmt.Errorf("%w: invalid source_kind", ErrInvalidInput)
	}
	if item.Status == "" {
		item.Status = "to_watch"
	}
	switch item.Status {
	case "to_watch", "watching", "watched":
	default:
		return WatchlistItem{}, fmt.Errorf("%w: invalid status", ErrInvalidInput)
	}
	if item.Rating != nil && (*item.Rating < 1 || *item.Rating > 5) {
		return WatchlistItem{}, fmt.Errorf("%w: rating must be 1..5", ErrInvalidInput)
	}
	now := nowMs()
	item.CreatedAt = now
	item.UpdatedAt = now
	res, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO watchlist_items (title, source_kind, source_url, status, added_by, rating, note, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, item.Title, item.SourceKind, item.SourceURL, item.Status, item.AddedBy, item.Rating, item.Note, now, now)
	if err != nil {
		return WatchlistItem{}, err
	}
	item.ID, _ = res.LastInsertId()
	return item, nil
}

// GetWatchlistItem fetches a single watchlist item by ID.
func (s *Store) GetWatchlistItem(ctx context.Context, id int64) (WatchlistItem, error) {
	var w WatchlistItem
	var rating sql.NullInt64
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, title, source_kind, source_url, status, added_by, rating, note, created_at, updated_at
		FROM watchlist_items WHERE id = ?
	`, id).Scan(&w.ID, &w.Title, &w.SourceKind, &w.SourceURL, &w.Status, &w.AddedBy, &rating, &w.Note, &w.CreatedAt, &w.UpdatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return WatchlistItem{}, ErrNotFound
	}
	if err != nil {
		return WatchlistItem{}, err
	}
	if rating.Valid {
		v := int(rating.Int64)
		w.Rating = &v
	}
	return w, nil
}

// UpdateWatchlistItem updates mutable fields on a watchlist item.
func (s *Store) UpdateWatchlistItem(ctx context.Context, id int64, title, sourceKind, sourceURL, status, note *string, rating *int) (WatchlistItem, error) {
	w, err := s.GetWatchlistItem(ctx, id)
	if err != nil {
		return WatchlistItem{}, err
	}
	if title != nil {
		trimmed := strings.TrimSpace(*title)
		if trimmed == "" {
			return WatchlistItem{}, fmt.Errorf("%w: title cannot be empty", ErrInvalidInput)
		}
		w.Title = trimmed
	}
	if sourceKind != nil {
		switch *sourceKind {
		case "youtube", "local", "stream", "other":
			w.SourceKind = *sourceKind
		default:
			return WatchlistItem{}, fmt.Errorf("%w: invalid source_kind", ErrInvalidInput)
		}
	}
	if sourceURL != nil {
		w.SourceURL = *sourceURL
	}
	if status != nil {
		switch *status {
		case "to_watch", "watching", "watched":
			w.Status = *status
		default:
			return WatchlistItem{}, fmt.Errorf("%w: invalid status", ErrInvalidInput)
		}
	}
	if note != nil {
		w.Note = *note
	}
	if rating != nil {
		if *rating < 1 || *rating > 5 {
			return WatchlistItem{}, fmt.Errorf("%w: rating must be 1..5", ErrInvalidInput)
		}
		v := *rating
		w.Rating = &v
	}
	w.UpdatedAt = nowMs()
	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE watchlist_items
		SET title = ?, source_kind = ?, source_url = ?, status = ?, rating = ?, note = ?, updated_at = ?
		WHERE id = ?
	`, w.Title, w.SourceKind, w.SourceURL, w.Status, w.Rating, w.Note, w.UpdatedAt, w.ID)
	if err != nil {
		return WatchlistItem{}, err
	}
	return w, nil
}

// DeleteWatchlistItem deletes a watchlist item.
func (s *Store) DeleteWatchlistItem(ctx context.Context, id int64) error {
	res, err := s.writeDB.ExecContext(ctx, `DELETE FROM watchlist_items WHERE id = ?`, id)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// --- Checklist ---

// ListChecklist returns all shared date-ideas / next-meetup checklist items.
func (s *Store) ListChecklist(ctx context.Context) ([]ChecklistItem, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, title, is_done, created_by, updated_at
		FROM checklist_items
		ORDER BY is_done ASC, updated_at DESC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := make([]ChecklistItem, 0)
	for rows.Next() {
		var c ChecklistItem
		var done int
		if err := rows.Scan(&c.ID, &c.Title, &done, &c.CreatedBy, &c.UpdatedAt); err != nil {
			return nil, err
		}
		c.IsDone = done == 1
		items = append(items, c)
	}
	return items, rows.Err()
}

// CreateChecklistItem inserts a new checklist item.
func (s *Store) CreateChecklistItem(ctx context.Context, title string, createdBy int64) (ChecklistItem, error) {
	title = strings.TrimSpace(title)
	if title == "" {
		return ChecklistItem{}, fmt.Errorf("%w: title is required", ErrInvalidInput)
	}
	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO checklist_items (title, is_done, created_by, updated_at)
		VALUES (?, 0, ?, ?)
	`, title, createdBy, now)
	if err != nil {
		return ChecklistItem{}, err
	}
	id, _ := res.LastInsertId()
	return ChecklistItem{
		ID:        id,
		Title:     title,
		IsDone:    false,
		CreatedBy: createdBy,
		UpdatedAt: now,
	}, nil
}

// UpdateChecklistItem updates title and/or is_done on a checklist item.
func (s *Store) UpdateChecklistItem(ctx context.Context, id int64, title *string, isDone *bool) (ChecklistItem, error) {
	var c ChecklistItem
	var done int
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, title, is_done, created_by, updated_at FROM checklist_items WHERE id = ?
	`, id).Scan(&c.ID, &c.Title, &done, &c.CreatedBy, &c.UpdatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return ChecklistItem{}, ErrNotFound
	}
	if err != nil {
		return ChecklistItem{}, err
	}
	c.IsDone = done == 1
	if title != nil {
		trimmed := strings.TrimSpace(*title)
		if trimmed == "" {
			return ChecklistItem{}, fmt.Errorf("%w: title cannot be empty", ErrInvalidInput)
		}
		c.Title = trimmed
	}
	if isDone != nil {
		c.IsDone = *isDone
	}
	doneInt := 0
	if c.IsDone {
		doneInt = 1
	}
	c.UpdatedAt = nowMs()
	if _, err := s.writeDB.ExecContext(ctx, `
		UPDATE checklist_items SET title = ?, is_done = ?, updated_at = ? WHERE id = ?
	`, c.Title, doneInt, c.UpdatedAt, c.ID); err != nil {
		return ChecklistItem{}, err
	}
	return c, nil
}

// DeleteChecklistItem deletes a checklist item by ID.
func (s *Store) DeleteChecklistItem(ctx context.Context, id int64) error {
	res, err := s.writeDB.ExecContext(ctx, `DELETE FROM checklist_items WHERE id = ?`, id)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// --- Couple Meta, Locket Photo, Widget Snapshot & Nudges ---

// GetCoupleMeta returns the singleton couple_meta row.
func (s *Store) GetCoupleMeta(ctx context.Context) (CoupleMeta, error) {
	var m CoupleMeta
	var anniv, locketMedia, locketSecMedia sql.NullString
	var nextMeetup, noteBy, noteAt, locketSender, locketSent sql.NullInt64
	err := s.readDB.QueryRowContext(ctx, `
		SELECT anniversary_date, next_meetup_at, next_meetup_label,
		       pinned_note, pinned_note_by, pinned_note_at,
		       locket_media_id, locket_secondary_media_id, locket_caption, locket_sender_id, locket_sent_at, updated_at
		FROM couple_meta WHERE id = 1
	`).Scan(
		&anniv, &nextMeetup, &m.NextMeetupLabel,
		&m.PinnedNote, &noteBy, &noteAt,
		&locketMedia, &locketSecMedia, &m.LocketCaption, &locketSender, &locketSent, &m.UpdatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return CoupleMeta{UpdatedAt: nowMs()}, nil
	}
	if err != nil {
		return CoupleMeta{}, err
	}
	if anniv.Valid && anniv.String != "" {
		v := anniv.String
		m.AnniversaryDate = &v
	}
	if nextMeetup.Valid {
		v := nextMeetup.Int64
		m.NextMeetupAt = &v
	}
	if noteBy.Valid {
		v := noteBy.Int64
		m.PinnedNoteBy = &v
	}
	if noteAt.Valid {
		v := noteAt.Int64
		m.PinnedNoteAt = &v
	}
	if locketMedia.Valid && locketMedia.String != "" {
		v := locketMedia.String
		m.LocketMediaID = &v
	}
	if locketSecMedia.Valid && locketSecMedia.String != "" {
		v := locketSecMedia.String
		m.LocketSecondaryMediaID = &v
	}
	if locketSender.Valid {
		v := locketSender.Int64
		m.LocketSenderID = &v
	}
	if locketSent.Valid {
		v := locketSent.Int64
		m.LocketSentAt = &v
	}
	return m, nil
}

// UpdateCoupleMetaInput holds partial updates for PATCH /api/ldr/meta.
type UpdateCoupleMetaInput struct {
	AnniversaryDate *string
	NextMeetupAt    *int64
	NextMeetupLabel *string
	PinnedNote      *string
	ActorUserID     int64
}

// UpdateCoupleMeta updates couple_meta fields.
func (s *Store) UpdateCoupleMeta(ctx context.Context, in UpdateCoupleMetaInput) (CoupleMeta, error) {
	m, err := s.GetCoupleMeta(ctx)
	if err != nil {
		return CoupleMeta{}, err
	}
	now := nowMs()
	if in.AnniversaryDate != nil {
		if *in.AnniversaryDate == "" {
			m.AnniversaryDate = nil
		} else {
			if _, err := time.Parse("2006-01-02", *in.AnniversaryDate); err != nil {
				return CoupleMeta{}, fmt.Errorf("%w: anniversary_date must be YYYY-MM-DD", ErrInvalidInput)
			}
			v := *in.AnniversaryDate
			m.AnniversaryDate = &v
		}
	}
	if in.NextMeetupAt != nil {
		if *in.NextMeetupAt <= 0 {
			m.NextMeetupAt = nil
		} else {
			v := *in.NextMeetupAt
			m.NextMeetupAt = &v
		}
	}
	if in.NextMeetupLabel != nil {
		m.NextMeetupLabel = strings.TrimSpace(*in.NextMeetupLabel)
	}
	if in.PinnedNote != nil {
		m.PinnedNote = strings.TrimSpace(*in.PinnedNote)
		actor := in.ActorUserID
		m.PinnedNoteBy = &actor
		m.PinnedNoteAt = &now
	}
	m.UpdatedAt = now

	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE couple_meta
		SET anniversary_date = ?, next_meetup_at = ?, next_meetup_label = ?,
		    pinned_note = ?, pinned_note_by = ?, pinned_note_at = ?, updated_at = ?
		WHERE id = 1
	`, m.AnniversaryDate, m.NextMeetupAt, m.NextMeetupLabel,
		m.PinnedNote, m.PinnedNoteBy, m.PinnedNoteAt, m.UpdatedAt)
	if err != nil {
		return CoupleMeta{}, err
	}
	return m, nil
}

// UpdateLocketPhoto sets the active Locket-style home screen widget photo & caption
// and appends an entry to locket_history atomically.
func (s *Store) UpdateLocketPhoto(ctx context.Context, mediaID, caption string, senderID int64) (CoupleMeta, error) {
	return s.UpdateLocketPhotoWithSecondary(ctx, mediaID, nil, caption, senderID)
}

// UpdateLocketPhotoWithSecondary sets the active Locket photo (with optional BeReal secondary_media_id)
// and appends an entry to locket_history atomically (v1.3.0).
func (s *Store) UpdateLocketPhotoWithSecondary(ctx context.Context, mediaID string, secondaryMediaID *string, caption string, senderID int64) (CoupleMeta, error) {
	if _, err := s.GetMediaByID(ctx, mediaID); err != nil {
		return CoupleMeta{}, err
	}
	if secondaryMediaID != nil && strings.TrimSpace(*secondaryMediaID) == "" {
		secondaryMediaID = nil
	}
	if secondaryMediaID != nil {
		trimmed := strings.TrimSpace(*secondaryMediaID)
		if _, err := s.GetMediaByID(ctx, trimmed); err != nil {
			return CoupleMeta{}, err
		}
		secondaryMediaID = &trimmed
	}
	now := nowMs()
	caption = strings.TrimSpace(caption)

	tx, err := s.writeDB.BeginTx(ctx, nil)
	if err != nil {
		return CoupleMeta{}, err
	}
	defer tx.Rollback()

	if _, err := tx.ExecContext(ctx, `
		UPDATE couple_meta
		SET locket_media_id = ?, locket_secondary_media_id = ?, locket_caption = ?, locket_sender_id = ?, locket_sent_at = ?, updated_at = ?
		WHERE id = 1
	`, mediaID, secondaryMediaID, caption, senderID, now, now); err != nil {
		return CoupleMeta{}, err
	}
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO locket_history (media_id, secondary_media_id, caption, sender_id, created_at)
		VALUES (?, ?, ?, ?, ?)
	`, mediaID, secondaryMediaID, caption, senderID, now); err != nil {
		return CoupleMeta{}, err
	}
	if err := tx.Commit(); err != nil {
		return CoupleMeta{}, err
	}
	return s.GetCoupleMeta(ctx)
}

// SaveLocketPhoto is an alias for UpdateLocketPhoto.
func (s *Store) SaveLocketPhoto(ctx context.Context, mediaID, caption string, senderID int64) (CoupleMeta, error) {
	return s.UpdateLocketPhotoWithSecondary(ctx, mediaID, nil, caption, senderID)
}

// SaveLocketPhotoWithSecondary is an alias for UpdateLocketPhotoWithSecondary.
func (s *Store) SaveLocketPhotoWithSecondary(ctx context.Context, mediaID string, secondaryMediaID *string, caption string, senderID int64) (CoupleMeta, error) {
	return s.UpdateLocketPhotoWithSecondary(ctx, mediaID, secondaryMediaID, caption, senderID)
}

// GetWidgetSnapshot builds the unified WidgetSnapshotResponse for Android Home Widget + header.
func (s *Store) GetWidgetSnapshot(ctx context.Context, viewerUserID int64, partnerOnline, partnerInVoice bool) (WidgetSnapshotResponse, error) {
	partnerRec, err := s.GetPartnerByUserID(ctx, viewerUserID)
	if err != nil {
		return WidgetSnapshotResponse{}, err
	}
	meta, err := s.GetCoupleMeta(ctx)
	if err != nil {
		return WidgetSnapshotResponse{}, err
	}

	dayCount := 0
	if meta.AnniversaryDate != nil && *meta.AnniversaryDate != "" {
		if t, err := time.Parse("2006-01-02", *meta.AnniversaryDate); err == nil {
			days := int(time.Since(t).Hours() / 24)
			if days >= 0 {
				dayCount = days
			}
		}
	}

	var locket *LocketPhoto
	if meta.LocketMediaID != nil && *meta.LocketMediaID != "" {
		mediaID := *meta.LocketMediaID
		var thumbURL *string
		if rec, err := s.GetMediaByID(ctx, mediaID); err == nil && rec.ThumbPath != nil && *rec.ThumbPath != "" {
			tu := "/api/media/" + mediaID + "/thumb"
			thumbURL = &tu
		}
		senderID := int64(1)
		if meta.LocketSenderID != nil {
			senderID = *meta.LocketSenderID
		}
		sentAt := meta.UpdatedAt
		if meta.LocketSentAt != nil {
			sentAt = *meta.LocketSentAt
		}
		locket = &LocketPhoto{
			MediaID:  mediaID,
			URL:      "/api/media/" + mediaID,
			ThumbURL: thumbURL,
			Caption:  meta.LocketCaption,
			SenderID: senderID,
			SentAt:   sentAt,
		}
		if meta.LocketSecondaryMediaID != nil && *meta.LocketSecondaryMediaID != "" {
			secID := *meta.LocketSecondaryMediaID
			locket.SecondaryMediaID = secID
			locket.SecondaryURL = "/api/media/" + secID
			if rec2, err := s.GetMediaByID(ctx, secID); err == nil && rec2.ThumbPath != nil && *rec2.ThumbPath != "" {
				tu2 := "/api/media/" + secID + "/thumb"
				locket.SecondaryThumbURL = &tu2
			}
		}
	}

	updatedAt := meta.UpdatedAt
	if partnerRec.StatusUpdatedAt > updatedAt {
		updatedAt = partnerRec.StatusUpdatedAt
	}
	if updatedAt == 0 {
		updatedAt = nowMs()
	}

	streak, _ := s.ComputeLocketStreak(ctx)

	return WidgetSnapshotResponse{
		Partner:         partnerRec.ToProfile(partnerOnline),
		InVoiceRoom:     partnerInVoice,
		PinnedNote:      meta.PinnedNote,
		PinnedNoteBy:    meta.PinnedNoteBy,
		AnniversaryDate: meta.AnniversaryDate,
		DayCount:        dayCount,
		NextMeetupAt:    meta.NextMeetupAt,
		NextMeetupLabel: meta.NextMeetupLabel,
		LocketPhoto:     locket,
		LocketStreak:    streak,
		UpdatedAt:       updatedAt,
	}, nil
}

// CreateNudge persists a gentle "Kangen / Poke" nudge.
func (s *Store) CreateNudge(ctx context.Context, senderID int64, kind, message string) (Nudge, error) {
	if kind == "" {
		kind = "kangen"
	}
	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO nudges (sender_id, kind, message, created_at)
		VALUES (?, ?, ?, ?)
	`, senderID, kind, strings.TrimSpace(message), now)
	if err != nil {
		return Nudge{}, err
	}
	id, _ := res.LastInsertId()
	return Nudge{
		ID:        id,
		SenderID:  senderID,
		Kind:      kind,
		Message:   strings.TrimSpace(message),
		CreatedAt: now,
	}, nil
}
