package storage

import (
	"context"
	"database/sql"
	"errors"
)

// CreateRelease inserts a new release row into SQLite.
func (s *Store) CreateRelease(ctx context.Context, r ReleaseRecord) error {
	if r.CreatedAt == 0 {
		r.CreatedAt = nowMs()
	}
	mandatoryInt := 0
	if r.Mandatory {
		mandatoryInt = 1
	}
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO releases (
			id, platform, version, version_code, mandatory, release_notes,
			file_path, file_name, size_bytes, sha256, created_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, r.ID, r.Platform, r.Version, r.VersionCode, mandatoryInt, r.ReleaseNotes,
		r.FilePath, r.FileName, r.SizeBytes, r.SHA256, r.CreatedAt)
	if isUniqueViolation(err) {
		return ErrConflict
	}
	return err
}

// GetLatestRelease returns the highest version_code release for a platform.
func (s *Store) GetLatestRelease(ctx context.Context, platform string) (ReleaseRecord, error) {
	var r ReleaseRecord
	var mandatory int
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, platform, version, version_code, mandatory, release_notes,
		       file_path, file_name, size_bytes, sha256, created_at
		FROM releases
		WHERE platform = ?
		ORDER BY version_code DESC
		LIMIT 1
	`, platform).Scan(
		&r.ID, &r.Platform, &r.Version, &r.VersionCode, &mandatory, &r.ReleaseNotes,
		&r.FilePath, &r.FileName, &r.SizeBytes, &r.SHA256, &r.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return ReleaseRecord{}, ErrNotFound
	}
	if err != nil {
		return ReleaseRecord{}, err
	}
	r.Mandatory = mandatory == 1
	return r, nil
}

// GetReleaseByID fetches a release by its unique ID.
func (s *Store) GetReleaseByID(ctx context.Context, id string) (ReleaseRecord, error) {
	var r ReleaseRecord
	var mandatory int
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, platform, version, version_code, mandatory, release_notes,
		       file_path, file_name, size_bytes, sha256, created_at
		FROM releases WHERE id = ?
	`, id).Scan(
		&r.ID, &r.Platform, &r.Version, &r.VersionCode, &mandatory, &r.ReleaseNotes,
		&r.FilePath, &r.FileName, &r.SizeBytes, &r.SHA256, &r.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return ReleaseRecord{}, ErrNotFound
	}
	if err != nil {
		return ReleaseRecord{}, err
	}
	r.Mandatory = mandatory == 1
	return r, nil
}

// ListReleases returns release history optionally filtered by platform.
func (s *Store) ListReleases(ctx context.Context, platform string) ([]ReleaseRecord, error) {
	var rows *sql.Rows
	var err error
	if platform != "" {
		rows, err = s.readDB.QueryContext(ctx, `
			SELECT id, platform, version, version_code, mandatory, release_notes,
			       file_path, file_name, size_bytes, sha256, created_at
			FROM releases WHERE platform = ?
			ORDER BY version_code DESC
		`, platform)
	} else {
		rows, err = s.readDB.QueryContext(ctx, `
			SELECT id, platform, version, version_code, mandatory, release_notes,
			       file_path, file_name, size_bytes, sha256, created_at
			FROM releases
			ORDER BY created_at DESC
		`)
	}
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	list := make([]ReleaseRecord, 0)
	for rows.Next() {
		var r ReleaseRecord
		var mandatory int
		if err := rows.Scan(
			&r.ID, &r.Platform, &r.Version, &r.VersionCode, &mandatory, &r.ReleaseNotes,
			&r.FilePath, &r.FileName, &r.SizeBytes, &r.SHA256, &r.CreatedAt,
		); err != nil {
			return nil, err
		}
		r.Mandatory = mandatory == 1
		list = append(list, r)
	}
	return list, rows.Err()
}

// PruneOldReleases deletes oldest releases beyond keepCount for a platform and returns their file_paths.
func (s *Store) PruneOldReleases(ctx context.Context, platform string, keepCount int) ([]string, error) {
	if keepCount <= 0 {
		return nil, nil
	}
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, file_path
		FROM releases
		WHERE platform = ?
		ORDER BY version_code DESC
		LIMIT -1 OFFSET ?
	`, platform, keepCount)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var ids []string
	var paths []string
	for rows.Next() {
		var id, p string
		if err := rows.Scan(&id, &p); err != nil {
			return nil, err
		}
		ids = append(ids, id)
		paths = append(paths, p)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for _, id := range ids {
		_, _ = s.writeDB.ExecContext(ctx, `DELETE FROM releases WHERE id = ?`, id)
	}
	return paths, nil
}
