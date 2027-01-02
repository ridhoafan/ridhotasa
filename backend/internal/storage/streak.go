package storage

import (
	"context"
	"database/sql"
	"time"
)

var wibLocation = time.FixedZone("WIB", 7*3600)

// ComputeLocketStreak calculates the live WIB (UTC+7) dual-sender Locket streak
// directly from locket_history, applying up to 2 automatic monthly "Selimut Penjaga Streak"
// freezes across isolated single-day gaps, and persists streak_best in couple_meta.
func (s *Store) ComputeLocketStreak(ctx context.Context) (*LocketStreak, error) {
	now := time.Now().In(wibLocation)
	todayKey := now.Format("2006-01-02")
	monthKey := now.Format("2006-01")

	rows, err := s.readDB.QueryContext(ctx, `
		SELECT sender_id, created_at FROM locket_history ORDER BY created_at ASC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	type dayFlags struct {
		u1 bool
		u2 bool
	}
	byDay := make(map[string]dayFlags)
	totalPhotos := 0
	for rows.Next() {
		var senderID, createdAt int64
		if err := rows.Scan(&senderID, &createdAt); err != nil {
			return nil, err
		}
		totalPhotos++
		dayKey := time.UnixMilli(createdAt).In(wibLocation).Format("2006-01-02")
		f := byDay[dayKey]
		if senderID == 1 {
			f.u1 = true
		} else if senderID == 2 {
			f.u2 = true
		}
		byDay[dayKey] = f
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}

	todayFlags := byDay[todayKey]

	// Build last 7 calendar days (oldest -> today, index 6 is today).
	last7 := make([]bool, 7)
	for i := 0; i < 7; i++ {
		d := now.AddDate(0, 0, -(6 - i)).Format("2006-01-02")
		f := byDay[d]
		last7[i] = f.u1 && f.u2
	}

	// Walk backwards from today (or yesterday if today isn't 2/2 yet) to count current streak.
	// Allow up to 2 automatic monthly freezes across missed days inside the current month.
	const maxMonthlyFreezes = 2
	freezesUsedThisMonth := 0
	usedFreezeRecently := false
	current := 0

	startOffset := 0
	if todayFlags.u1 && todayFlags.u2 {
		current = 1
		startOffset = 1
	} else {
		// Today still in progress — check continuity starting from yesterday.
		startOffset = 1
	}

	for offset := startOffset; offset < 3650; offset++ {
		dayTime := now.AddDate(0, 0, -offset)
		key := dayTime.Format("2006-01-02")
		f := byDay[key]
		if f.u1 && f.u2 {
			current++
			continue
		}
		// Automatic Selimut Penjaga Streak: bridge a missed day if prior day has activity
		// and monthly freeze allowance has not been exhausted.
		prevKey := dayTime.AddDate(0, 0, -1).Format("2006-01-02")
		pf := byDay[prevKey]
		if dayTime.Format("2006-01") == monthKey && freezesUsedThisMonth < maxMonthlyFreezes && pf.u1 && pf.u2 {
			freezesUsedThisMonth++
			if offset == 1 {
				usedFreezeRecently = true
			}
			continue
		}
		break
	}

	freezeLeft := maxMonthlyFreezes - freezesUsedThisMonth
	if freezeLeft < 0 {
		freezeLeft = 0
	}

	var storedBest int
	err = s.readDB.QueryRowContext(ctx, `SELECT streak_best FROM couple_meta WHERE id = 1`).Scan(&storedBest)
	if err != nil && err != sql.ErrNoRows {
		storedBest = 0
	}
	best := storedBest
	if current > best {
		best = current
		_, _ = s.writeDB.ExecContext(ctx, `
			UPDATE couple_meta
			SET streak_best = ?, streak_freeze_month = ?, streak_freeze_left = ?
			WHERE id = 1
		`, best, monthKey, freezeLeft)
	}

	tier := "spark"
	switch {
	case current >= 100:
		tier = "aurora"
	case current >= 30:
		tier = "sakura"
	case current >= 7:
		tier = "gold"
	case current >= 1:
		tier = "warm"
	}

	return &LocketStreak{
		CurrentDays:     current,
		BestDays:        best,
		User1SentToday:  todayFlags.u1,
		User2SentToday:  todayFlags.u2,
		Last7Days:       last7,
		Tier:            tier,
		FreezeLeft:      freezeLeft,
		TotalPhotos:     totalPhotos,
		UsedFreezeToday: usedFreezeRecently,
	}, nil
}
