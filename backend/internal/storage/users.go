package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
)

// CountUsers returns the number of provisioned users (0, 1, or 2).
func (s *Store) CountUsers(ctx context.Context) (int, error) {
	var n int
	err := s.readDB.QueryRowContext(ctx, `SELECT COUNT(1) FROM users`).Scan(&n)
	return n, err
}

// CreateUserSlot inserts one of the 2 fixed user slots (id must be 1 or 2).
func (s *Store) CreateUserSlot(ctx context.Context, u UserRecord) error {
	if u.ID != 1 && u.ID != 2 {
		return fmt.Errorf("%w: user slot must be 1 or 2", ErrInvalidInput)
	}
	now := nowMs()
	if u.CreatedAt == 0 {
		u.CreatedAt = now
	}
	if u.StatusPreset == "" {
		u.StatusPreset = "online"
	}
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO users (id, username, display_name, password_hash, role, avatar_media_id, status_preset, status_text, status_updated_at, last_seen_at, created_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, u.ID, u.Username, u.DisplayName, u.PasswordHash, u.Role, u.AvatarMediaID, u.StatusPreset, u.StatusText, now, now, u.CreatedAt)
	if isUniqueViolation(err) {
		return ErrConflict
	}
	return err
}

// ListSlotCards returns minimal public profile cards for the 2 fixed accounts.
func (s *Store) ListSlotCards(ctx context.Context) ([]SlotCard, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, username, display_name, role, avatar_media_id
		FROM users
		ORDER BY id ASC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	cards := make([]SlotCard, 0, 2)
	for rows.Next() {
		var c SlotCard
		var avatarMediaID sql.NullString
		if err := rows.Scan(&c.ID, &c.Username, &c.DisplayName, &c.Role, &avatarMediaID); err != nil {
			return nil, err
		}
		if avatarMediaID.Valid && avatarMediaID.String != "" {
			u := "/api/media/" + avatarMediaID.String + "/thumb"
			c.AvatarURL = &u
		}
		cards = append(cards, c)
	}
	return cards, rows.Err()
}

// GetUserByID fetches a user record by fixed slot id (1 or 2).
func (s *Store) GetUserByID(ctx context.Context, id int64) (UserRecord, error) {
	return s.scanUser(s.readDB.QueryRowContext(ctx, `
		SELECT id, username, display_name, password_hash, role, avatar_media_id,
		       status_preset, status_text, status_updated_at, status_expires_at,
		       mood_emoji, mood_label, mood_note, mood_updated_at,
		       last_seen_at, created_at
		FROM users WHERE id = ?
	`, id))
}

// GetUserByUsername fetches a user record by username (case-insensitive).
func (s *Store) GetUserByUsername(ctx context.Context, username string) (UserRecord, error) {
	return s.scanUser(s.readDB.QueryRowContext(ctx, `
		SELECT id, username, display_name, password_hash, role, avatar_media_id,
		       status_preset, status_text, status_updated_at, status_expires_at,
		       mood_emoji, mood_label, mood_note, mood_updated_at,
		       last_seen_at, created_at
		FROM users WHERE LOWER(username) = LOWER(?)
	`, username))
}

// GetPartnerByUserID returns the other fixed account (1 -> 2, 2 -> 1).
func (s *Store) GetPartnerByUserID(ctx context.Context, userID int64) (UserRecord, error) {
	partnerID := int64(2)
	if userID == 2 {
		partnerID = 1
	}
	return s.GetUserByID(ctx, partnerID)
}

func (s *Store) scanUser(row *sql.Row) (UserRecord, error) {
	var u UserRecord
	var avatar sql.NullString
	var statusExpires sql.NullInt64
	err := row.Scan(
		&u.ID, &u.Username, &u.DisplayName, &u.PasswordHash, &u.Role,
		&avatar, &u.StatusPreset, &u.StatusText, &u.StatusUpdatedAt, &statusExpires,
		&u.MoodEmoji, &u.MoodLabel, &u.MoodNote, &u.MoodUpdatedAt,
		&u.LastSeenAt, &u.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return UserRecord{}, ErrNotFound
	}
	if err != nil {
		return UserRecord{}, err
	}
	if avatar.Valid && avatar.String != "" {
		v := avatar.String
		u.AvatarMediaID = &v
	}
	if statusExpires.Valid && statusExpires.Int64 > 0 {
		v := statusExpires.Int64
		u.StatusExpiresAt = &v
	}
	return u, nil
}

