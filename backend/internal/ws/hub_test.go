package ws_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"

	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/syncengine"
	"ridhotasa/backend/internal/ws"
)

type stubAuth struct {
	tokens  map[string]ws.AuthIdentity
	tickets map[string]ws.AuthIdentity
}

func (s *stubAuth) VerifyAccessToken(token string) (*ws.AuthIdentity, error) {
	id, ok := s.tokens[token]
	if !ok {
		return nil, http.ErrNoCookie
	}
	return &id, nil
}

func (s *stubAuth) ConsumeWSTicket(ticket string) (*ws.AuthIdentity, error) {
	id, ok := s.tickets[ticket]
	if !ok {
		return nil, http.ErrNoCookie
	}
	delete(s.tickets, ticket)
	return &id, nil
}

func readEnv(t *testing.T, ctx context.Context, c *websocket.Conn) ws.Envelope {
	t.Helper()
	_, data, err := c.Read(ctx)
	if err != nil {
		t.Fatalf("ws.Read: %v", err)
	}
	var env ws.Envelope
	if err := json.Unmarshal(data, &env); err != nil {
		t.Fatalf("unmarshal envelope: %v", err)
	}
	return env
}

func waitForType(t *testing.T, ctx context.Context, c *websocket.Conn, want string) ws.Envelope {
	t.Helper()
	for {
		env := readEnv(t, ctx, c)
		if env.Type == want {
			return env
		}
	}
}

func sendEnv(t *testing.T, ctx context.Context, c *websocket.Conn, typ string, payload any) {
	t.Helper()
	b, err := json.Marshal(ws.OutgoingEnvelope{
		V:       1,
		Type:    typ,
		ID:      "req_" + typ,
		Ts:      time.Now().UnixMilli(),
		Payload: payload,
	})
	if err != nil {
		t.Fatalf("marshal %s: %v", typ, err)
	}
	if err := c.Write(ctx, websocket.MessageText, b); err != nil {
		t.Fatalf("ws.Write(%s): %v", typ, err)
	}
}

