package backend_test

// Golden Contract Fixture verification.
//
// Every JSON file in ../contracts/examples MUST be parseable by the Go wire
// structs with ZERO unknown fields and MUST round-trip (decode -> encode) to a
// semantically identical JSON document. Adding a new fixture without adding it
// to the table below fails TestGoldenFixtures_AllFilesCovered.

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"testing"

	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/storage"
	"ridhotasa/backend/internal/syncengine"
	"ridhotasa/backend/internal/ws"
)

const fixtureDir = "../contracts/examples"

type fixtureCase struct {
	file    string
	wsType  string // non-empty => file is a WS envelope with this type
	newBody func() any
}

func fixtureTable() []fixtureCase {
	return []fixtureCase{
		{"rest_auth_login_response.json", "", func() any { return new(storage.AuthLoginResponse) }},
		{"rest_channels_list_response.json", "", func() any { return new(storage.ChannelsListResponse) }},
		{"rest_message_response.json", "", func() any { return new(storage.Message) }},
		{"rest_release_latest_response.json", "", func() any { return new(storage.ReleaseLatestResponse) }},
		{"rest_rtc_ice_config_response.json", "", func() any { return new(rtc.ICEConfigResponse) }},
		{"rest_widget_snapshot_response.json", "", func() any { return new(storage.WidgetSnapshotResponse) }},
		{"ws_call_incoming.json", "call.incoming", func() any { return new(rtc.CallIncomingPayload) }},
		{"ws_nudge_received.json", "nudge.received", func() any { return new(ws.NudgeReceivedPayload) }},
		{"ws_room_state.json", "room.state", func() any { return new(rtc.RoomState) }},
		{"ws_rtc_description.json", "rtc.description", func() any { return new(rtc.DescriptionPayload) }},
		{"ws_rtc_ice_candidate.json", "rtc.ice_candidate", func() any { return new(rtc.IceCandidatePayload) }},
		{"ws_rtc_track_meta.json", "rtc.track_meta", func() any { return new(rtc.TrackMetaPayload) }},
		{"ws_state_snapshot.json", "state.snapshot", func() any { return new(ws.StateSnapshotPayload) }},
		{"ws_sync_state.json", "sync.state", func() any { return new(syncengine.State) }},
		{"ws_telemetry_server_stats.json", "telemetry.server_stats", func() any { return new(rtc.TelemetryServerStats) }},
	}
}

func readFixture(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(fixtureDir, name))
	if err != nil {
		t.Fatalf("read fixture %s: %v", name, err)
	}
	return b
}

func strictDecode(t *testing.T, raw []byte, dst any) {
	t.Helper()
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		t.Fatalf("strict decode into %T failed (field missing/renamed in Go struct?): %v", dst, err)
	}
}

func normalize(t *testing.T, raw []byte) any {
	t.Helper()
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatalf("normalize: %v", err)
	}
	return v
}

func assertSameJSON(t *testing.T, want, got []byte) {
	t.Helper()
	w, g := normalize(t, want), normalize(t, got)
	if !reflect.DeepEqual(w, g) {
		wb, _ := json.MarshalIndent(w, "", "  ")
		gb, _ := json.MarshalIndent(g, "", "  ")
		t.Fatalf("round-trip mismatch\n--- fixture ---\n%s\n--- re-encoded ---\n%s", wb, gb)
	}
}

func TestGoldenFixtures_AllFilesCovered(t *testing.T) {
	entries, err := os.ReadDir(fixtureDir)
	if err != nil {
		t.Fatalf("read fixtures dir: %v", err)
	}
	var onDisk []string
	for _, e := range entries {
		if !e.IsDir() && filepath.Ext(e.Name()) == ".json" {
			onDisk = append(onDisk, e.Name())
		}
	}
	var covered []string
	for _, c := range fixtureTable() {
		covered = append(covered, c.file)
	}
	sort.Strings(onDisk)
	sort.Strings(covered)
	if !reflect.DeepEqual(onDisk, covered) {
		t.Fatalf("fixture set drift.\n on disk:  %v\n in tests: %v", onDisk, covered)
	}
	if len(onDisk) != 15 {
		t.Fatalf("expected 15 locked golden fixtures, found %d", len(onDisk))
	}
}

func TestGoldenFixtures_ParseAndRoundTrip(t *testing.T) {
	for _, c := range fixtureTable() {
		t.Run(c.file, func(t *testing.T) {
			raw := readFixture(t, c.file)

			if c.wsType == "" {
				body := c.newBody()
				strictDecode(t, raw, body)
				out, err := json.Marshal(body)
				if err != nil {
					t.Fatalf("marshal: %v", err)
				}
				assertSameJSON(t, raw, out)
				return
			}

			// WS envelope fixtures.
			var env ws.Envelope
			strictDecode(t, raw, &env)
			if env.V != 1 {
				t.Errorf("envelope v = %d, want 1", env.V)
			}
			if env.Type != c.wsType {
				t.Errorf("envelope type = %q, want %q", env.Type, c.wsType)
			}
			if env.Ts <= 0 {
				t.Errorf("envelope ts must be positive unix ms, got %d", env.Ts)
			}
			if env.ID == "" {
				t.Errorf("fixture envelope should carry correlation id")
			}

			body := c.newBody()
			strictDecode(t, env.Payload, body)
			out := ws.OutgoingEnvelope{V: env.V, Type: env.Type, ID: env.ID, Ts: env.Ts, Payload: body}
			enc, err := json.Marshal(out)
			if err != nil {
				t.Fatalf("marshal envelope: %v", err)
			}
			assertSameJSON(t, raw, enc)
		})
	}
}

// Deterministic role mapping (contracts/ws-signaling.md §2) is baked into the
// ice-config fixture for slot 2.
func TestGoldenFixtures_IceConfigRoleInvariant(t *testing.T) {
	var cfg rtc.ICEConfigResponse
	strictDecode(t, readFixture(t, "rest_rtc_ice_config_response.json"), &cfg)
	if cfg.UserSlot != 1 || !cfg.Polite {
		t.Fatalf("slot 1 (user 2) must be polite; got slot=%d polite=%v", cfg.UserSlot, cfg.Polite)
	}
	if cfg.TTLSeconds != 43200 {
		t.Errorf("ttl_seconds = %d, want 43200", cfg.TTLSeconds)
	}
}

// The fixtures must only ever mention the two fixed user ids.
func TestGoldenFixtures_OnlyTwoFixedUsers(t *testing.T) {
	var login storage.AuthLoginResponse
	strictDecode(t, readFixture(t, "rest_auth_login_response.json"), &login)
	if login.User.ID == login.Partner.ID {
		t.Fatalf("user and partner must differ")
	}
	for _, id := range []int64{login.User.ID, login.Partner.ID} {
		if id != 1 && id != 2 {
			t.Fatalf("user id %d outside fixed slots {1,2}", id)
		}
	}
	if login.User.Role != "admin" || login.Partner.Role != "partner" {
		t.Fatalf("roles: %q/%q", login.User.Role, login.Partner.Role)
	}
}