// UpdateUserPasswordHash updates a user's Argon2id password hash.
func (s *Store) UpdateUserPasswordHash(ctx context.Context, userID int64, hash string) error {
	res, err := s.writeDB.ExecContext(ctx, `UPDATE users SET password_hash = ? WHERE id = ?`, hash, userID)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// UpdateUserProfile updates display_name and/or avatar_media_id.
func (s *Store) UpdateUserProfile(ctx context.Context, userID int64, displayName *string, avatarMediaID *string) (UserRecord, error) {
	u, err := s.GetUserByID(ctx, userID)
	if err != nil {
		return UserRecord{}, err
	}
	if displayName != nil {
		u.DisplayName = *displayName
	}
	if avatarMediaID != nil {
		if *avatarMediaID == "" {
			u.AvatarMediaID = nil
		} else {
			v := *avatarMediaID
			u.AvatarMediaID = &v
		}
	}
	_, err = s.writeDB.ExecContext(ctx, `
		UPDATE users SET display_name = ?, avatar_media_id = ? WHERE id = ?
	`, u.DisplayName, u.AvatarMediaID, userID)
	if err != nil {
		return UserRecord{}, err
	}
	return u, nil
}

// UpdateUserStatus updates status_preset and status_text (without expiry).
func (s *Store) UpdateUserStatus(ctx context.Context, userID int64, preset, text string) (UserRecord, error) {
	return s.UpdateUserStatusWithExpiry(ctx, userID, preset, text, nil)
}

// UpdateUserStatusWithExpiry updates status_preset, status_text, and optional status_expires_at.
func (s *Store) UpdateUserStatusWithExpiry(ctx context.Context, userID int64, preset, text string, expiresAt *int64) (UserRecord, error) {
	switch preset {
	case "online", "busy", "nobar", "sleep", "offline":
	default:
		return UserRecord{}, fmt.Errorf("%w: invalid status_preset", ErrInvalidInput)
	}
	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		UPDATE users
		SET status_preset = ?, status_text = ?, status_updated_at = ?, status_expires_at = ?, last_seen_at = ?
		WHERE id = ?
	`, preset, text, now, expiresAt, now, userID)
	if err != nil {
		return UserRecord{}, err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return UserRecord{}, ErrNotFound
	}
	return s.GetUserByID(ctx, userID)
}

// UpdateUserMood updates daily mood check-in fields (v1.2.0).
func (s *Store) UpdateUserMood(ctx context.Context, userID int64, emoji, label, note string) (UserRecord, error) {
	now := nowMs()
	res, err := s.writeDB.ExecContext(ctx, `
		UPDATE users
		SET mood_emoji = ?, mood_label = ?, mood_note = ?, mood_updated_at = ?, last_seen_at = ?
		WHERE id = ?
	`, emoji, label, note, now, now, userID)
	if err != nil {
		return UserRecord{}, err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return UserRecord{}, ErrNotFound
	}
	return s.GetUserByID(ctx, userID)
}

// TouchUserLastSeen updates last_seen_at to now.
func (s *Store) TouchUserLastSeen(ctx context.Context, userID int64) error {
	_, err := s.writeDB.ExecContext(ctx, `UPDATE users SET last_seen_at = ? WHERE id = ?`, nowMs(), userID)
	return err
}

// --- Devices & Pairing Codes ---

// CreateDevice inserts a new authenticated device session.
func (s *Store) CreateDevice(ctx context.Context, d Device) error {
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO devices (
			id, user_id, device_name, platform, app_version,
			refresh_token_hash, prev_refresh_token_hash, prev_refresh_grace_until,
			fcm_token, fcm_updated_at, last_active_at, expires_at, revoked_at, created_at
		) VALUES (?, ?, ?, ?, ?, ?, NULL, 0, ?, ?, ?, ?, NULL, ?)
	`, d.ID, d.UserID, d.DeviceName, d.Platform, d.AppVersion,
		d.RefreshTokenHash, d.FCMToken, d.FCMUpdatedAt, d.LastActiveAt, d.ExpiresAt, d.CreatedAt)
	return err
}

