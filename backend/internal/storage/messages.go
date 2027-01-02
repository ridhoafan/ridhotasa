package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"sort"
	"strings"
)

// CreateMessageInput defines fields to create a channel message.
type CreateMessageInput struct {
	ChannelID string
	SenderID  int64
	ReplyToID *int64
	Kind      string
	Body      string
	MediaID   *string
	AlbumID   *int64
}

// CreateMessage inserts a message and returns the hydrated Message object.
func (s *Store) CreateMessage(ctx context.Context, in CreateMessageInput) (Message, error) {
	if _, err := s.GetChannel(ctx, in.ChannelID); err != nil {
		return Message{}, err
	}
	if in.AlbumID != nil {
		if _, err := s.GetMemoryAlbum(ctx, *in.AlbumID); err != nil {
			return Message{}, err
		}
	}
	if in.Kind == "" {
		if in.MediaID != nil && *in.MediaID != "" {
			in.Kind = "image"
		} else {
			in.Kind = "text"
		}
	}
	switch in.Kind {
	case "text", "image", "voice", "video", "system", "moment":
	default:
		return Message{}, fmt.Errorf("%w: invalid message kind", ErrInvalidInput)
	}
	if strings.TrimSpace(in.Body) == "" && (in.MediaID == nil || *in.MediaID == "") {
		return Message{}, fmt.Errorf("%w: message body or media_id is required", ErrInvalidInput)
	}

	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO messages (channel_id, sender_id, reply_to_id, kind, body, media_id, album_id, is_pinned, created_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?)
	`, in.ChannelID, in.SenderID, in.ReplyToID, in.Kind, in.Body, in.MediaID, in.AlbumID, now)
	if err != nil {
		return Message{}, err
	}
	id, err := res.LastInsertId()
	if err != nil {
		return Message{}, err
	}
	_ = s.MarkChannelRead(ctx, in.ChannelID, in.SenderID, id)
	return s.GetMessageByID(ctx, id)
}

// CreateSystemMessage creates a system message (e.g. Discord-style call log) in a channel.
func (s *Store) CreateSystemMessage(ctx context.Context, channelID string, senderID int64, body string) (*Message, error) {
	msg, err := s.CreateMessage(ctx, CreateMessageInput{
		ChannelID: channelID,
		SenderID:  senderID,
		Kind:      "system",
		Body:      body,
	})
	if err != nil {
		return nil, err
	}
	return &msg, nil
}

// UpdateSystemMessageBody updates a system message body in-place (e.g. active call -> call ended/missed).
func (s *Store) UpdateSystemMessageBody(ctx context.Context, msgID int64, body string) (*Message, error) {
	if strings.TrimSpace(body) == "" {
		return nil, fmt.Errorf("%w: body cannot be empty", ErrInvalidInput)
	}
	res, err := s.writeDB.ExecContext(ctx, `
		UPDATE messages SET body = ?, edited_at = ?
		WHERE id = ? AND kind = 'system' AND deleted_at IS NULL
	`, body, nowMs(), msgID)
	if err != nil {
		return nil, err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return nil, ErrNotFound
	}
	msg, err := s.GetMessageByID(ctx, msgID)
	if err != nil {
		return nil, err
	}
	return &msg, nil
}

// GetMessageByID returns a single non-deleted message hydrated with media & reactions.
func (s *Store) GetMessageByID(ctx context.Context, id int64) (Message, error) {
	msgs, err := s.queryMessages(ctx, `
		SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
		       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
		       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
		FROM messages m
		LEFT JOIN media_files f ON f.id = m.media_id
		WHERE m.id = ? AND m.deleted_at IS NULL
	`, id)
	if err != nil {
		return Message{}, err
	}
	if len(msgs) == 0 {
		return Message{}, ErrNotFound
	}
	return msgs[0], nil
}

// ListMessages fetches paginated messages for a channel ordered newest-first (id DESC).
func (s *Store) ListMessages(ctx context.Context, channelID string, beforeID int64, limit int) ([]Message, error) {
	return s.ListMessagesFiltered(ctx, channelID, "", beforeID, limit)
}

// ListMessagesFiltered fetches paginated messages for a channel with optional case-insensitive search query.
func (s *Store) ListMessagesFiltered(ctx context.Context, channelID, query string, beforeID int64, limit int) ([]Message, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	q := strings.TrimSpace(query)
	if q != "" {
		like := "%" + strings.ToLower(q) + "%"
		if beforeID > 0 {
			return s.queryMessages(ctx, `
				SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
				       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
				       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
				FROM messages m
				LEFT JOIN media_files f ON f.id = m.media_id
				WHERE m.channel_id = ? AND m.deleted_at IS NULL AND m.id < ? AND LOWER(m.body) LIKE ?
				ORDER BY m.id DESC
				LIMIT ?
			`, channelID, beforeID, like, limit)
		}
		return s.queryMessages(ctx, `
			SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
			       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
			       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
			FROM messages m
			LEFT JOIN media_files f ON f.id = m.media_id
			WHERE m.channel_id = ? AND m.deleted_at IS NULL AND LOWER(m.body) LIKE ?
			ORDER BY m.id DESC
			LIMIT ?
		`, channelID, like, limit)
	}
	if beforeID > 0 {
		return s.queryMessages(ctx, `
			SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
			       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
			       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
			FROM messages m
			LEFT JOIN media_files f ON f.id = m.media_id
			WHERE m.channel_id = ? AND m.deleted_at IS NULL AND m.id < ?
			ORDER BY m.id DESC
			LIMIT ?
		`, channelID, beforeID, limit)
	}
	return s.queryMessages(ctx, `
		SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
		       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
		       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
		FROM messages m
		LEFT JOIN media_files f ON f.id = m.media_id
		WHERE m.channel_id = ? AND m.deleted_at IS NULL
		ORDER BY m.id DESC
		LIMIT ?
	`, channelID, limit)
}

// ListChannelMedia returns media-bearing messages in a channel for the Shared Media Gallery (v1.2.0).
func (s *Store) ListChannelMedia(ctx context.Context, channelID, kind string, limit int) ([]Message, error) {
	if limit <= 0 || limit > 200 {
		limit = 60
	}
	kind = strings.ToLower(strings.TrimSpace(kind))
	if kind != "" {
		return s.queryMessages(ctx, `
			SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
			       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
			       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
			FROM messages m
			INNER JOIN media_files f ON f.id = m.media_id
			WHERE m.channel_id = ? AND m.deleted_at IS NULL AND m.kind = ?
			ORDER BY m.id DESC
			LIMIT ?
		`, channelID, kind, limit)
	}
	return s.queryMessages(ctx, `
		SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
		       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
		       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
		FROM messages m
		INNER JOIN media_files f ON f.id = m.media_id
		WHERE m.channel_id = ? AND m.deleted_at IS NULL
		ORDER BY m.id DESC
		LIMIT ?
	`, channelID, limit)
}

// ListMemories returns messages belonging to # memori (or a specific album), sorted newest or oldest.
func (s *Store) ListMemories(ctx context.Context, albumID *int64, sortOrder string, limit int) ([]Message, error) {
	if limit <= 0 || limit > 200 {
		limit = 100
	}
	orderDir := "DESC"
	if strings.EqualFold(strings.TrimSpace(sortOrder), "oldest") {
		orderDir = "ASC"
	}
	if albumID != nil && *albumID > 0 {
		return s.queryMessages(ctx, `
			SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
			       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
			       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
			FROM messages m
			LEFT JOIN media_files f ON f.id = m.media_id
			WHERE m.album_id = ? AND m.deleted_at IS NULL
			ORDER BY m.id `+orderDir+`
			LIMIT ?
		`, *albumID, limit)
	}
	return s.queryMessages(ctx, `
		SELECT m.id, m.channel_id, m.sender_id, m.reply_to_id, m.kind, m.body,
		       m.media_id, m.album_id, m.is_pinned, m.created_at, m.edited_at,
		       f.id, f.thumb_path, f.mime_type, f.size_bytes, f.original_name, f.width, f.height, f.duration_ms
		FROM messages m
		LEFT JOIN media_files f ON f.id = m.media_id
		WHERE (m.channel_id = 'memori' OR m.album_id IS NOT NULL) AND m.deleted_at IS NULL
		ORDER BY m.id `+orderDir+`
		LIMIT ?
	`, limit)
}

// SetMessageAlbum assigns or clears a message's memory album_id.
func (s *Store) SetMessageAlbum(ctx context.Context, msgID int64, albumID *int64) (Message, error) {
	if _, err := s.GetMessageByID(ctx, msgID); err != nil {
		return Message{}, err
	}
	if albumID != nil {
		if _, err := s.GetMemoryAlbum(ctx, *albumID); err != nil {
			return Message{}, err
		}
	}
	if _, err := s.writeDB.ExecContext(ctx, `UPDATE messages SET album_id = ? WHERE id = ? AND deleted_at IS NULL`, albumID, msgID); err != nil {
		return Message{}, err
	}
	return s.GetMessageByID(ctx, msgID)
}

func (s *Store) queryMessages(ctx context.Context, query string, args ...any) ([]Message, error) {
	rows, err := s.readDB.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	msgs := make([]Message, 0)
	ids := make([]int64, 0)
	for rows.Next() {
		var m Message
		var replyTo, albumID, editedAt sql.NullInt64
		var mediaID, fID, fThumb, fMime, fOrigName sql.NullString
		var fSize, fDur sql.NullInt64
		var fWidth, fHeight sql.NullInt64
		var isPinned int

		if err := rows.Scan(
			&m.ID, &m.ChannelID, &m.SenderID, &replyTo, &m.Kind, &m.Body,
			&mediaID, &albumID, &isPinned, &m.CreatedAt, &editedAt,
			&fID, &fThumb, &fMime, &fSize, &fOrigName, &fWidth, &fHeight, &fDur,
		); err != nil {
			return nil, err
		}
		if replyTo.Valid {
			v := replyTo.Int64
			m.ReplyToID = &v
		}
		if albumID.Valid {
			v := albumID.Int64
			m.AlbumID = &v
		}
		if editedAt.Valid {
			v := editedAt.Int64
			m.EditedAt = &v
		}
		m.IsPinned = isPinned == 1
		m.Reactions = make([]ReactionSummary, 0)

		if fID.Valid && fID.String != "" {
			att := &MediaAttachment{
				ID:           fID.String,
				URL:          "/api/media/" + fID.String,
				MimeType:     fMime.String,
				SizeBytes:    fSize.Int64,
				OriginalName: fOrigName.String,
			}
			if fThumb.Valid && fThumb.String != "" {
				tu := "/api/media/" + fID.String + "/thumb"
				att.ThumbURL = &tu
			}
			if fWidth.Valid {
				w := int(fWidth.Int64)
				att.Width = &w
			}
			if fHeight.Valid {
				h := int(fHeight.Int64)
				att.Height = &h
			}
			if fDur.Valid {
				d := fDur.Int64
				att.DurationMs = &d
			}
			m.Media = att
		}
		msgs = append(msgs, m)
		ids = append(ids, m.ID)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if len(ids) == 0 {
		return msgs, nil
	}

	reactMap, err := s.loadReactionsForMessages(ctx, ids)
	if err != nil {
		return nil, err
	}
	for i := range msgs {
		if r, ok := reactMap[msgs[i].ID]; ok {
			msgs[i].Reactions = r
		}
	}
	return msgs, nil
}

func (s *Store) loadReactionsForMessages(ctx context.Context, messageIDs []int64) (map[int64][]ReactionSummary, error) {
	placeholders := make([]string, len(messageIDs))
	args := make([]any, len(messageIDs))
	for i, id := range messageIDs {
		placeholders[i] = "?"
		args[i] = id
	}
	q := `SELECT message_id, emoji, user_id FROM message_reactions WHERE message_id IN (` + strings.Join(placeholders, ",") + `) ORDER BY created_at ASC, user_id ASC`
	rows, err := s.readDB.QueryContext(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	// Preserve insertion order per emoji
	type emojiBucket struct {
		order []string
		users map[string][]int64
	}
	buckets := make(map[int64]*emojiBucket)
	for rows.Next() {
		var msgID, uid int64
		var emoji string
		if err := rows.Scan(&msgID, &emoji, &uid); err != nil {
			return nil, err
		}
		b, ok := buckets[msgID]
		if !ok {
			b = &emojiBucket{users: make(map[string][]int64)}
			buckets[msgID] = b
		}
		if _, exists := b.users[emoji]; !exists {
			b.order = append(b.order, emoji)
		}
		b.users[emoji] = append(b.users[emoji], uid)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}

	out := make(map[int64][]ReactionSummary, len(buckets))
	for msgID, b := range buckets {
		list := make([]ReactionSummary, 0, len(b.order))
		for _, emoji := range b.order {
			uids := b.users[emoji]
			sort.Slice(uids, func(i, j int) bool { return uids[i] < uids[j] })
			list = append(list, ReactionSummary{Emoji: emoji, UserIDs: uids})
		}
		out[msgID] = list
	}
	return out, nil
}

// UpdateMessageBody edits a message body (only by the original sender).
func (s *Store) UpdateMessageBody(ctx context.Context, messageID, senderID int64, body string) (Message, error) {
	msg, err := s.GetMessageByID(ctx, messageID)
	if err != nil {
		return Message{}, err
	}
	if msg.SenderID != senderID {
		return Message{}, ErrForbidden
	}
	if strings.TrimSpace(body) == "" {
		return Message{}, fmt.Errorf("%w: body cannot be empty", ErrInvalidInput)
	}
	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE messages SET body = ?, edited_at = ? WHERE id = ? AND deleted_at IS NULL
	`, body, nowMs(), messageID)
	if err != nil {
		return Message{}, err
	}
	return s.GetMessageByID(ctx, messageID)
}

