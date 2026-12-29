package storage_test

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"sync"
	"testing"

	"ridhotasa/backend/internal/storage"
)

func openTestStore(t *testing.T) *storage.Store {
	t.Helper()
	dbPath := filepath.Join(t.TempDir(), "ridhotasa_test.db")
	store, err := storage.Open(context.Background(), dbPath)
	if err != nil {
		t.Fatalf("storage.Open: %v", err)
	}
	t.Cleanup(func() { _ = store.Close() })
	return store
}

func seedTwoUsers(t *testing.T, store *storage.Store) {
	t.Helper()
	ctx := context.Background()
	for _, u := range []storage.UserRecord{
		{ID: 1, Username: "ridho", DisplayName: "Ridho", PasswordHash: "hash1", Role: "admin", StatusPreset: "online"},
		{ID: 2, Username: "tasa", DisplayName: "Tasa", PasswordHash: "hash2", Role: "partner", StatusPreset: "online"},
	} {
		if err := store.CreateUserSlot(ctx, u); err != nil {
			t.Fatalf("CreateUserSlot(%d): %v", u.ID, err)
		}
	}
}

func TestTwoPersonHardCap(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)

	// Attempting to insert a 3rd user must fail at DB constraint / validation level.
	err := store.CreateUserSlot(context.Background(), storage.UserRecord{
		ID: 3, Username: "stranger", DisplayName: "Stranger", PasswordHash: "hash3", Role: "partner", StatusPreset: "online",
	})
	if err == nil {
		t.Fatalf("expected error inserting 3rd user slot, got nil")
	}

	cnt, err := store.CountUsers(context.Background())
	if err != nil {
		t.Fatalf("CountUsers: %v", err)
	}
	if cnt != 2 {
		t.Fatalf("CountUsers = %d, want 2", cnt)
	}
}

func TestChannelsCRUD_SystemProtection(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)
	ctx := context.Background()

	list, err := store.ListChannels(ctx, 1)
	if err != nil {
		t.Fatalf("ListChannels: %v", err)
	}
	if len(list) < 3 {
		t.Fatalf("expected at least 3 seeded system channels, got %d", len(list))
	}

	// System channels must be protected from deletion.
	for _, sysID := range []string{"obrolan", "watchlist", "memori"} {
		err := store.DeleteChannel(ctx, sysID)
		if !errors.Is(err, storage.ErrSystemChannelDel) {
			t.Fatalf("DeleteChannel(%q) = %v, want ErrSystemChannelDel", sysID, err)
		}
	}

	// Create, rename, and delete custom channel.
	ch, err := store.CreateChannel(ctx, "kuliner-date", "chat", "ramen")
	if err != nil {
		t.Fatalf("CreateChannel: %v", err)
	}
	if ch.IsSystem || ch.Slug != "kuliner-date" {
		t.Fatalf("unexpected custom channel: %+v", ch)
	}

	newName := "kuliner-bandung"
	updated, err := store.UpdateChannel(ctx, ch.ID, &newName, nil, nil)
	if err != nil {
		t.Fatalf("UpdateChannel: %v", err)
	}
	if updated.Name != newName || updated.Slug != "kuliner-bandung" {
		t.Fatalf("UpdateChannel mismatch: %+v", updated)
	}

	if err := store.DeleteChannel(ctx, ch.ID); err != nil {
		t.Fatalf("DeleteChannel(custom): %v", err)
	}
	if _, err := store.GetChannel(ctx, ch.ID); !errors.Is(err, storage.ErrNotFound) {
		t.Fatalf("expected ErrNotFound after delete, got %v", err)
	}
}