// GetDeviceByID fetches a device by ID.
func (s *Store) GetDeviceByID(ctx context.Context, deviceID string) (Device, error) {
	return s.scanDevice(s.readDB.QueryRowContext(ctx, `
		SELECT id, user_id, device_name, platform, app_version,
		       refresh_token_hash, prev_refresh_token_hash, prev_refresh_grace_until,
		       fcm_token, fcm_updated_at, last_active_at, expires_at, revoked_at, created_at
		FROM devices WHERE id = ?
	`, deviceID))
}

// GetDeviceByRefreshHash finds a device matching either the current refresh token hash
// or the previous hash within its grace window.
func (s *Store) GetDeviceByRefreshHash(ctx context.Context, tokenHash string, now int64) (Device, bool, error) {
	d, err := s.scanDevice(s.readDB.QueryRowContext(ctx, `
		SELECT id, user_id, device_name, platform, app_version,
		       refresh_token_hash, prev_refresh_token_hash, prev_refresh_grace_until,
		       fcm_token, fcm_updated_at, last_active_at, expires_at, revoked_at, created_at
		FROM devices
		WHERE refresh_token_hash = ?
		   OR (prev_refresh_token_hash = ? AND prev_refresh_grace_until >= ?)
	`, tokenHash, tokenHash, now))
	if err != nil {
		return Device{}, false, err
	}
	isGraceHit := d.RefreshTokenHash != tokenHash
	return d, isGraceHit, nil
}

// RotateDeviceRefreshToken updates refresh_token_hash and stores the previous hash for a grace window.
func (s *Store) RotateDeviceRefreshToken(ctx context.Context, deviceID, oldHash, newHash string, graceUntil, newExpiresAt int64) error {
	_, err := s.writeDB.ExecContext(ctx, `
		UPDATE devices
		SET refresh_token_hash = ?,
		    prev_refresh_token_hash = ?,
		    prev_refresh_grace_until = ?,
		    last_active_at = ?,
		    expires_at = ?
		WHERE id = ? AND revoked_at IS NULL
	`, newHash, oldHash, graceUntil, nowMs(), newExpiresAt, deviceID)
	return err
}

// ListDevicesByUser lists all non-revoked devices for a user.
func (s *Store) ListDevicesByUser(ctx context.Context, userID int64) ([]Device, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT id, user_id, device_name, platform, app_version,
		       refresh_token_hash, prev_refresh_token_hash, prev_refresh_grace_until,
		       fcm_token, fcm_updated_at, last_active_at, expires_at, revoked_at, created_at
		FROM devices
		WHERE user_id = ? AND revoked_at IS NULL
		ORDER BY last_active_at DESC
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	list := make([]Device, 0)
	for rows.Next() {
		d, err := scanDeviceRows(rows)
		if err != nil {
			return nil, err
		}
		list = append(list, d)
	}
	return list, rows.Err()
}

