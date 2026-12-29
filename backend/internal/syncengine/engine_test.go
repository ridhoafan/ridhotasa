package syncengine_test

import (
	"sync"
	"testing"
	"time"

	"ridhotasa/backend/internal/syncengine"
)

func TestSyncEngine_LocalFileAndYouTubeLifecycle(t *testing.T) {
	now := time.UnixMilli(1735280100000)
	var mu sync.Mutex
	eng := syncengine.New(syncengine.Options{
		NowFn: func() time.Time {
			mu.Lock()
			defer mu.Unlock()
			return now
		},
		BufferTimeout: 15 * time.Second,
	})

	// Invalid source rejected.
	if _, err := eng.Load(1, syncengine.LoadCmd{SourceType: "invalid", MediaID: "x"}); err == nil {
		t.Fatalf("expected error for invalid source_type")
	}

	// Load local file with quick_hash.
	st, err := eng.Load(1, syncengine.LoadCmd{
		OpID:       "op_load_1",
		SourceType: syncengine.SourceLocalFile,
		MediaID:    "spirited_away.mkv",
		Title:      "Spirited Away",
		FileMeta: &syncengine.FileMeta{
			Name:       "spirited_away.mkv",
			DurationMs: 7475000,
			SizeBytes:  2485129344,
			QuickHash:  "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
		},
	})
	if err != nil {
		t.Fatalf("Load local_file: %v", err)
	}
	if !st.Active || st.Version != 1 || st.FileMeta == nil || st.FileMeta.QuickHash == "" {
		t.Fatalf("unexpected loaded state: %+v", st)
	}
	sid := st.SessionID

	// Partner ready.
	st, ok := eng.Ready(2, syncengine.ReadyCmd{SessionID: sid, Ready: true})
	if !ok || len(st.ReadyUserIDs) != 2 || st.Version != 2 {
		t.Fatalf("Ready failed: ok=%v st=%+v", ok, st)
	}

	// Play at 10_000ms.
	pos := int64(10000)
	st, ok = eng.Play(1, syncengine.PlayCmd{OpID: "op_play_1", SessionID: sid, PositionMs: &pos})
	if !ok || st.State != syncengine.StatePlaying || st.PositionMs != 10000 {
		t.Fatalf("Play failed: ok=%v st=%+v", ok, st)
	}

	// Duplicate op_id is ignored.
	if _, ok := eng.Play(1, syncengine.PlayCmd{OpID: "op_play_1", SessionID: sid, PositionMs: &pos}); ok {
		t.Fatalf("expected duplicate op_id to be ignored")
	}

	// Advance clock 5s -> Step() emits sync.tick at 15_000ms.
	mu.Lock()
	now = now.Add(5 * time.Second)
	mu.Unlock()
	tick, recovered := eng.Step()
	if recovered != nil || tick == nil || tick.PositionMs != 15000 {
		t.Fatalf("unexpected Step() tick=%+v recovered=%+v", tick, recovered)
	}

	// Change rate to 2.0x -> preserves projected position 15_000ms.
	st, ok = eng.SetRate(1, syncengine.RateCmd{OpID: "op_rate_1", SessionID: sid, PlaybackRate: 2.0})
	if !ok || st.PlaybackRate != 2.0 || st.PositionMs != 15000 {
		t.Fatalf("SetRate failed: ok=%v st=%+v", ok, st)
	}

	// Advance 3s at 2.0x -> projected position 21_000ms.
	mu.Lock()
	now = now.Add(3 * time.Second)
	mu.Unlock()
	st, ok = eng.Pause(2, syncengine.PauseCmd{OpID: "op_pause_1", SessionID: sid})
	if !ok || st.State != syncengine.StatePaused || st.PositionMs != 21000 {
		t.Fatalf("Pause failed: ok=%v st=%+v", ok, st)
	}

	// Close session.
	st, ok = eng.CloseSession(1, syncengine.CloseCmd{SessionID: sid})
	if !ok || st.Active || st.SourceType != syncengine.SourceNone {
		t.Fatalf("CloseSession failed: ok=%v st=%+v", ok, st)
	}
}

func TestSyncEngine_BufferingTimeoutAndDisconnectRecovery(t *testing.T) {
	now := time.UnixMilli(1735280100000)
	var mu sync.Mutex
	eng := syncengine.New(syncengine.Options{
		NowFn: func() time.Time {
			mu.Lock()
			defer mu.Unlock()
			return now
		},
		BufferTimeout: 15 * time.Second,
	})

	st, err := eng.Load(1, syncengine.LoadCmd{SourceType: syncengine.SourceLocalFile, MediaID: "movie.mkv", Title: "Local Movie"})
	if err != nil {
		t.Fatalf("Load local_file: %v", err)
	}
	sid := st.SessionID
	eng.Play(1, syncengine.PlayCmd{SessionID: sid})

	// User 2 starts buffering on local_file -> state becomes buffering.
	st, ok := eng.Buffer(2, syncengine.BufferCmd{SessionID: sid, Buffering: true})
	if !ok || st.State != syncengine.StateBuffering || len(st.BufferingUserIDs) != 1 {
		t.Fatalf("Buffer(true) failed: %+v", st)
	}

	// After 16s without recovery, Step() safety timeout resumes playing!
	mu.Lock()
	now = now.Add(16 * time.Second)
	mu.Unlock()
	_, recovered := eng.Step()
	if recovered == nil || recovered.State != syncengine.StatePlaying || len(recovered.BufferingUserIDs) != 0 {
		t.Fatalf("expected safety timeout to resume playing, got %+v", recovered)
	}

	// User 2 buffers again, then disconnects -> OnUserDisconnected unblocks playing.
	eng.Buffer(2, syncengine.BufferCmd{SessionID: sid, Buffering: true})
	st, changed := eng.OnUserDisconnected(2)
	if !changed || st.State != syncengine.StatePlaying {
		t.Fatalf("OnUserDisconnected did not unblock buffering: changed=%v st=%+v", changed, st)
	}
}

func TestSyncEngine_V110_YouTubeBriefBufferDoesNotForcePause(t *testing.T) {
	eng := syncengine.New()
	st, err := eng.Load(1, syncengine.LoadCmd{SourceType: syncengine.SourceYouTube, MediaID: "dQw4w9WgXcQ", Title: "YT"})
	if err != nil {
		t.Fatalf("Load youtube: %v", err)
	}
	sid := st.SessionID
	st, _ = eng.Play(1, syncengine.PlayCmd{SessionID: sid})
	if st.State != syncengine.StatePlaying {
		t.Fatalf("expected playing, got %s", st.State)
	}

	// Brief YouTube micro-buffer (ForcePause=false) must NOT force-pause the whole session.
	st, broadcast := eng.Buffer(2, syncengine.BufferCmd{SessionID: sid, Buffering: true})
	if broadcast {
		t.Fatalf("expected YouTube brief buffer to suppress broadcast")
	}
	if st.State != syncengine.StatePlaying {
		t.Fatalf("expected YouTube to stay playing during brief buffer, got %s", st.State)
	}
}
