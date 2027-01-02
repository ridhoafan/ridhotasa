package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"regexp"
	"strings"

	"github.com/google/uuid"
)

var nonSlugRe = regexp.MustCompile(`[^a-z0-9-]+`)

func slugify(name string) string {
	s := strings.ToLower(strings.TrimSpace(name))
	s = strings.ReplaceAll(s, " ", "-")
	s = strings.ReplaceAll(s, "_", "-")
	s = nonSlugRe.ReplaceAllString(s, "")
	s = strings.Trim(s, "-")
	if s == "" {
		return "space"
	}
	if len(s) > 40 {
		s = s[:40]
	}
	return s
}

// ListChannels returns all channels ordered by position, including per-user unread_count
// and partner_last_read_id (for WhatsApp-style read receipts).
func (s *Store) ListChannels(ctx context.Context, userID int64) ([]Channel, error) {
	partnerID := int64(2)
	if userID == 2 {
		partnerID = 1
	}
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT c.id, c.slug, c.name, c.kind, c.icon, c.topic, c.is_system, c.position, c.created_at,
		       COALESCE((
		           SELECT COUNT(1)
		           FROM messages m
		           LEFT JOIN channel_reads cr ON cr.channel_id = c.id AND cr.user_id = ?
		           WHERE m.channel_id = c.id
		             AND m.deleted_at IS NULL
		             AND m.sender_id != ?
		             AND m.id > COALESCE(cr.last_read_message_id, 0)
		       ), 0) AS unread_count,
		       COALESCE((
		           SELECT pr.last_read_message_id
		           FROM channel_reads pr
		           WHERE pr.channel_id = c.id AND pr.user_id = ?
		       ), 0) AS partner_last_read_id
		FROM channels c
		ORDER BY c.position ASC, c.created_at ASC
	`, userID, userID, partnerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	channels := make([]Channel, 0)
	for rows.Next() {
		var ch Channel
		var isSys int
		if err := rows.Scan(&ch.ID, &ch.Slug, &ch.Name, &ch.Kind, &ch.Icon, &ch.Topic, &isSys, &ch.Position, &ch.CreatedAt, &ch.UnreadCount, &ch.PartnerLastReadID); err != nil {
			return nil, err
		}
		ch.IsSystem = isSys == 1
		channels = append(channels, ch)
	}
	return channels, rows.Err()
}

// GetChannel fetches a single channel by ID or slug.
func (s *Store) GetChannel(ctx context.Context, idOrSlug string) (Channel, error) {
	var ch Channel
	var isSys int
	err := s.readDB.QueryRowContext(ctx, `
		SELECT id, slug, name, kind, icon, topic, is_system, position, created_at
		FROM channels WHERE id = ? OR slug = ?
	`, idOrSlug, idOrSlug).Scan(&ch.ID, &ch.Slug, &ch.Name, &ch.Kind, &ch.Icon, &ch.Topic, &isSys, &ch.Position, &ch.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return Channel{}, ErrNotFound
	}
	if err != nil {
		return Channel{}, err
	}
	ch.IsSystem = isSys == 1
	return ch, nil
}

// CreateChannel creates a new custom (non-system) space/channel.
func (s *Store) CreateChannel(ctx context.Context, name, kind, icon string) (Channel, error) {
	name = strings.TrimSpace(name)
	if name == "" || len(name) > 64 {
		return Channel{}, fmt.Errorf("%w: channel name must be 1..64 chars", ErrInvalidInput)
	}
	if kind == "" {
		kind = "chat"
	}
	switch kind {
	case "chat", "watchlist", "memories":
	default:
		return Channel{}, fmt.Errorf("%w: invalid channel kind", ErrInvalidInput)
	}
	if icon == "" {
		icon = "chat_bubble"
	}

	var maxPos sql.NullInt64
	_ = s.readDB.QueryRowContext(ctx, `SELECT MAX(position) FROM channels`).Scan(&maxPos)
	nextPos := int(maxPos.Int64) + 1

	baseSlug := slugify(name)
	slug := baseSlug
	for i := 2; i <= 50; i++ {
		var exists int
		if err := s.readDB.QueryRowContext(ctx, `SELECT COUNT(1) FROM channels WHERE slug = ?`, slug).Scan(&exists); err != nil {
			return Channel{}, err
		}
		if exists == 0 {
			break
		}
		slug = fmt.Sprintf("%s-%d", baseSlug, i)
	}

	id := "ch_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
	now := nowMs()
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO channels (id, slug, name, kind, icon, is_system, position, created_at)
		VALUES (?, ?, ?, ?, ?, 0, ?, ?)
	`, id, slug, name, kind, icon, nextPos, now)
	if err != nil {
		if isUniqueViolation(err) {
			return Channel{}, ErrConflict
		}
		return Channel{}, err
	}
	return Channel{
		ID:          id,
		Slug:        slug,
		Name:        name,
		Kind:        kind,
		Icon:        icon,
		IsSystem:    false,
		Position:    nextPos,
		UnreadCount: 0,
		CreatedAt:   now,
	}, nil
}