func TestHub_AuthSnapshotClockPerfectNegotiationAndWatchSync(t *testing.T) {
	rtcMgr := rtc.NewManager(nil, rtc.Options{
		ReconnectGrace: 200 * time.Millisecond,
		RingTimeout:    500 * time.Millisecond,
	})
	defer rtcMgr.Close()

	auth := &stubAuth{
		tokens: map[string]ws.AuthIdentity{
			"tok_u1": {UserID: 1, DeviceID: "dev_u1"},
		},
		tickets: map[string]ws.AuthIdentity{
			"tkt_u2": {UserID: 2, DeviceID: "dev_u2"},
		},
	}

	hub := ws.NewHub(ws.HubConfig{
		Auth:            auth,
		RTC:             rtcMgr,
		Sync:            syncengine.New(),
		SkipOriginCheck: true,
		Hooks: ws.Hooks{
			GetUserProfiles: func(_ context.Context, userID int) (ws.UserProfile, ws.UserProfile, error) {
				u1 := ws.UserProfile{ID: 1, Username: "ridho", DisplayName: "Ridho", Role: "admin", StatusPreset: "online", IsOnline: true}
				u2 := ws.UserProfile{ID: 2, Username: "tasa", DisplayName: "Tasa", Role: "partner", StatusPreset: "online", IsOnline: true}
				if userID == 1 {
					return u1, u2, nil
				}
				return u2, u1, nil
			},
		},
	})
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		hub.Shutdown(ctx)
	}()

	srv := httptest.NewServer(http.HandlerFunc(hub.ServeHTTP))
	defer srv.Close()
	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	// Unauthenticated connection rejected.
	if _, resp, err := websocket.Dial(ctx, wsURL, nil); err == nil || (resp != nil && resp.StatusCode != http.StatusUnauthorized) {
		t.Fatalf("expected 401 for unauthenticated WS dial, err=%v resp=%v", err, resp)
	}

	// User 1 connects via Authorization: Bearer header.
	c1, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": []string{"Bearer tok_u1"}},
	})
	if err != nil {
		t.Fatalf("dial u1: %v", err)
	}
	defer c1.Close(websocket.StatusNormalClosure, "")

	snap1Env := waitForType(t, ctx, c1, "state.snapshot")
	var snap1 ws.StateSnapshotPayload
	if err := json.Unmarshal(snap1Env.Payload, &snap1); err != nil {
		t.Fatalf("decode snap1: %v", err)
	}
	if snap1.Self.ID != 1 || snap1.ICEConfig.Polite || snap1.ICEConfig.UserSlot != 0 {
		t.Fatalf("user 1 snapshot mismatch: self=%d polite=%v slot=%d", snap1.Self.ID, snap1.ICEConfig.Polite, snap1.ICEConfig.UserSlot)
	}

	// User 2 connects via single-use ?ticket=.
	c2, _, err := websocket.Dial(ctx, wsURL+"?ticket=tkt_u2", nil)
	if err != nil {
		t.Fatalf("dial u2: %v", err)
	}
	defer c2.Close(websocket.StatusNormalClosure, "")

	snap2Env := waitForType(t, ctx, c2, "state.snapshot")
	var snap2 ws.StateSnapshotPayload
	if err := json.Unmarshal(snap2Env.Payload, &snap2); err != nil {
		t.Fatalf("decode snap2: %v", err)
	}
	if snap2.Self.ID != 2 || !snap2.ICEConfig.Polite || snap2.ICEConfig.UserSlot != 1 {
		t.Fatalf("user 2 snapshot mismatch: self=%d polite=%v slot=%d", snap2.Self.ID, snap2.ICEConfig.Polite, snap2.ICEConfig.UserSlot)
	}

	// Clock ping/pong.
	sendEnv(t, ctx, c1, "clock.ping", ws.ClockPingPayload{ClientSendMs: 123456})
	pongEnv := waitForType(t, ctx, c1, "clock.pong")
	var pong ws.ClockPongPayload
	_ = json.Unmarshal(pongEnv.Payload, &pong)
	if pong.ClientSendMs != 123456 || pong.ServerRecvMs <= 0 {
		t.Fatalf("unexpected clock.pong: %+v", pong)
	}

	// Both users join Ruang Berdua.
	sendEnv(t, ctx, c1, "room.join", rtc.JoinRoomRequest{CallMode: "nobar"})
	r1 := waitForType(t, ctx, c1, "room.state")
	var roomState rtc.RoomState
	_ = json.Unmarshal(r1.Payload, &roomState)
	if roomState.CallEpoch == "" || len(roomState.Participants) != 1 {
		t.Fatalf("unexpected room.state after u1 join: %+v", roomState)
	}
	epoch := roomState.CallEpoch

	sendEnv(t, ctx, c2, "room.join", rtc.JoinRoomRequest{CallMode: "nobar"})
	_ = waitForType(t, ctx, c2, "room.state")

	// Stale call_epoch RTC description must be filtered (not relayed), valid epoch must be relayed.
	sendEnv(t, ctx, c1, "rtc.description", rtc.DescriptionPayload{
		CallEpoch: "stale_epoch_999", SDPType: "offer", SDP: "v=0\r\nstale",
	})
	sendEnv(t, ctx, c1, "rtc.description", rtc.DescriptionPayload{
		CallEpoch: epoch, SDPType: "offer", SDP: "v=0\r\nvalid",
	})
	relayed := waitForType(t, ctx, c2, "rtc.description")
	var desc rtc.DescriptionPayload
	_ = json.Unmarshal(relayed.Payload, &desc)
	if desc.CallEpoch != epoch || desc.FromUserID != 1 || desc.SDP != "v=0\r\nvalid" {
		t.Fatalf("unexpected relayed rtc.description: %+v", desc)
	}

	// Watch-Sync load broadcasts sync.state to partner.
	sendEnv(t, ctx, c1, "sync.load", syncengine.LoadCmd{
		OpID:       "op_yt_1",
		SourceType: syncengine.SourceYouTube,
		MediaID:    "dQw4w9WgXcQ",
		Title:      "Nobar Test",
	})
	syncEnv := waitForType(t, ctx, c2, "sync.state")
	var st syncengine.State
	_ = json.Unmarshal(syncEnv.Payload, &st)
	if !st.Active || st.SourceType != syncengine.SourceYouTube || st.MediaID != "dQw4w9WgXcQ" {
		t.Fatalf("unexpected sync.state: %+v", st)
	}
}