func TestLocketAndWidgetSnapshot(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)
	ctx := context.Background()

	thumb := "thumbs/med_locket_1.jpg"
	if err := store.CreateMedia(ctx, storage.MediaRecord{
		ID:           "med_locket_1",
		UploaderID:   1,
		StoragePath:  "media/med_locket_1.jpg",
		ThumbPath:    &thumb,
		OriginalName: "kopi.jpg",
		MimeType:     "image/jpeg",
		SizeBytes:    12345,
		SHA256:       "abc123",
	}); err != nil {
		t.Fatalf("CreateMedia: %v", err)
	}

	anniv := "2024-06-14"
	note := "Jangan lupa minum air putih ya sayang"
	label := "Ketemu di Bandung"
	meetup := int64(1736812800000)
	if _, err := store.UpdateCoupleMeta(ctx, storage.UpdateCoupleMetaInput{
		AnniversaryDate: &anniv,
		NextMeetupAt:    &meetup,
		NextMeetupLabel: &label,
		PinnedNote:      &note,
		ActorUserID:     1,
	}); err != nil {
		t.Fatalf("UpdateCoupleMeta: %v", err)
	}

	if _, err := store.UpdateLocketPhoto(ctx, "med_locket_1", "Kopi pagi buat kamu", 1); err != nil {
		t.Fatalf("UpdateLocketPhoto: %v", err)
	}

	// Fetch widget snapshot from partner (user 2) perspective.
	snap, err := store.GetWidgetSnapshot(ctx, 2, true, true)
	if err != nil {
		t.Fatalf("GetWidgetSnapshot: %v", err)
	}
	if snap.Partner.ID != 1 || !snap.Partner.IsOnline || !snap.InVoiceRoom {
		t.Fatalf("unexpected partner state in widget snapshot: %+v", snap)
	}
	if snap.PinnedNote != note || snap.NextMeetupLabel != label || snap.DayCount <= 0 {
		t.Fatalf("unexpected couple meta in snapshot: %+v", snap)
	}
	if snap.LocketPhoto == nil || snap.LocketPhoto.MediaID != "med_locket_1" || snap.LocketPhoto.Caption != "Kopi pagi buat kamu" {
		t.Fatalf("unexpected locket photo: %+v", snap.LocketPhoto)
	}
	if snap.LocketPhoto.ThumbURL == nil || *snap.LocketPhoto.ThumbURL != "/api/media/med_locket_1/thumb" {
		t.Fatalf("unexpected locket thumb_url: %v", snap.LocketPhoto.ThumbURL)
	}
}

func TestSQLiteWAL_ConcurrentReadWrite(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)
	ctx := context.Background()

	const writers = 4
	const readers = 4
	const iters = 10

	var wg sync.WaitGroup
	errCh := make(chan error, (writers+readers)*iters)

	for w := 0; w < writers; w++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			sender := int64((worker % 2) + 1)
			for i := 0; i < iters; i++ {
				if _, err := store.CreateMessage(ctx, storage.CreateMessageInput{
					ChannelID: "obrolan",
					SenderID:  sender,
					Kind:      "text",
					Body:      fmt.Sprintf("msg-%d-%d", worker, i),
				}); err != nil {
					errCh <- fmt.Errorf("CreateMessage: %w", err)
					return
				}
				if _, err := store.CreateChecklistItem(ctx, fmt.Sprintf("idea-%d-%d", worker, i), sender); err != nil {
					errCh <- fmt.Errorf("CreateChecklistItem: %w", err)
					return
				}
			}
		}(w)
	}

	for r := 0; r < readers; r++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			uid := int64((worker % 2) + 1)
			for i := 0; i < iters; i++ {
				if _, err := store.ListMessages(ctx, "obrolan", 0, 20); err != nil {
					errCh <- fmt.Errorf("ListMessages: %w", err)
					return
				}
				if _, err := store.ListChannels(ctx, uid); err != nil {
					errCh <- fmt.Errorf("ListChannels: %w", err)
					return
				}
				if _, err := store.ListChecklist(ctx); err != nil {
					errCh <- fmt.Errorf("ListChecklist: %w", err)
					return
				}
			}
		}(r)
	}

	wg.Wait()
	close(errCh)
	for err := range errCh {
		t.Fatalf("concurrent SQLite WAL error: %v", err)
	}

	msgs, err := store.ListMessages(ctx, "obrolan", 0, 200)
	if err != nil {
		t.Fatalf("ListMessages final: %v", err)
	}
	if len(msgs) != writers*iters {
		t.Fatalf("got %d messages, want %d", len(msgs), writers*iters)
	}
}

