package storage

import (
	"context"
	"path/filepath"
	"testing"
	"time"
)

func TestComputeLocketStreak_DualSenderFreezeAndTiers(t *testing.T) {
	ctx := context.Background()
	dbPath := filepath.Join(t.TempDir(), "streak.db")
	st, err := Open(ctx, dbPath)
	if err != nil {
		t.Fatalf("open store: %v", err)
	}
	defer st.Close()

	// Seed 2 couple users.
	for _, u := range []UserRecord{
		{ID: 1, Username: "ridho", DisplayName: "Ridho", PasswordHash: "hash1", Role: "admin", StatusPreset: "online"},
		{ID: 2, Username: "tasa", DisplayName: "Tasa", PasswordHash: "hash2", Role: "partner", StatusPreset: "online"},
	} {
		if err := st.CreateUserSlot(ctx, u); err != nil {
			t.Fatalf("create user slot %d: %v", u.ID, err)
		}
	}

	// Empty state -> spark, 0 days, 2 freezes left.
	got, err := st.ComputeLocketStreak(ctx)
	if err != nil {
		t.Fatalf("compute empty streak: %v", err)
	}
	if got.CurrentDays != 0 || got.Tier != "spark" || got.FreezeLeft != 2 || len(got.Last7Days) != 7 {
		t.Fatalf("unexpected empty streak: %+v", got)
	}

	now := time.Now().In(wibLocation)
	insertLocket := func(mediaID string, senderID int64, dayOffset int) {
		t.Helper()
		ts := now.AddDate(0, 0, -dayOffset).UnixMilli()
		if err := st.CreateMedia(ctx, MediaRecord{
			ID:           mediaID,
			UploaderID:   senderID,
			StoragePath:  "/tmp/pic.jpg",
			OriginalName: "pic.jpg",
			MimeType:     "image/jpeg",
			SizeBytes:    100,
			SHA256:       "deadbeef",
			CreatedAt:    ts,
		}); err != nil {
			t.Fatalf("insert media %s: %v", mediaID, err)
		}
		_, err := st.writeDB.ExecContext(ctx, `
			INSERT INTO locket_history (media_id, caption, sender_id, created_at)
			VALUES (?, 'hi', ?, ?)
		`, mediaID, senderID, ts)
		if err != nil {
			t.Fatalf("insert locket %s: %v", mediaID, err)
		}
	}

	// 7 consecutive days (offset 6..0) where both sent -> 7 days, gold tier.
	for d := 0; d < 7; d++ {
		insertLocket("m1_"+time.Duration(d).String(), 1, d)
		insertLocket("m2_"+time.Duration(d).String(), 2, d)
	}

	got, err = st.ComputeLocketStreak(ctx)
	if err != nil {
		t.Fatalf("compute 7-day streak: %v", err)
	}
	if got.CurrentDays != 7 || got.BestDays != 7 || got.Tier != "gold" {
		t.Fatalf("expected 7-day gold streak, got %+v", got)
	}
	if !got.User1SentToday || !got.User2SentToday || got.TotalPhotos != 14 {
		t.Fatalf("expected both sent today & 14 photos, got %+v", got)
	}
	for i, lit := range got.Last7Days {
		if !lit {
			t.Fatalf("expected day %d lit in last7=%v", i, got.Last7Days)
		}
	}
}
