package turnserver_test

import (
	"net"
	"strings"
	"sync"
	"testing"
	"time"

	"ridhotasa/backend/internal/turnserver"
)

func freeUDPPort(t *testing.T) int {
	t.Helper()
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("freeUDPPort: %v", err)
	}
	port := pc.LocalAddr().(*net.UDPAddr).Port
	_ = pc.Close()
	return port
}

func TestTurnServer_DisabledMode(t *testing.T) {
	srv, err := turnserver.New(turnserver.Config{
		Enabled:           false,
		IncludeGoogleSTUN: true,
	})
	if err != nil {
		t.Fatalf("turnserver.New disabled: %v", err)
	}
	defer srv.Close()

	if srv.Enabled() {
		t.Fatalf("expected Enabled()=false")
	}
	if urls := srv.TURNURLs(); len(urls) != 0 {
		t.Fatalf("expected no TURN URLs when disabled, got %v", urls)
	}
	if urls := srv.STUNURLs(); len(urls) != 1 || !strings.Contains(urls[0], "google.com") {
		t.Fatalf("unexpected STUN URLs: %v", urls)
	}
}

func TestTurnServer_EmbeddedStartCredentialsAndMetrics(t *testing.T) {
	port := freeUDPPort(t)
	cfg := turnserver.DefaultConfig()
	cfg.PublicIP = "127.0.0.1"
	cfg.BindAddress = "127.0.0.1"
	cfg.Port = port
	cfg.TCPEnabled = true
	cfg.Secret = "super-secret-turn-hmac-key"
	cfg.CredentialTTL = time.Hour

	srv, err := turnserver.New(cfg)
	if err != nil {
		t.Fatalf("turnserver.New: %v", err)
	}
	t.Cleanup(func() {
		_ = srv.Close()
		// Close must be idempotent.
		if err := srv.Close(); err != nil {
			t.Errorf("second Close() error: %v", err)
		}
	})

	if !srv.Enabled() || srv.Port() != port {
		t.Fatalf("unexpected state enabled=%v port=%d want %d", srv.Enabled(), srv.Port(), port)
	}

	user1, cred1, exp1, ttl1, err := srv.GenerateCredentials(1)
	if err != nil {
		t.Fatalf("GenerateCredentials(1): %v", err)
	}
	if !strings.HasSuffix(user1, ":1") || cred1 == "" || ttl1 != 3600 || exp1 <= time.Now().UnixMilli() {
		t.Fatalf("unexpected credentials: user=%q cred=%q exp=%d ttl=%d", user1, cred1, exp1, ttl1)
	}

	turnURLs := srv.TURNURLs()
	if len(turnURLs) != 2 {
		t.Fatalf("expected udp+tcp TURN URLs, got %v", turnURLs)
	}

	// Concurrent metrics & credential generation must be race-free.
	var wg sync.WaitGroup
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			for j := 0; j < 20; j++ {
				_, _, _, _, _ = srv.GenerateCredentials((id % 2) + 1)
				m := srv.SnapshotMetrics()
				if m.ActiveAllocations < 0 {
					t.Errorf("negative active allocations: %d", m.ActiveAllocations)
				}
			}
		}(i)
	}
	wg.Wait()
}