// ListRevokedDeviceIDs returns all revoked device IDs to seed the in-memory revocation map on boot.
func (s *Store) ListRevokedDeviceIDs(ctx context.Context) ([]string, error) {
	rows, err := s.readDB.QueryContext(ctx, `SELECT id FROM devices WHERE revoked_at IS NOT NULL`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

// RevokeDevice marks a device revoked. Returns ErrNotFound if not found or owned by another user.
func (s *Store) RevokeDevice(ctx context.Context, userID int64, deviceID string) error {
	res, err := s.writeDB.ExecContext(ctx, `
		UPDATE devices SET revoked_at = ?, fcm_token = NULL
		WHERE id = ? AND user_id = ? AND revoked_at IS NULL
	`, nowMs(), deviceID, userID)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// UpdateDeviceFCMToken stores or updates a device's FCM registration token.
func (s *Store) UpdateDeviceFCMToken(ctx context.Context, userID int64, deviceID, fcmToken string) error {
	var tokenVal any
	if fcmToken != "" {
		tokenVal = fcmToken
	}
	res, err := s.writeDB.ExecContext(ctx, `
		UPDATE devices
		SET fcm_token = ?, fcm_updated_at = ?, last_active_at = ?
		WHERE id = ? AND user_id = ? AND revoked_at IS NULL
	`, tokenVal, nowMs(), nowMs(), deviceID, userID)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// ClearDeviceFCMToken prunes a dead/unregistered FCM token across devices.
func (s *Store) ClearDeviceFCMToken(ctx context.Context, fcmToken string) error {
	_, err := s.writeDB.ExecContext(ctx, `UPDATE devices SET fcm_token = NULL WHERE fcm_token = ?`, fcmToken)
	return err
}

// ListActiveFCMTokens returns all non-empty FCM tokens for active devices of a user.
func (s *Store) ListActiveFCMTokens(ctx context.Context, userID int64) ([]string, error) {
	rows, err := s.readDB.QueryContext(ctx, `
		SELECT DISTINCT fcm_token
		FROM devices
		WHERE user_id = ?
		  AND revoked_at IS NULL
		  AND fcm_token IS NOT NULL
		  AND fcm_token != ''
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var tokens []string
	for rows.Next() {
		var t string
		if err := rows.Scan(&t); err != nil {
			return nil, err
		}
		tokens = append(tokens, t)
	}
	return tokens, rows.Err()
}

// CreatePairingCode stores a single-use hashed pairing code.
func (s *Store) CreatePairingCode(ctx context.Context, codeHash string, targetUserID, createdBy, expiresAt int64) error {
	_, err := s.writeDB.ExecContext(ctx, `
		INSERT INTO pairing_codes (code_hash, target_user_id, created_by, expires_at, used_at, created_at)
		VALUES (?, ?, ?, ?, NULL, ?)
	`, codeHash, targetUserID, createdBy, expiresAt, nowMs())
	return err
}

// ConsumePairingCode atomically marks an active pairing code as used and returns its target_user_id.
func (s *Store) ConsumePairingCode(ctx context.Context, codeHash string) (int64, error) {
	tx, err := s.writeDB.BeginTx(ctx, nil)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback()

	var targetUserID int64
	var expiresAt int64
	var usedAt sql.NullInt64
	err = tx.QueryRowContext(ctx, `
		SELECT target_user_id, expires_at, used_at FROM pairing_codes WHERE code_hash = ?
	`, codeHash).Scan(&targetUserID, &expiresAt, &usedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, ErrNotFound
	}
	if err != nil {
		return 0, err
	}
	now := nowMs()
	if usedAt.Valid || now > expiresAt {
		return 0, ErrForbidden
	}
	if _, err := tx.ExecContext(ctx, `UPDATE pairing_codes SET used_at = ? WHERE code_hash = ?`, now, codeHash); err != nil {
		return 0, err
	}
	if err := tx.Commit(); err != nil {
		return 0, err
	}
	return targetUserID, nil
}

func (s *Store) scanDevice(row *sql.Row) (Device, error) {
	var d Device
	var prevHash, fcm sql.NullString
	var revoked sql.NullInt64
	err := row.Scan(
		&d.ID, &d.UserID, &d.DeviceName, &d.Platform, &d.AppVersion,
		&d.RefreshTokenHash, &prevHash, &d.PrevRefreshGraceUntil,
		&fcm, &d.FCMUpdatedAt, &d.LastActiveAt, &d.ExpiresAt, &revoked, &d.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return Device{}, ErrNotFound
	}
	if err != nil {
		return Device{}, err
	}
	if prevHash.Valid {
		v := prevHash.String
		d.PrevRefreshTokenHash = &v
	}
	if fcm.Valid && fcm.String != "" {
		v := fcm.String
		d.FCMToken = &v
		d.HasFCMToken = true
	}
	if revoked.Valid {
		v := revoked.Int64
		d.RevokedAt = &v
	}
	return d, nil
}

func scanDeviceRows(rows *sql.Rows) (Device, error) {
	var d Device
	var prevHash, fcm sql.NullString
	var revoked sql.NullInt64
	err := rows.Scan(
		&d.ID, &d.UserID, &d.DeviceName, &d.Platform, &d.AppVersion,
		&d.RefreshTokenHash, &prevHash, &d.PrevRefreshGraceUntil,
		&fcm, &d.FCMUpdatedAt, &d.LastActiveAt, &d.ExpiresAt, &revoked, &d.CreatedAt,
	)
	if err != nil {
		return Device{}, err
	}
	if prevHash.Valid {
		v := prevHash.String
		d.PrevRefreshTokenHash = &v
	}
	if fcm.Valid && fcm.String != "" {
		v := fcm.String
		d.FCMToken = &v
		d.HasFCMToken = true
	}
	if revoked.Valid {
		v := revoked.Int64
		d.RevokedAt = &v
	}
	return d, nil
}
