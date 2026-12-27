package storage

import (
	"context"
	"database/sql"
	"errors"
)

// CreateMedia inserts a media file metadata record.
func (s *Store) CreateMedia(ctx context.Context, m MediaRecord) error {
	if m.CreatedAt == 0 {
		m.CreatedAt = nowMs()
	}
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO media_files (
			id, uploader_id, storage_path, thumb_path, original_name,
			mime_type, size_bytes, sha256, width, height, duration_ms, created_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, m.ID, m.UploaderID, m.StoragePath, m.ThumbPath, m.OriginalName,
		m.MimeType, m.SizeBytes, m.SHA256, m.Width, m.Height, m.DurationMs, m.CreatedAt)
	return err
}

// GetMediaByID fetches a media record by ID.
func (s *Store) GetMediaByID(ctx context.Context, id string) (MediaRecord, error) {
	var m MediaRecord
	var thumb sql.NullString
	var width, height, dur sql.NullInt64
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, uploader_id, storage_path, thumb_path, original_name,
		       mime_type, size_bytes, sha256, width, height, duration_ms, created_at
		FROM media_files WHERE id = ?
	`, id).Scan(
		&m.ID, &m.UploaderID, &m.StoragePath, &thumb, &m.OriginalName,
		&m.MimeType, &m.SizeBytes, &m.SHA256, &width, &height, &dur, &m.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return MediaRecord{}, ErrNotFound
	}
	if err != nil {
		return MediaRecord{}, err
	}
	if thumb.Valid && thumb.String != "" {
		v := thumb.String
		m.ThumbPath = &v
	}
	if width.Valid {
		v := int(width.Int64)
		m.Width = &v
	}
	if height.Valid {
		v := int(height.Int64)
		m.Height = &v
	}
	if dur.Valid {
		v := dur.Int64
		m.DurationMs = &v
	}
	return m, nil
}
