package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"
)

// ListMilestones returns all couple milestones ordered by pinned first, then target_date ASC.
func (s *Store) ListMilestones(ctx context.Context) ([]CoupleMilestone, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, title, target_date, icon, kind, is_pinned_widget, created_by, created_at, updated_at
		FROM couple_milestones
		ORDER BY is_pinned_widget DESC, target_date ASC, id ASC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	list := make([]CoupleMilestone, 0)
	for rows.Next() {
		var m CoupleMilestone
		var pinned int
		if err := rows.Scan(&m.ID, &m.Title, &m.TargetDate, &m.Icon, &m.Kind, &pinned, &m.CreatedBy, &m.CreatedAt, &m.UpdatedAt); err != nil {
			return nil, err
		}
		m.IsPinnedWidget = pinned == 1
		list = append(list, m)
	}
	return list, rows.Err()
}

// GetMilestone returns a single couple milestone by ID.
func (s *Store) GetMilestone(ctx context.Context, id int64) (CoupleMilestone, error) {
	var m CoupleMilestone
	var pinned int
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, title, target_date, icon, kind, is_pinned_widget, created_by, created_at, updated_at
		FROM couple_milestones WHERE id = ?
	`, id).Scan(&m.ID, &m.Title, &m.TargetDate, &m.Icon, &m.Kind, &pinned, &m.CreatedBy, &m.CreatedAt, &m.UpdatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return CoupleMilestone{}, ErrNotFound
	}
	if err != nil {
		return CoupleMilestone{}, err
	}
	m.IsPinnedWidget = pinned == 1
	return m, nil
}

// CreateMilestone inserts a new couple milestone. When IsPinnedWidget is true,
// all other milestones are unpinned and couple_meta.next_meetup_at/label are synced atomically.
func (s *Store) CreateMilestone(ctx context.Context, m CoupleMilestone) (CoupleMilestone, error) {
	m.Title = strings.TrimSpace(m.Title)
	if m.Title == "" || len(m.Title) > 80 {
		return CoupleMilestone{}, fmt.Errorf("%w: title must be 1..80 chars", ErrInvalidInput)
	}
	m.TargetDate = strings.TrimSpace(m.TargetDate)
	parsedDate, err := time.Parse("2006-01-02", m.TargetDate)
	if err != nil {
		return CoupleMilestone{}, fmt.Errorf("%w: target_date must be YYYY-MM-DD", ErrInvalidInput)
	}
	if m.Icon == "" {
		m.Icon = "heart"
	}
	if m.Kind == "" {
		m.Kind = "countdown"
	}
	switch m.Kind {
	case "countdown", "anniversary":
	default:
		return CoupleMilestone{}, fmt.Errorf("%w: kind must be countdown or anniversary", ErrInvalidInput)
	}

	now := nowMs()
	pinnedInt := 0
	if m.IsPinnedWidget {
		pinnedInt = 1
	}

	tx, err := s.writeDB.BeginTx(ctx, nil)
	if err != nil {
		return CoupleMilestone{}, err
	}
	defer tx.Rollback()

	if m.IsPinnedWidget {
		if _, err := tx.ExecContext(ctx, `UPDATE couple_milestones SET is_pinned_widget = 0 WHERE is_pinned_widget = 1`); err != nil {
			return CoupleMilestone{}, err
		}
		if err := syncPinnedMilestoneToMetaTx(ctx, tx, m.Title, parsedDate, now); err != nil {
			return CoupleMilestone{}, err
		}
	}

	res, err := tx.ExecContext(ctx, `
		INSERT INTO couple_milestones (title, target_date, icon, kind, is_pinned_widget, created_by, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, m.Title, m.TargetDate, m.Icon, m.Kind, pinnedInt, m.CreatedBy, now, now)
	if err != nil {
		return CoupleMilestone{}, err
	}
	id, _ := res.LastInsertId()

	if err := tx.Commit(); err != nil {
		return CoupleMilestone{}, err
	}
	return s.GetMilestone(ctx, id)
}