// SoftDeleteMessage marks a message deleted (only by the original sender) and returns its channel_id.
func (s *Store) SoftDeleteMessage(ctx context.Context, messageID, senderID int64) (string, error) {
	msg, err := s.GetMessageByID(ctx, messageID)
	if err != nil {
		return "", err
	}
	if msg.SenderID != senderID {
		return "", ErrForbidden
	}
	_, err = s.writeDB.ExecContext(ctx, `UPDATE messages SET deleted_at = ? WHERE id = ?`, nowMs(), messageID)
	if err != nil {
		return "", err
	}
	return msg.ChannelID, nil
}

// SetMessagePin sets or toggles the pinned state of a message.
func (s *Store) SetMessagePin(ctx context.Context, messageID int64, pinned *bool) (Message, error) {
	msg, err := s.GetMessageByID(ctx, messageID)
	if err != nil {
		return Message{}, err
	}
	next := !msg.IsPinned
	if pinned != nil {
		next = *pinned
	}
	val := 0
	if next {
		val = 1
	}
	if _, err := s.writeDB.ExecContext(ctx, `UPDATE messages SET is_pinned = ? WHERE id = ?`, val, messageID); err != nil {
		return Message{}, err
	}
	return s.GetMessageByID(ctx, messageID)
}

// ToggleReaction adds or removes a user's emoji reaction on a message and returns the updated reactions list + channel_id.
func (s *Store) ToggleReaction(ctx context.Context, messageID, userID int64, emoji string) (string, []ReactionSummary, error) {
	emoji = strings.TrimSpace(emoji)
	if emoji == "" || len(emoji) > 32 {
		return "", nil, fmt.Errorf("%w: invalid emoji", ErrInvalidInput)
	}
	msg, err := s.GetMessageByID(ctx, messageID)
	if err != nil {
		return "", nil, err
	}

	var exists int
	err = s.readDB.QueryRowContext(ctx, `
		SELECT COUNT(1) FROM message_reactions WHERE message_id = ? AND user_id = ? AND emoji = ?
	`, messageID, userID, emoji).Scan(&exists)
	if err != nil {
		return "", nil, err
	}
	if exists > 0 {
		if _, err := s.writeDB.ExecContext(ctx, `
			DELETE FROM message_reactions WHERE message_id = ? AND user_id = ? AND emoji = ?
		`, messageID, userID, emoji); err != nil {
			return "", nil, err
		}
	} else {
		if _, err := s.writeDB.ExecContext(ctx, `
			INSERT OR IGNORE INTO message_reactions (message_id, user_id, emoji, created_at)
			VALUES (?, ?, ?, ?)
		`, messageID, userID, emoji, nowMs()); err != nil {
			return "", nil, err
		}
	}

	reactMap, err := s.loadReactionsForMessages(ctx, []int64{messageID})
	if err != nil {
		return "", nil, err
	}
	list := reactMap[messageID]
	if list == nil {
		list = make([]ReactionSummary, 0)
	}
	return msg.ChannelID, list, nil
}

// Ensure ErrNotFound is referenced cleanly.
var _ = errors.Is