func TestHub_V110_DiscordStyleCallLogLifecycle(t *testing.T) {
	rtcMgr := rtc.NewManager(nil)
	defer rtcMgr.Close()

	var createdBody, updatedBody string
	auth := &stubAuth{
		tokens: map[string]ws.AuthIdentity{
			"tok_u1": {UserID: 1, DeviceID: "dev_u1"},
			"tok_u2": {UserID: 2, DeviceID: "dev_u2"},
		},
	}

	hub := ws.NewHub(ws.HubConfig{
		Auth:            auth,
		RTC:             rtcMgr,
		Sync:            syncengine.New(),
		SkipOriginCheck: true,
		Hooks: ws.Hooks{
			GetUserProfiles: func(_ context.Context, userID int) (ws.UserProfile, ws.UserProfile, error) {
				u1 := ws.UserProfile{ID: 1, Username: "ridho", DisplayName: "Ridho", Role: "admin", StatusPreset: "online", IsOnline: true}
				u2 := ws.UserProfile{ID: 2, Username: "tasa", DisplayName: "Tasa", Role: "partner", StatusPreset: "online", IsOnline: true}
				if userID == 1 {
					return u1, u2, nil
				}
				return u2, u1, nil
			},
			OnCallLogCreate: func(_ context.Context, callerID int, body string) (int64, any, error) {
				createdBody = body
				return 99, map[string]any{"id": 99, "channel_id": "obrolan", "sender_id": callerID, "kind": "system", "body": body}, nil
			},
			OnCallLogUpdate: func(_ context.Context, messageID int64, body string) (any, error) {
				updatedBody = body
				return map[string]any{"id": messageID, "channel_id": "obrolan", "kind": "system", "body": body}, nil
			},
		},
	})
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		hub.Shutdown(ctx)
	}()

	srv := httptest.NewServer(http.HandlerFunc(hub.ServeHTTP))
	defer srv.Close()
	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	c1, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": []string{"Bearer tok_u1"}},
	})
	if err != nil {
		t.Fatalf("dial u1: %v", err)
	}
	defer c1.Close(websocket.StatusNormalClosure, "")
	_ = waitForType(t, ctx, c1, "state.snapshot")

	c2, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": []string{"Bearer tok_u2"}},
	})
	if err != nil {
		t.Fatalf("dial u2: %v", err)
	}
	defer c2.Close(websocket.StatusNormalClosure, "")
	_ = waitForType(t, ctx, c2, "state.snapshot")

	// User 1 joins -> creates [CALL_ACTIVE:...] system message broadcast as chat.message_created.
	sendEnv(t, ctx, c1, "room.join", rtc.JoinRoomRequest{CallMode: "voice"})
	createdEnv := waitForType(t, ctx, c2, "chat.message_created")
	if !strings.Contains(string(createdEnv.Payload), "[CALL_ACTIVE:") || !strings.Contains(createdBody, "[CALL_ACTIVE:") {
		t.Fatalf("expected [CALL_ACTIVE:...] in chat.message_created, got %s", string(createdEnv.Payload))
	}

	// User 2 joins (marks answered), wait until room.state confirms 2 participants, then both leave -> [CALL_ENDED:...].
	sendEnv(t, ctx, c2, "room.join", rtc.JoinRoomRequest{CallMode: "voice"})
	for {
		env := waitForType(t, ctx, c1, "room.state")
		var rs rtc.RoomState
		_ = json.Unmarshal(env.Payload, &rs)
		if len(rs.Participants) == 2 {
			break
		}
	}

	sendEnv(t, ctx, c1, "room.leave", rtc.LeaveRoomRequest{Reason: "user_left"})
	sendEnv(t, ctx, c2, "room.leave", rtc.LeaveRoomRequest{Reason: "user_left"})

	updatedEnv := waitForType(t, ctx, c1, "chat.message_updated")
	if !strings.Contains(string(updatedEnv.Payload), "[CALL_ENDED:") || !strings.Contains(updatedBody, "[CALL_ENDED:") {
		t.Fatalf("expected [CALL_ENDED:...] in chat.message_updated, got %s", string(updatedEnv.Payload))
	}
}

