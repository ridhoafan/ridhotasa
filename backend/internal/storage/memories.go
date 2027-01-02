package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
)

// ListMemoryAlbums returns all memory albums ordered by updated_at DESC,
// including item_count and a resolved cover_url (explicit cover or latest media in album).
func (s *Store) ListMemoryAlbums(ctx context.Context) ([]MemoryAlbum, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT a.id, a.title, a.cover_media_id, a.created_by, a.created_at, a.updated_at,
		       COALESCE((
		           SELECT COUNT(1) FROM messages m
		           WHERE m.album_id = a.id AND m.deleted_at IS NULL
		       ), 0) AS item_count,
		       COALESCE(
		           a.cover_media_id,
		           (SELECT m.media_id FROM messages m
		            WHERE m.album_id = a.id AND m.deleted_at IS NULL AND m.media_id IS NOT NULL
		            ORDER BY m.id DESC LIMIT 1)
		       ) AS effective_cover_id
		FROM memory_albums a
		ORDER BY a.updated_at DESC, a.id DESC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	albums := make([]MemoryAlbum, 0)
	for rows.Next() {
		var a MemoryAlbum
		var coverID, effCover sql.NullString
		if err := rows.Scan(&a.ID, &a.Title, &coverID, &a.CreatedBy, &a.CreatedAt, &a.UpdatedAt, &a.ItemCount, &effCover); err != nil {
			return nil, err
		}
		if coverID.Valid && coverID.String != "" {
			v := coverID.String
			a.CoverMediaID = &v
		}
		if effCover.Valid && effCover.String != "" {
			u := "/api/media/" + effCover.String + "/thumb"
			a.CoverURL = &u
		}
		albums = append(albums, a)
	}
	return albums, rows.Err()
}

// GetMemoryAlbum returns a single memory album by ID.
func (s *Store) GetMemoryAlbum(ctx context.Context, id int64) (MemoryAlbum, error) {
	var a MemoryAlbum
	var coverID, effCover sql.NullString
	err := s.readDB.QueryRowContext(ctx, `
		SELECT a.id, a.title, a.cover_media_id, a.created_by, a.created_at, a.updated_at,
		       COALESCE((
		           SELECT COUNT(1) FROM messages m
		           WHERE m.album_id = a.id AND m.deleted_at IS NULL
		       ), 0) AS item_count,
		       COALESCE(
		           a.cover_media_id,
		           (SELECT m.media_id FROM messages m
		            WHERE m.album_id = a.id AND m.deleted_at IS NULL AND m.media_id IS NOT NULL
		            ORDER BY m.id DESC LIMIT 1)
		       ) AS effective_cover_id
		FROM memory_albums a
		WHERE a.id = ?
	`, id).Scan(&a.ID, &a.Title, &coverID, &a.CreatedBy, &a.CreatedAt, &a.UpdatedAt, &a.ItemCount, &effCover)
	if errors.Is(err, sql.ErrNoRows) {
		return MemoryAlbum{}, ErrNotFound
	}
	if err != nil {
		return MemoryAlbum{}, err
	}
	if coverID.Valid && coverID.String != "" {
		v := coverID.String
		a.CoverMediaID = &v
	}
	if effCover.Valid && effCover.String != "" {
		u := "/api/media/" + effCover.String + "/thumb"
		a.CoverURL = &u
	}
	return a, nil
}