func TestV110_MemoryAlbumsAndSystemMessages(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)
	ctx := context.Background()

	album, err := store.CreateMemoryAlbum(ctx, "Liburan Bandung", nil, 1)
	if err != nil {
		t.Fatalf("CreateMemoryAlbum: %v", err)
	}
	if album.Title != "Liburan Bandung" || album.CreatedBy != 1 {
		t.Fatalf("unexpected album: %+v", album)
	}

	m1, err := store.CreateMessage(ctx, storage.CreateMessageInput{
		ChannelID: "memori", SenderID: 1, Kind: "moment", Body: "Foto pertama", AlbumID: &album.ID,
	})
	if err != nil {
		t.Fatalf("CreateMessage m1: %v", err)
	}
	m2, err := store.CreateMessage(ctx, storage.CreateMessageInput{
		ChannelID: "memori", SenderID: 2, Kind: "moment", Body: "Foto kedua",
	})
	if err != nil {
		t.Fatalf("CreateMessage m2: %v", err)
	}

	// Move m2 into album.
	moved, err := store.SetMessageAlbum(ctx, m2.ID, &album.ID)
	if err != nil || moved.AlbumID == nil || *moved.AlbumID != album.ID {
		t.Fatalf("SetMessageAlbum: err=%v moved=%+v", err, moved)
	}

	albums, err := store.ListMemoryAlbums(ctx)
	if err != nil || len(albums) != 1 || albums[0].ItemCount != 2 {
		t.Fatalf("ListMemoryAlbums: err=%v albums=%+v", err, albums)
	}

	oldest, err := store.ListMemories(ctx, &album.ID, "oldest", 50)
	if err != nil || len(oldest) != 2 || oldest[0].ID != m1.ID {
		t.Fatalf("ListMemories(oldest): err=%v len=%d", err, len(oldest))
	}
	newest, err := store.ListMemories(ctx, &album.ID, "newest", 50)
	if err != nil || len(newest) != 2 || newest[0].ID != m2.ID {
		t.Fatalf("ListMemories(newest): err=%v len=%d", err, len(newest))
	}

	// Deleting album sets album_id = NULL (never deletes memory messages).
	if err := store.DeleteMemoryAlbum(ctx, album.ID); err != nil {
		t.Fatalf("DeleteMemoryAlbum: %v", err)
	}
	allMem, err := store.ListMemories(ctx, nil, "newest", 50)
	if err != nil || len(allMem) != 2 || allMem[0].AlbumID != nil {
		t.Fatalf("expected 2 intact memories with nil AlbumID after album delete, err=%v all=%+v", err, allMem)
	}

	// System message create & in-place update (Discord-style Call Log).
	sysMsg, err := store.CreateSystemMessage(ctx, "obrolan", 1, "[CALL_ACTIVE:epoch_1:Ridho]")
	if err != nil || sysMsg.Kind != "system" {
		t.Fatalf("CreateSystemMessage: err=%v msg=%+v", err, sysMsg)
	}
	updatedSys, err := store.UpdateSystemMessageBody(ctx, sysMsg.ID, "[CALL_ENDED:125]")
	if err != nil || updatedSys.Body != "[CALL_ENDED:125]" {
		t.Fatalf("UpdateSystemMessageBody: err=%v msg=%+v", err, updatedSys)
	}
}

func TestV110_LocketHistoryPagination(t *testing.T) {
	store := openTestStore(t)
	seedTwoUsers(t, store)
	ctx := context.Background()

	for i := 1; i <= 3; i++ {
		mid := fmt.Sprintf("med_lh_%d", i)
		if err := store.CreateMedia(ctx, storage.MediaRecord{
			ID: mid, UploaderID: 1, StoragePath: "media/" + mid + ".jpg",
			OriginalName: mid + ".jpg", MimeType: "image/jpeg", SizeBytes: 1000, SHA256: mid,
		}); err != nil {
			t.Fatalf("CreateMedia(%s): %v", mid, err)
		}
		if _, err := store.UpdateLocketPhoto(ctx, mid, fmt.Sprintf("Caption %d", i), 1); err != nil {
			t.Fatalf("UpdateLocketPhoto(%s): %v", mid, err)
		}
	}

	page1, err := store.ListLocketHistory(ctx, 0, 2)
	if err != nil || len(page1) != 2 || page1[0].MediaID != "med_lh_3" {
		t.Fatalf("ListLocketHistory page1: err=%v items=%+v", err, page1)
	}
	page2, err := store.ListLocketHistory(ctx, page1[1].ID, 2)
	if err != nil || len(page2) != 1 || page2[0].MediaID != "med_lh_1" {
		t.Fatalf("ListLocketHistory page2: err=%v items=%+v", err, page2)
	}
}