func TestHub_V120_ChatReadReceiptBroadcast(t *testing.T) {
	rtcMgr := rtc.NewManager(nil)
	defer rtcMgr.Close()

	var persistedCh string
	var persistedUID int
	var persistedMsgID int64

	auth := &stubAuth{
		tokens: map[string]ws.AuthIdentity{
			"tok_u1": {UserID: 1, DeviceID: "dev_u1"},
			"tok_u2": {UserID: 2, DeviceID: "dev_u2"},
		},
	}

	hub := ws.NewHub(ws.HubConfig{
		Auth:            auth,
		RTC:             rtcMgr,
		Sync:            syncengine.New(),
		SkipOriginCheck: true,
		Hooks: ws.Hooks{
			GetUserProfiles: func(_ context.Context, userID int) (ws.UserProfile, ws.UserProfile, error) {
				u1 := ws.UserProfile{ID: 1, Username: "ridho", DisplayName: "Ridho", Role: "admin", StatusPreset: "online", IsOnline: true}
				u2 := ws.UserProfile{ID: 2, Username: "tasa", DisplayName: "Tasa", Role: "partner", StatusPreset: "online", IsOnline: true}
				if userID == 1 {
					return u1, u2, nil
				}
				return u2, u1, nil
			},
			OnChatRead: func(_ context.Context, userID int, channelID string, lastMessageID int64) {
				persistedUID = userID
				persistedCh = channelID
				persistedMsgID = lastMessageID
			},
		},
	})
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		hub.Shutdown(ctx)
	}()

	srv := httptest.NewServer(http.HandlerFunc(hub.ServeHTTP))
	defer srv.Close()
	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	c1, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": []string{"Bearer tok_u1"}},
	})
	if err != nil {
		t.Fatalf("dial u1: %v", err)
	}
	defer c1.Close(websocket.StatusNormalClosure, "")
	_ = waitForType(t, ctx, c1, "state.snapshot")

	c2, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": []string{"Bearer tok_u2"}},
	})
	if err != nil {
		t.Fatalf("dial u2: %v", err)
	}
	defer c2.Close(websocket.StatusNormalClosure, "")
	_ = waitForType(t, ctx, c2, "state.snapshot")

	// User 2 reads up to message 42 in #obrolan -> persists & broadcasts chat.read_receipt to user 1.
	sendEnv(t, ctx, c2, "chat.read", ws.ChatReadPayload{
		ChannelID:     "obrolan",
		LastMessageID: 42,
	})

	rcptEnv := waitForType(t, ctx, c1, "chat.read_receipt")
	var rcpt ws.ChatReadPayload
	if err := json.Unmarshal(rcptEnv.Payload, &rcpt); err != nil {
		t.Fatalf("decode chat.read_receipt: %v", err)
	}
	if rcpt.ChannelID != "obrolan" || rcpt.UserID != 2 || rcpt.LastMessageID != 42 {
		t.Fatalf("unexpected chat.read_receipt: %+v", rcpt)
	}
	if persistedUID != 2 || persistedCh != "obrolan" || persistedMsgID != 42 {
		t.Fatalf("OnChatRead not called with expected args: uid=%d ch=%q msg=%d", persistedUID, persistedCh, persistedMsgID)
	}
}