// UpdateMilestone updates fields on an existing couple milestone.
// If isPinnedWidget is set to true, unpins other milestones and syncs couple_meta atomically.
func (s *Store) UpdateMilestone(ctx context.Context, id int64, title, targetDate, icon, kind *string, isPinnedWidget *bool) (CoupleMilestone, error) {
	m, err := s.GetMilestone(ctx, id)
	if err != nil {
		return CoupleMilestone{}, err
	}
	if title != nil {
		trimmed := strings.TrimSpace(*title)
		if trimmed == "" || len(trimmed) > 80 {
			return CoupleMilestone{}, fmt.Errorf("%w: title must be 1..80 chars", ErrInvalidInput)
		}
		m.Title = trimmed
	}
	if targetDate != nil {
		trimmed := strings.TrimSpace(*targetDate)
		if _, err := time.Parse("2006-01-02", trimmed); err != nil {
			return CoupleMilestone{}, fmt.Errorf("%w: target_date must be YYYY-MM-DD", ErrInvalidInput)
		}
		m.TargetDate = trimmed
	}
	if icon != nil && strings.TrimSpace(*icon) != "" {
		m.Icon = strings.TrimSpace(*icon)
	}
	if kind != nil {
		switch *kind {
		case "countdown", "anniversary":
			m.Kind = *kind
		default:
			return CoupleMilestone{}, fmt.Errorf("%w: kind must be countdown or anniversary", ErrInvalidInput)
		}
	}
	if isPinnedWidget != nil {
		m.IsPinnedWidget = *isPinnedWidget
	}

	parsedDate, err := time.Parse("2006-01-02", m.TargetDate)
	if err != nil {
		return CoupleMilestone{}, fmt.Errorf("%w: target_date must be YYYY-MM-DD", ErrInvalidInput)
	}

	now := nowMs()
	pinnedInt := 0
	if m.IsPinnedWidget {
		pinnedInt = 1
	}

	tx, err := s.writeDB.BeginTx(ctx, nil)
	if err != nil {
		return CoupleMilestone{}, err
	}
	defer tx.Rollback()

	if m.IsPinnedWidget {
		if _, err := tx.ExecContext(ctx, `UPDATE couple_milestones SET is_pinned_widget = 0 WHERE is_pinned_widget = 1 AND id != ?`, id); err != nil {
			return CoupleMilestone{}, err
		}
		if err := syncPinnedMilestoneToMetaTx(ctx, tx, m.Title, parsedDate, now); err != nil {
			return CoupleMilestone{}, err
		}
	}

	if _, err := tx.ExecContext(ctx, `
		UPDATE couple_milestones
		SET title = ?, target_date = ?, icon = ?, kind = ?, is_pinned_widget = ?, updated_at = ?
		WHERE id = ?
	`, m.Title, m.TargetDate, m.Icon, m.Kind, pinnedInt, now, id); err != nil {
		return CoupleMilestone{}, err
	}
	if err := tx.Commit(); err != nil {
		return CoupleMilestone{}, err
	}
	return s.GetMilestone(ctx, id)
}

// DeleteMilestone deletes a couple milestone by ID.
func (s *Store) DeleteMilestone(ctx context.Context, id int64) error {
	res, err := s.writeDB.ExecContext(ctx, `DELETE FROM couple_milestones WHERE id = ?`, id)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

func syncPinnedMilestoneToMetaTx(ctx context.Context, tx *sql.Tx, title string, targetDate time.Time, now int64) error {
	targetMs := targetDate.UTC().UnixMilli()
	_, err := tx.ExecContext(ctx, `
		UPDATE couple_meta
		SET next_meetup_at = ?, next_meetup_label = ?, updated_at = ?
		WHERE id = 1
	`, targetMs, title, now)
	return err
}
