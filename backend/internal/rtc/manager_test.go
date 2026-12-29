package rtc_test

import (
	"sync"
	"testing"
	"time"

	"ridhotasa/backend/internal/rtc"
)

func TestDeterministicPoliteRoleAndICEConfig(t *testing.T) {
	mgr := rtc.NewManager(nil)
	defer mgr.Close()

	cfg1 := mgr.GetICEConfig(1)
	if cfg1.UserSlot != 0 || cfg1.Polite {
		t.Fatalf("user 1 must be slot 0 / impolite; got slot=%d polite=%v", cfg1.UserSlot, cfg1.Polite)
	}
	cfg2 := mgr.GetICEConfig(2)
	if cfg2.UserSlot != 1 || !cfg2.Polite {
		t.Fatalf("user 2 must be slot 1 / polite; got slot=%d polite=%v", cfg2.UserSlot, cfg2.Polite)
	}
}

func TestRoomReconnectGraceAndNeverAutoKickPartner(t *testing.T) {
	mgr := rtc.NewManager(nil, rtc.Options{
		ReconnectGrace: 80 * time.Millisecond,
		RingTimeout:    150 * time.Millisecond,
	})
	defer mgr.Close()

	// User 1 joins on dev_1a, then transfers to dev_1b (must displace dev_1a).
	snap, displaced := mgr.JoinRoom(1, "dev_1a", rtc.JoinRoomRequest{CallMode: "voice"})
	if displaced != "" || len(snap.Participants) != 1 || snap.CallEpoch == "" {
		t.Fatalf("unexpected initial join: %+v displaced=%q", snap, displaced)
	}
	epoch := snap.CallEpoch

	snap, displaced = mgr.JoinRoom(1, "dev_1b", rtc.JoinRoomRequest{CallMode: "voice"})
	if displaced != "dev_1a" || len(snap.Participants) != 1 || snap.CallEpoch != epoch {
		t.Fatalf("expected displacement of dev_1a, got displaced=%q snap=%+v", displaced, snap)
	}

	// User 2 joins in Sleep Video Call mode (v1.1.0: camera stays live while whisper preset applies).
	snap, _ = mgr.JoinRoom(2, "dev_2a", rtc.JoinRoomRequest{CallMode: "video", CamOn: true, SleepMode: true})
	if len(snap.Participants) != 2 {
		t.Fatalf("expected 2 participants, got %d", len(snap.Participants))
	}
	for _, p := range snap.Participants {
		if p.UserID == 2 && (!p.SleepMode || p.AudioPreset != rtc.AudioPresetWhisper || !p.CamOn) {
			t.Fatalf("sleep video call invariant violated: %+v", p)
		}
	}

	// User 2 disconnects and reconnects BEFORE grace expires -> stays in room.
	expiredEarly := make(chan struct{}, 1)
	snap, ok := mgr.MarkDeviceDisconnected(2, "dev_2a", func(rtc.RoomState) {
		expiredEarly <- struct{}{}
	})
	if !ok {
		t.Fatalf("MarkDeviceDisconnected returned false")
	}
	snap, ok = mgr.MarkDeviceReconnected(2, "dev_2a")
	if !ok {
		t.Fatalf("MarkDeviceReconnected returned false")
	}
	time.Sleep(110 * time.Millisecond)
	select {
	case <-expiredEarly:
		t.Fatalf("grace timer fired even after reconnect")
	default:
	}

	// User 2 disconnects and does NOT reconnect -> ONLY user 2 removed; user 1 MUST remain!
	expired := make(chan rtc.RoomState, 1)
	mgr.MarkDeviceDisconnected(2, "dev_2a", func(s rtc.RoomState) {
		expired <- s
	})

	select {
	case s := <-expired:
		if len(s.Participants) != 1 || s.Participants[0].UserID != 1 {
			t.Fatalf("expected ONLY user 1 remaining after partner grace expiry, got %+v", s.Participants)
		}
		if s.CallEpoch != epoch {
			t.Fatalf("call_epoch should stay alive while solo partner remains")
		}
	case <-time.After(500 * time.Millisecond):
		t.Fatalf("timed out waiting for grace expiry")
	}
}

func TestCallRingLifecycle_AcceptRejectCancelTimeout(t *testing.T) {
	mgr := rtc.NewManager(nil, rtc.Options{
		ReconnectGrace: 100 * time.Millisecond,
		RingTimeout:    60 * time.Millisecond,
	})
	defer mgr.Close()

	// Timeout path.
	timedOut := make(chan rtc.CallEndedPayload, 1)
	ring, err := mgr.StartRing(1, "Ridho", "nobar", func(e rtc.CallEndedPayload) {
		timedOut <- e
	})
	if err != nil || ring.CallMode != "nobar" {
		t.Fatalf("StartRing: %v ring=%+v", err, ring)
	}
	select {
	case ended := <-timedOut:
		if ended.Reason != "timeout" || ended.CallID != ring.CallID {
			t.Fatalf("unexpected timeout payload: %+v", ended)
		}
	case <-time.After(500 * time.Millisecond):
		t.Fatalf("ring timeout did not fire")
	}

	// Accept path atomically joins room.
	ring2, err := mgr.StartRing(1, "Ridho", "video", nil)
	if err != nil {
		t.Fatalf("StartRing #2: %v", err)
	}
	room, ans, _, ok := mgr.AcceptRing(2, "dev_tasa", ring2.CallID, true)
	if !ok || ans == nil || ans.AnsweredByID != 2 || len(room.Participants) != 1 {
		t.Fatalf("AcceptRing failed: ok=%v ans=%+v room=%+v", ok, ans, room)
	}

	// Hangup cleans up.
	room, _, changed := mgr.Hangup(2, "dev_tasa", room.CallEpoch)
	if !changed || len(room.Participants) != 0 || room.CallEpoch != "" {
		t.Fatalf("Hangup failed: changed=%v room=%+v", changed, room)
	}
}

func TestManager_ConcurrentAccessRace(t *testing.T) {
	mgr := rtc.NewManager(nil)
	defer mgr.Close()

	var wg sync.WaitGroup
	for i := 0; i < 10; i++ {
		wg.Add(1)
		go func(n int) {
			defer wg.Done()
			uid := (n % 2) + 1
			dev := "dev_a"
			if n%3 == 0 {
				dev = "dev_b"
			}
			muted := n%2 == 0
			mgr.JoinRoom(uid, dev, rtc.JoinRoomRequest{CallMode: "voice"})
			mgr.UpdateMediaState(uid, dev, rtc.MediaStateRequest{Muted: &muted})
			_ = mgr.RoomSnapshot()
			_ = mgr.GetICEConfig(uid)
			_ = mgr.TelemetrySnapshot(15, 2)
			mgr.LeaveRoom(uid, dev)
		}(i)
	}
	wg.Wait()
}