// UpdateChannel renames or updates icon/position of an existing channel.
func (s *Store) UpdateChannel(ctx context.Context, id string, name, icon *string, position *int) (Channel, error) {
	return s.UpdateChannelWithTopic(ctx, id, name, icon, nil, position)
}

// UpdateChannelWithTopic renames or updates icon/topic/position of an existing channel.
func (s *Store) UpdateChannelWithTopic(ctx context.Context, id string, name, icon, topic *string, position *int) (Channel, error) {
	ch, err := s.GetChannel(ctx, id)
	if err != nil {
		return Channel{}, err
	}
	if name != nil {
		trimmed := strings.TrimSpace(*name)
		if trimmed == "" || len(trimmed) > 64 {
			return Channel{}, fmt.Errorf("%w: invalid channel name", ErrInvalidInput)
		}
		ch.Name = trimmed
		if !ch.IsSystem {
			ch.Slug = slugify(trimmed)
		}
	}
	if icon != nil && strings.TrimSpace(*icon) != "" {
		ch.Icon = strings.TrimSpace(*icon)
	}
	if topic != nil {
		trimmed := strings.TrimSpace(*topic)
		if len(trimmed) > 160 {
			trimmed = trimmed[:160]
		}
		ch.Topic = trimmed
	}
	if position != nil && *position >= 0 {
		ch.Position = *position
	}
	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE channels SET name = ?, slug = ?, icon = ?, topic = ?, position = ? WHERE id = ?
	`, ch.Name, ch.Slug, ch.Icon, ch.Topic, ch.Position, ch.ID)
	if err != nil {
		if isUniqueViolation(err) {
			return Channel{}, ErrConflict
		}
		return Channel{}, err
	}
	return ch, nil
}

// DeleteChannel deletes a custom channel. Starter system channels are protected.
func (s *Store) DeleteChannel(ctx context.Context, id string) error {
	ch, err := s.GetChannel(ctx, id)
	if err != nil {
		return err
	}
	if ch.IsSystem {
		return ErrSystemChannelDel
	}
	_, err = s.writeDB.ExecContext(ctx, `DELETE FROM channels WHERE id = ? AND is_system = 0`, ch.ID)
	return err
}

// MarkChannelRead advances a user's last_read_message_id for a channel.
func (s *Store) MarkChannelRead(ctx context.Context, channelID string, userID, lastMessageID int64) error {
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO channel_reads (channel_id, user_id, last_read_message_id, updated_at)
		VALUES (?, ?, ?, ?)
		ON CONFLICT(channel_id, user_id) DO UPDATE SET
			last_read_message_id = MAX(channel_reads.last_read_message_id, excluded.last_read_message_id),
			updated_at = excluded.updated_at
	`, channelID, userID, lastMessageID, nowMs())
	return err
}