// CreateMemoryAlbum creates a new memory album.
func (s *Store) CreateMemoryAlbum(ctx context.Context, title string, coverMediaID *string, createdBy int64) (MemoryAlbum, error) {
	title = strings.TrimSpace(title)
	if title == "" || len(title) > 80 {
		return MemoryAlbum{}, fmt.Errorf("%w: album title must be 1..80 chars", ErrInvalidInput)
	}
	if coverMediaID != nil && strings.TrimSpace(*coverMediaID) == "" {
		coverMediaID = nil
	}
	if coverMediaID != nil {
		if _, err := s.GetMediaByID(ctx, *coverMediaID); err != nil {
			return MemoryAlbum{}, err
		}
	}
	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO memory_albums (title, cover_media_id, created_by, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?)
	`, title, coverMediaID, createdBy, now, now)
	if err != nil {
		return MemoryAlbum{}, err
	}
	id, _ := res.LastInsertId()
	return s.GetMemoryAlbum(ctx, id)
}

// UpdateMemoryAlbum updates title and/or cover_media_id on an existing memory album.
func (s *Store) UpdateMemoryAlbum(ctx context.Context, id int64, title *string, coverMediaID *string) (MemoryAlbum, error) {
	a, err := s.GetMemoryAlbum(ctx, id)
	if err != nil {
		return MemoryAlbum{}, err
	}
	if title != nil {
		trimmed := strings.TrimSpace(*title)
		if trimmed == "" || len(trimmed) > 80 {
			return MemoryAlbum{}, fmt.Errorf("%w: album title must be 1..80 chars", ErrInvalidInput)
		}
		a.Title = trimmed
	}
	if coverMediaID != nil {
		if strings.TrimSpace(*coverMediaID) == "" {
			a.CoverMediaID = nil
		} else {
			if _, err := s.GetMediaByID(ctx, *coverMediaID); err != nil {
				return MemoryAlbum{}, err
			}
			v := strings.TrimSpace(*coverMediaID)
			a.CoverMediaID = &v
		}
	}
	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE memory_albums SET title = ?, cover_media_id = ?, updated_at = ? WHERE id = ?
	`, a.Title, a.CoverMediaID, nowMs(), id)
	if err != nil {
		return MemoryAlbum{}, err
	}
	return s.GetMemoryAlbum(ctx, id)
}

// DeleteMemoryAlbum deletes an album (messages keep existing with album_id = NULL via ON DELETE SET NULL).
func (s *Store) DeleteMemoryAlbum(ctx context.Context, id int64) error {
	res, err := s.writeDB.ExecContext(ctx, `DELETE FROM memory_albums WHERE id = ?`, id)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// ListLocketHistory returns paginated Locket photo history ordered newest-first.
func (s *Store) ListLocketHistory(ctx context.Context, beforeID int64, limit int) ([]LocketHistoryItem, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	var rows *sql.Rows
	var err error
	if beforeID > 0 {
		rows, err = s.readDB.QueryContext(ctx, `
			SELECT h.id, h.media_id, h.secondary_media_id, h.caption, h.sender_id, h.created_at, f.thumb_path, f2.thumb_path
			FROM locket_history h
			LEFT JOIN media_files f ON f.id = h.media_id
			LEFT JOIN media_files f2 ON f2.id = h.secondary_media_id
			WHERE h.id < ?
			ORDER BY h.id DESC
			LIMIT ?
		`, beforeID, limit)
	} else {
		rows, err = s.readDB.QueryContext(ctx, `
			SELECT h.id, h.media_id, h.secondary_media_id, h.caption, h.sender_id, h.created_at, f.thumb_path, f2.thumb_path
			FROM locket_history h
			LEFT JOIN media_files f ON f.id = h.media_id
			LEFT JOIN media_files f2 ON f2.id = h.secondary_media_id
			ORDER BY h.id DESC
			LIMIT ?
		`, limit)
	}
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := make([]LocketHistoryItem, 0)
	for rows.Next() {
		var it LocketHistoryItem
		var secID, thumbPath, secThumbPath sql.NullString
		if err := rows.Scan(&it.ID, &it.MediaID, &secID, &it.Caption, &it.SenderID, &it.CreatedAt, &thumbPath, &secThumbPath); err != nil {
			return nil, err
		}
		it.URL = "/api/media/" + it.MediaID
		if thumbPath.Valid && thumbPath.String != "" {
			tu := "/api/media/" + it.MediaID + "/thumb"
			it.ThumbURL = &tu
		}
		if secID.Valid && secID.String != "" {
			it.SecondaryMediaID = secID.String
			it.SecondaryURL = "/api/media/" + secID.String
			if secThumbPath.Valid && secThumbPath.String != "" {
				tu2 := "/api/media/" + secID.String + "/thumb"
				it.SecondaryThumbURL = &tu2
			}
		}
		items = append(items, it)
	}
	return items, rows.Err()
}
