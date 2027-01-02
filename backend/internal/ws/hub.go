package ws

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"

	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/syncengine"
)

const (
	defaultPingInterval  = 15 * time.Second
	defaultPingTimeout   = 10 * time.Second
	defaultWriteTimeout  = 5 * time.Second
	defaultReadLimit     = 256 * 1024 // 256 KB max WS frame (generous for SDP/ICE)
	defaultSendQueueSize = 64
	defaultNudgeCooldown = 5 * time.Second
)

// AuthIdentity identifies an authenticated WebSocket client.
type AuthIdentity struct {
	UserID   int
	DeviceID string
}

// AuthVerifier validates either a Bearer access token or a single-use WS ticket.
type AuthVerifier interface {
	VerifyAccessToken(token string) (*AuthIdentity, error)
	ConsumeWSTicket(ticket string) (*AuthIdentity, error)
}

// Hooks connects real-time WS events to persistence & FCM push without creating package cycles.
type Hooks struct {
	// GetUserProfiles returns the current pair of UserProfiles (self, partner) for userID.
	GetUserProfiles func(ctx context.Context, userID int) (self UserProfile, partner UserProfile, err error)
	// GetWidgetSnapshot optionally returns the current widget snapshot for state.snapshot.
	GetWidgetSnapshot func(ctx context.Context, userID int) (any, error)
	// OnPresenceUpdate persists a user's status preset/text update.
	OnPresenceUpdate func(ctx context.Context, userID int, preset, text string) error
	// OnUserOnlineChanged updates last_seen_at when a user transitions online/offline.
	OnUserOnlineChanged func(ctx context.Context, userID int, online bool)
	// OnNudgeSend persists a nudge and returns the assigned ID (plus optional FCM push).
	OnNudgeSend func(ctx context.Context, senderID int, kind, message string) (int64, error)
	// OnChatRead persists the read cursor for a channel.
	OnChatRead func(ctx context.Context, userID int, channelID string, lastMessageID int64)
	// OnIncomingCall dispatches a high-priority FCM wake-up to the partner's Android devices.
	OnIncomingCall func(ctx context.Context, partnerID int, call rtc.CallIncomingPayload)
	// OnCallCancel dispatches an FCM call_cancel wake-up to dismiss incoming ring UI.
	OnCallCancel func(ctx context.Context, partnerID int, callID string)
	// OnCallLogCreate persists a Discord-style call system message in # obrolan and returns (messageID, messagePayload, err).
	OnCallLogCreate func(ctx context.Context, callerID int, body string) (int64, any, error)
	// OnCallLogUpdate updates the active call system message in-place when the call ends or is missed.
	OnCallLogUpdate func(ctx context.Context, messageID int64, body string) (any, error)
}

// HubConfig configures the 2-person WebSocket signaling hub.
type HubConfig struct {
	Auth            AuthVerifier
	RTC             *rtc.Manager
	Sync            *syncengine.Engine
	Hooks           Hooks
	Logger          *slog.Logger
	PingInterval    time.Duration
	PingTimeout     time.Duration
	WriteTimeout    time.Duration
	NudgeCooldown   time.Duration
	AllowedOrigins  []string
	SkipOriginCheck bool
}

type clientConn struct {
	id           string
	userID       int
	deviceID     string
	conn         *websocket.Conn
	sendCh       chan []byte
	telemetrySub atomic.Bool
	rttMs        atomic.Int64
	cancel       context.CancelFunc
	closed       atomic.Bool
}

// Hub manages WebSocket connections, presence, RTC signaling, Watch-Sync, and opt-in telemetry for strictly 2 users.
type Hub struct {
	auth            AuthVerifier
	rtcMgr          *rtc.Manager
	syncEng         *syncengine.Engine
	hooks           Hooks
	logger          *slog.Logger
	pingInterval    time.Duration
	pingTimeout     time.Duration
	writeTimeout    time.Duration
	nudgeCooldown   time.Duration
	allowedOrigins  []string
	skipOriginCheck bool

	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup

	mu            sync.RWMutex
	slots         [2]map[string]*clientConn // indexed by user_slot (0 or 1), keyed by conn.id
	lastNudgeAt   [2]time.Time
	nudgeSeq      atomic.Int64
	shuttingDown  atomic.Bool
	callLogMu     sync.Mutex
	activeCallLog *activeCallLog
}

type activeCallLog struct {
	callEpoch   string
	messageID   int64
	callerID    int
	callerName  string
	startedAtMs int64
	answered    bool
}

// NewHub constructs and starts background loops for the 2-person WebSocket Hub.
func NewHub(cfg HubConfig) *Hub {
	logger := cfg.Logger
	if logger == nil {
		logger = slog.Default()
	}
	if cfg.PingInterval <= 0 {
		cfg.PingInterval = defaultPingInterval
	}
	if cfg.PingTimeout <= 0 {
		cfg.PingTimeout = defaultPingTimeout
	}
	if cfg.WriteTimeout <= 0 {
		cfg.WriteTimeout = defaultWriteTimeout
	}
	if cfg.NudgeCooldown <= 0 {
		cfg.NudgeCooldown = defaultNudgeCooldown
	}
	if cfg.RTC == nil {
		cfg.RTC = rtc.NewManager(nil)
	}
	if cfg.Sync == nil {
		cfg.Sync = syncengine.New()
	}

	ctx, cancel := context.WithCancel(context.Background())
	h := &Hub{
		auth:            cfg.Auth,
		rtcMgr:          cfg.RTC,
		syncEng:         cfg.Sync,
		hooks:           cfg.Hooks,
		logger:          logger,
		pingInterval:    cfg.PingInterval,
		pingTimeout:     cfg.PingTimeout,
		writeTimeout:    cfg.WriteTimeout,
		nudgeCooldown:   cfg.NudgeCooldown,
		allowedOrigins:  cfg.AllowedOrigins,
		skipOriginCheck: cfg.SkipOriginCheck,
		ctx:             ctx,
		cancel:          cancel,
		slots: [2]map[string]*clientConn{
			make(map[string]*clientConn),
			make(map[string]*clientConn),
		},
	}

	// Start Watch-Sync 5s tick & 15s buffer safety timeout loop.
	h.wg.Add(1)
	go func() {
		defer h.wg.Done()
		h.syncEng.RunLoop(h.ctx,
			func(tick syncengine.TickPayload) {
				h.BroadcastEvent("sync.tick", tick)
			},
			func(st syncengine.State) {
				h.BroadcastEvent("sync.state", st)
			},
		)
	}()

	// Start opt-in 1Hz telemetry loop (only computes/sends when >= 1 Inspector subscriber is active).
	h.wg.Add(1)
	go h.telemetryLoop()

	return h
}

// ServeHTTP handles WebSocket upgrades at GET /ws.
func (h *Hub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if h.shuttingDown.Load() {
		http.Error(w, "server shutting down", http.StatusServiceUnavailable)
		return
	}

	ident, err := h.authenticateRequest(r)
	if err != nil {
		http.Error(w, "unauthorized: "+err.Error(), http.StatusUnauthorized)
		return
	}
	if ident.UserID != 1 && ident.UserID != 2 {
		http.Error(w, "forbidden: invalid user slot", http.StatusForbidden)
		return
	}

	deviceID := ident.DeviceID
	if qDev := strings.TrimSpace(r.URL.Query().Get("device_id")); qDev != "" && deviceID == "" {
		deviceID = qDev
	}
	if deviceID == "" {
		deviceID = "dev_" + uuid.NewString()[:8]
	}

	acceptOpts := &websocket.AcceptOptions{
		InsecureSkipVerify: h.skipOriginCheck || len(h.allowedOrigins) == 0,
		OriginPatterns:     h.allowedOrigins,
	}
	wsConn, err := websocket.Accept(w, r, acceptOpts)
	if err != nil {
		h.logger.Debug("ws accept failed", "err", err)
		return
	}
	wsConn.SetReadLimit(defaultReadLimit)

	connCtx, connCancel := context.WithCancel(h.ctx)
	client := &clientConn{
		id:       uuid.NewString(),
		userID:   ident.UserID,
		deviceID: deviceID,
		conn:     wsConn,
		sendCh:   make(chan []byte, defaultSendQueueSize),
		cancel:   connCancel,
	}

	wasOnline := h.registerClient(client)
	if !wasOnline {
		if h.hooks.OnUserOnlineChanged != nil {
			h.hooks.OnUserOnlineChanged(connCtx, client.userID, true)
		}
		h.broadcastPresenceChanged(connCtx, client.userID, true)
	}

	// If this device was in the 10s reconnect grace window for Ruang Berdua, restore it immediately.
	if roomState, reconnected := h.rtcMgr.MarkDeviceReconnected(client.userID, client.deviceID); reconnected {
		h.BroadcastEvent("room.state", roomState)
	}

	// Immediately push authoritative state.snapshot on connect.
	h.sendStateSnapshot(connCtx, client, "")

	h.wg.Add(1)
	go h.writePump(connCtx, client)

	// Block HTTP handler in readPump until connection closes.
	h.readPump(connCtx, client)

	h.unregisterAndCleanup(client)
}

func (h *Hub) authenticateRequest(r *http.Request) (*AuthIdentity, error) {
	if h.auth == nil {
		return nil, errors.New("auth verifier not configured")
	}

	authHeader := strings.TrimSpace(r.Header.Get("Authorization"))
	if strings.HasPrefix(strings.ToLower(authHeader), "bearer ") {
		token := strings.TrimSpace(authHeader[7:])
		if token != "" {
			return h.auth.VerifyAccessToken(token)
		}
	}

	if ticket := strings.TrimSpace(r.URL.Query().Get("ticket")); ticket != "" {
		return h.auth.ConsumeWSTicket(ticket)
	}

	return nil, errors.New("missing bearer token or ws ticket")
}

func (h *Hub) registerClient(c *clientConn) (wasOnline bool) {
	slot := rtc.UserSlot(c.userID)
	h.mu.Lock()
	defer h.mu.Unlock()
	wasOnline = len(h.slots[slot]) > 0
	h.slots[slot][c.id] = c
	return wasOnline
}

func (h *Hub) unregisterAndCleanup(c *clientConn) {
	c.cancel()
	_ = c.conn.Close(websocket.StatusNormalClosure, "")

	slot := rtc.UserSlot(c.userID)
	h.mu.Lock()
	delete(h.slots[slot], c.id)
	stillOnline := len(h.slots[slot]) > 0
	sameDeviceStillConnected := false
	for _, other := range h.slots[slot] {
		if other.deviceID == c.deviceID {
			sameDeviceStillConnected = true
			break
		}
	}
	h.mu.Unlock()

	if !h.shuttingDown.Load() {
		if !sameDeviceStillConnected {
			// Put active RTC participant into 10s reconnect grace window (never auto-kicks partner).
			if roomState, changed := h.rtcMgr.MarkDeviceDisconnected(c.userID, c.deviceID, func(expiredState rtc.RoomState) {
				h.BroadcastEvent("room.state", expiredState)
				if len(expiredState.Participants) == 0 {
					h.finalizeCallLog(context.Background(), false)
				}
			}); changed {
				h.BroadcastEvent("room.state", roomState)
			}
		}

		if !stillOnline {
			if st, changed := h.syncEng.OnUserDisconnected(c.userID); changed {
				h.BroadcastEvent("sync.state", st)
			}
			if h.hooks.OnUserOnlineChanged != nil {
				h.hooks.OnUserOnlineChanged(context.Background(), c.userID, false)
			}
			h.broadcastPresenceChanged(context.Background(), c.userID, false)
		}
	}
}

func (h *Hub) readPump(ctx context.Context, c *clientConn) {
	for {
		msgType, data, err := c.conn.Read(ctx)
		if err != nil {
			return
		}
		if msgType != websocket.MessageText {
			continue
		}

		var env Envelope
		if err := json.Unmarshal(data, &env); err != nil {
			h.sendError(c, "invalid_json", "Frame JSON tidak valid", "")
			continue
		}
		if env.V != 0 && env.V != ProtocolVersion {
			h.sendError(c, "unsupported_version", "Versi protokol WS tidak didukung", env.ID)
			continue
		}

		h.dispatch(ctx, c, env)
	}
}

func (h *Hub) writePump(ctx context.Context, c *clientConn) {
	defer h.wg.Done()
	pingTicker := time.NewTicker(h.pingInterval)
	defer pingTicker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case msg, ok := <-c.sendCh:
			if !ok {
				return
			}
			wCtx, cancel := context.WithTimeout(ctx, h.writeTimeout)
			err := c.conn.Write(wCtx, websocket.MessageText, msg)
			cancel()
			if err != nil {
				c.cancel()
				return
			}
		case <-pingTicker.C:
			pStart := time.Now()
			pCtx, cancel := context.WithTimeout(ctx, h.pingTimeout)
			err := c.conn.Ping(pCtx)
			cancel()
			if err != nil {
				c.cancel()
				return
			}
			c.rttMs.Store(time.Since(pStart).Milliseconds())
		}
	}
}

func (h *Hub) dispatch(ctx context.Context, c *clientConn, env Envelope) {
	switch env.Type {
	// --- A. Session & Clock Sync ---
	case "session.resume":
		var p SessionResumePayload
		_ = json.Unmarshal(env.Payload, &p)
		h.sendStateSnapshot(ctx, c, env.ID)

	case "clock.ping":
		recvMs := time.Now().UnixMilli()
		var p ClockPingPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "clock.ping payload tidak valid", env.ID)
			return
		}
		h.sendToClient(c, "clock.pong", env.ID, ClockPongPayload{
			ClientSendMs: p.ClientSendMs,
			ServerRecvMs: recvMs,
			ServerSendMs: time.Now().UnixMilli(),
		})

	// --- B. Presence, Cozy Rituals & Reactions ---
	case "presence.update":
		var p PresenceUpdatePayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "presence.update payload tidak valid", env.ID)
			return
		}
		if h.hooks.OnPresenceUpdate != nil {
			if err := h.hooks.OnPresenceUpdate(ctx, c.userID, p.StatusPreset, p.StatusText); err != nil {
				h.sendError(c, "presence_error", err.Error(), env.ID)
				return
			}
		}
		h.BroadcastEvent("presence.changed", PresenceChangedPayload{
			UserID:       c.userID,
			IsOnline:     true,
			StatusPreset: p.StatusPreset,
			StatusText:   p.StatusText,
			LastSeenAt:   time.Now().UnixMilli(),
		})
		h.pushWidgetUpdated(ctx, rtc.PartnerUserID(c.userID))

	case "nudge.send":
		var p NudgeSendPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "nudge.send payload tidak valid", env.ID)
			return
		}
		if p.Kind == "" {
			p.Kind = "kangen"
		}
		if !h.allowNudge(c.userID) {
			h.sendError(c, "rate_limited", "Tunggu sebentar sebelum kirim kangen lagi ya~", env.ID)
			return
		}
		var nudgeID int64
		if h.hooks.OnNudgeSend != nil {
			var err error
			nudgeID, err = h.hooks.OnNudgeSend(ctx, c.userID, p.Kind, p.Message)
			if err != nil {
				h.sendError(c, "nudge_error", err.Error(), env.ID)
				return
			}
		} else {
			nudgeID = h.nudgeSeq.Add(1)
		}
		h.BroadcastEvent("nudge.received", NudgeReceivedPayload{
			ID:        nudgeID,
			SenderID:  c.userID,
			Kind:      p.Kind,
			Message:   p.Message,
			CreatedAt: time.Now().UnixMilli(),
		})

	case "nobar.reaction":
		var p NobarReactionPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil || strings.TrimSpace(p.Emoji) == "" {
			h.sendError(c, "invalid_payload", "nobar.reaction butuh emoji", env.ID)
			return
		}
		p.SenderID = c.userID
		h.BroadcastEvent("nobar.reaction", p)

	// --- C. Living Room Voice ("Ruang Berdua") & Call Ringing ---
	case "room.join":
		var p rtc.JoinRoomRequest
		_ = json.Unmarshal(env.Payload, &p)
		wasEmpty := len(h.rtcMgr.RoomSnapshot().Participants) == 0
		roomState, displacedDeviceID := h.rtcMgr.JoinRoom(c.userID, c.deviceID, p)
		if displacedDeviceID != "" {
			h.sendToUserDevice(c.userID, displacedDeviceID, "call.ended", "", rtc.CallEndedPayload{
				CallID: roomState.CallEpoch,
				Reason: "answered_elsewhere",
			})
		}
		h.BroadcastEvent("room.state", roomState)
		h.pushWidgetUpdated(ctx, rtc.PartnerUserID(c.userID))

		callerName := h.resolveDisplayName(ctx, c.userID)
		if wasEmpty || len(roomState.Participants) == 1 {
			created := h.ensureCallLogStarted(ctx, roomState.CallEpoch, c.userID, callerName, roomState.StartedAt, len(roomState.Participants) >= 2)
			if created && h.hooks.OnIncomingCall != nil {
				partnerID := rtc.PartnerUserID(c.userID)
				if !h.rtcMgr.IsUserInVoiceRoom(partnerID) {
					mode := p.CallMode
					if mode == "" {
						mode = "voice"
					}
					h.hooks.OnIncomingCall(ctx, partnerID, rtc.CallIncomingPayload{
						CallID:     roomState.CallEpoch,
						CallEpoch:  roomState.CallEpoch,
						CallerID:   c.userID,
						CallerName: callerName,
						CallMode:   mode,
						ExpiresAt:  time.Now().Add(45 * time.Second).UnixMilli(),
					})
				}
			}
		} else if len(roomState.Participants) >= 2 {
			h.markCallLogAnswered(roomState.CallEpoch)
		}

	case "room.leave":
		var p rtc.LeaveRoomRequest
		_ = json.Unmarshal(env.Payload, &p)
		if roomState, changed := h.rtcMgr.LeaveRoom(c.userID, c.deviceID); changed {
			h.BroadcastEvent("room.state", roomState)
			h.pushWidgetUpdated(ctx, rtc.PartnerUserID(c.userID))
			if len(roomState.Participants) == 0 {
				h.finalizeCallLog(ctx, false)
			}
		}

	case "room.media_state":
		var p rtc.MediaStateRequest
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "room.media_state payload tidak valid", env.ID)
			return
		}
		if roomState, changed := h.rtcMgr.UpdateMediaState(c.userID, c.deviceID, p); changed {
			h.BroadcastEvent("room.state", roomState)
		}

	case "call.ring":
		var p rtc.CallRingRequest
		_ = json.Unmarshal(env.Payload, &p)
		callerName := h.resolveDisplayName(ctx, c.userID)
		partnerID := rtc.PartnerUserID(c.userID)

		// Ensure caller is in Ruang Berdua so call_epoch is active and ready for partner accept.
		if !h.rtcMgr.IsUserInVoiceRoom(c.userID) {
			roomState, _ := h.rtcMgr.JoinRoom(c.userID, c.deviceID, rtc.JoinRoomRequest{
				CallMode: p.CallMode,
				CamOn:    p.CallMode == "video",
			})
			h.BroadcastEvent("room.state", roomState)
		}

		ring, err := h.rtcMgr.StartRing(c.userID, callerName, p.CallMode, func(ended rtc.CallEndedPayload) {
			h.BroadcastEvent("call.ended", ended)
			if h.hooks.OnCallCancel != nil {
				h.hooks.OnCallCancel(context.Background(), partnerID, ended.CallID)
			}
			h.finalizeCallLog(context.Background(), true)
		})
		if err != nil {
			h.sendError(c, "call_ring_failed", err.Error(), env.ID)
			return
		}

		h.ensureCallLogStarted(ctx, ring.CallEpoch, c.userID, callerName, time.Now().UnixMilli(), false)
		h.BroadcastToUser(partnerID, "call.incoming", *ring)
		if h.hooks.OnIncomingCall != nil {
			h.hooks.OnIncomingCall(ctx, partnerID, *ring)
		}

	case "call.accept":
		var p rtc.CallAcceptRequest
		_ = json.Unmarshal(env.Payload, &p)
		roomState, answered, displacedDeviceID, ok := h.rtcMgr.AcceptRing(c.userID, c.deviceID, p.CallID, p.CamOn)
		if !ok {
			h.sendError(c, "call_not_found", "Panggilan sudah tidak aktif", env.ID)
			return
		}
		if displacedDeviceID != "" {
			h.sendToUserDevice(c.userID, displacedDeviceID, "call.ended", "", rtc.CallEndedPayload{
				CallID: answered.CallID,
				Reason: "answered_elsewhere",
			})
		}
		// Dismiss ring UI on callee's other connected devices.
		h.broadcastToUserExceptConn(c.userID, c.id, "call.ended", rtc.CallEndedPayload{
			CallID: answered.CallID,
			Reason: "answered_elsewhere",
		})
		h.markCallLogAnswered(roomState.CallEpoch)
		h.BroadcastEvent("call.answered", *answered)
		h.BroadcastEvent("room.state", roomState)
		h.pushWidgetUpdated(ctx, rtc.PartnerUserID(c.userID))

	case "call.reject":
		var p rtc.CallRejectRequest
		_ = json.Unmarshal(env.Payload, &p)
		if ended, ok := h.rtcMgr.RejectRing(c.userID, p.CallID, p.Reason); ok {
			h.BroadcastEvent("call.ended", *ended)
			h.finalizeCallLog(ctx, true)
		}

	case "call.cancel":
		var p rtc.CallCancelRequest
		_ = json.Unmarshal(env.Payload, &p)
		partnerID := rtc.PartnerUserID(c.userID)
		if ended, ok := h.rtcMgr.CancelRing(c.userID, p.CallID); ok {
			h.BroadcastEvent("call.ended", *ended)
			if h.hooks.OnCallCancel != nil {
				h.hooks.OnCallCancel(ctx, partnerID, ended.CallID)
			}
			h.finalizeCallLog(ctx, true)
		}

	case "call.hangup":
		var p rtc.CallHangupRequest
		_ = json.Unmarshal(env.Payload, &p)
		roomState, ended, changed := h.rtcMgr.Hangup(c.userID, c.deviceID, p.CallEpoch)
		if ended != nil {
			h.BroadcastEvent("call.ended", *ended)
			if h.hooks.OnCallCancel != nil {
				h.hooks.OnCallCancel(ctx, rtc.PartnerUserID(c.userID), ended.CallID)
			}
		}
		if changed {
			h.BroadcastEvent("room.state", roomState)
			h.pushWidgetUpdated(ctx, rtc.PartnerUserID(c.userID))
			if len(roomState.Participants) == 0 {
				h.finalizeCallLog(ctx, false)
			}
		}

	// --- D. WebRTC Perfect Negotiation & ICE ---
	case "rtc.description":
		var p rtc.DescriptionPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "rtc.description payload tidak valid", env.ID)
			return
		}
		if !h.isValidCallEpoch(p.CallEpoch) {
			return
		}
		p.FromUserID = c.userID
		h.relayToPartnerRTC(c.userID, "rtc.description", env.ID, p)

	case "rtc.ice_candidate":
		var p rtc.IceCandidatePayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "rtc.ice_candidate payload tidak valid", env.ID)
			return
		}
		if !h.isValidCallEpoch(p.CallEpoch) {
			return
		}
		p.FromUserID = c.userID
		h.relayToPartnerRTC(c.userID, "rtc.ice_candidate", env.ID, p)

	case "rtc.track_meta":
		var p rtc.TrackMetaPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "rtc.track_meta payload tidak valid", env.ID)
			return
		}
		if !h.isValidCallEpoch(p.CallEpoch) {
			return
		}
		p.FromUserID = c.userID
		h.relayToPartnerRTC(c.userID, "rtc.track_meta", env.ID, p)

	case "rtc.ice_restart":
		var p rtc.IceRestartPayload
		_ = json.Unmarshal(env.Payload, &p)
		if !h.isValidCallEpoch(p.CallEpoch) {
			return
		}
		p.FromUserID = c.userID
		h.relayToPartnerRTC(c.userID, "rtc.ice_restart", env.ID, p)

	case "rtc.ice_config_request":
		cfg := h.rtcMgr.GetICEConfig(c.userID)
		h.sendToClient(c, "rtc.ice_config", env.ID, cfg)

	// --- E. Watch-Sync Engine ---
	case "sync.load":
		var p syncengine.LoadCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.load payload tidak valid", env.ID)
			return
		}
		st, err := h.syncEng.Load(c.userID, p)
		if err != nil {
			h.sendError(c, "sync_error", err.Error(), env.ID)
			return
		}
		h.BroadcastEvent("sync.state", st)

	case "sync.ready":
		var p syncengine.ReadyCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.ready payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.Ready(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.play":
		var p syncengine.PlayCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.play payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.Play(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.pause":
		var p syncengine.PauseCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.pause payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.Pause(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.seek":
		var p syncengine.SeekCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.seek payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.Seek(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.rate":
		var p syncengine.RateCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.rate payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.SetRate(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.buffer":
		var p syncengine.BufferCmd
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			h.sendError(c, "invalid_payload", "sync.buffer payload tidak valid", env.ID)
			return
		}
		if st, ok := h.syncEng.Buffer(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	case "sync.close":
		var p syncengine.CloseCmd
		_ = json.Unmarshal(env.Payload, &p)
		if st, ok := h.syncEng.CloseSession(c.userID, p); ok {
			h.BroadcastEvent("sync.state", st)
		}

	// --- F. Chat Ephemeral & Hidden Tech Inspector ---
	case "chat.typing":
		var p ChatTypingPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			return
		}
		p.UserID = c.userID
		h.BroadcastToUser(rtc.PartnerUserID(c.userID), "chat.typing", p)

	case "chat.read":
		var p ChatReadPayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			return
		}
		if p.ChannelID == "" || p.LastMessageID <= 0 {
			return
		}
		p.UserID = c.userID
		if h.hooks.OnChatRead != nil {
			h.hooks.OnChatRead(ctx, c.userID, p.ChannelID, p.LastMessageID)
		}
		h.BroadcastToUser(rtc.PartnerUserID(c.userID), "chat.read_receipt", p)

	case "telemetry.subscribe":
		var p TelemetrySubscribePayload
		if err := json.Unmarshal(env.Payload, &p); err != nil {
			return
		}
		c.telemetrySub.Store(p.Enabled)
		if p.Enabled {
			stats := h.rtcMgr.TelemetrySnapshot(c.rttMs.Load(), h.ConnectedDeviceCount())
			h.sendToClient(c, "telemetry.server_stats", env.ID, stats)
		}

	default:
		h.sendError(c, "unknown_event", "Tipe event WS tidak dikenal: "+env.Type, env.ID)
	}
}

func (h *Hub) isValidCallEpoch(incomingEpoch string) bool {
	current := h.rtcMgr.CurrentCallEpoch()
	if current == "" || incomingEpoch == "" {
		return true
	}
	return incomingEpoch == current
}

func (h *Hub) relayToPartnerRTC(senderUserID int, eventType, reqID string, payload any) {
	partnerID := rtc.PartnerUserID(senderUserID)
	targetDevice := h.rtcMgr.ActiveRTCDeviceID(partnerID)
	if targetDevice != "" {
		if sent := h.sendToUserDevice(partnerID, targetDevice, eventType, reqID, payload); sent > 0 {
			return
		}
	}
	// Fallback to all partner devices while partner is joining/accepting.
	h.BroadcastToUser(partnerID, eventType, payload)
}

func (h *Hub) allowNudge(userID int) bool {
	slot := rtc.UserSlot(userID)
	h.mu.Lock()
	defer h.mu.Unlock()
	now := time.Now()
	if !h.lastNudgeAt[slot].IsZero() && now.Sub(h.lastNudgeAt[slot]) < h.nudgeCooldown {
		return false
	}
	h.lastNudgeAt[slot] = now
	return true
}

func (h *Hub) sendStateSnapshot(ctx context.Context, c *clientConn, reqID string) {
	self, partner := h.resolveUserProfiles(ctx, c.userID)
	self.IsOnline = true
	partner.IsOnline = h.IsUserOnline(partner.ID)

	var widget any
	if h.hooks.GetWidgetSnapshot != nil {
		if w, err := h.hooks.GetWidgetSnapshot(ctx, c.userID); err == nil {
			widget = w
		}
	}

	snap := StateSnapshotPayload{
		Self:       self,
		Partner:    partner,
		Room:       h.rtcMgr.RoomSnapshot(),
		ActiveRing: h.rtcMgr.ActiveRing(),
		Sync:       h.syncEng.Snapshot(),
		ICEConfig:  h.rtcMgr.GetICEConfig(c.userID),
		Widget:     widget,
	}
	h.sendToClient(c, "state.snapshot", reqID, snap)
}

func (h *Hub) resolveUserProfiles(ctx context.Context, userID int) (UserProfile, UserProfile) {
	if h.hooks.GetUserProfiles != nil {
		if self, partner, err := h.hooks.GetUserProfiles(ctx, userID); err == nil {
			return self, partner
		}
	}
	nowMs := time.Now().UnixMilli()
	u1 := UserProfile{
		ID:           1,
		Username:     "ridho",
		DisplayName:  "Ridho",
		Role:         "admin",
		StatusPreset: "online",
		IsOnline:     h.IsUserOnline(1),
		LastSeenAt:   nowMs,
	}
	u2 := UserProfile{
		ID:           2,
		Username:     "tasa",
		DisplayName:  "Tasa",
		Role:         "partner",
		StatusPreset: "online",
		IsOnline:     h.IsUserOnline(2),
		LastSeenAt:   nowMs,
	}
	if userID == 2 {
		return u2, u1
	}
	return u1, u2
}

func (h *Hub) resolveDisplayName(ctx context.Context, userID int) string {
	self, _ := h.resolveUserProfiles(ctx, userID)
	if self.DisplayName != "" {
		return self.DisplayName
	}
	if userID == 1 {
		return "Ridho"
	}
	return "Tasa"
}

func (h *Hub) broadcastPresenceChanged(ctx context.Context, userID int, online bool) {
	self, _ := h.resolveUserProfiles(ctx, userID)
	preset := self.StatusPreset
	if !online {
		preset = "offline"
	} else if preset == "" || preset == "offline" {
		preset = "online"
	}
	h.BroadcastEvent("presence.changed", PresenceChangedPayload{
		UserID:       userID,
		IsOnline:     online,
		StatusPreset: preset,
		StatusText:   self.StatusText,
		LastSeenAt:   time.Now().UnixMilli(),
	})
}

func (h *Hub) pushWidgetUpdated(ctx context.Context, targetUserID int) {
	if h.hooks.GetWidgetSnapshot == nil {
		return
	}
	if snap, err := h.hooks.GetWidgetSnapshot(ctx, targetUserID); err == nil && snap != nil {
		h.BroadcastToUser(targetUserID, "widget.updated", snap)
	}
}

func (h *Hub) ensureCallLogStarted(ctx context.Context, callEpoch string, callerID int, callerName string, startedAtMs int64, answered bool) bool {
	if h.hooks.OnCallLogCreate == nil || callEpoch == "" {
		return false
	}

	h.callLogMu.Lock()
	if h.activeCallLog != nil && h.activeCallLog.callEpoch == callEpoch {
		if answered {
			h.activeCallLog.answered = true
		}
		h.callLogMu.Unlock()
		return false
	}
	h.callLogMu.Unlock()

	if startedAtMs <= 0 {
		startedAtMs = time.Now().UnixMilli()
	}
	body := fmt.Sprintf("[CALL_ACTIVE:%s:%s]", callEpoch, callerName)
	msgID, msgPayload, err := h.hooks.OnCallLogCreate(ctx, callerID, body)
	if err != nil {
		h.logger.Warn("create call log system message failed", "err", err)
		return false
	}

	h.callLogMu.Lock()
	h.activeCallLog = &activeCallLog{
		callEpoch:   callEpoch,
		messageID:   msgID,
		callerID:    callerID,
		callerName:  callerName,
		startedAtMs: startedAtMs,
		answered:    answered,
	}
	h.callLogMu.Unlock()

	if msgPayload != nil {
		h.BroadcastEvent("chat.message_created", msgPayload)
	}
	return true
}

func (h *Hub) markCallLogAnswered(callEpoch string) {
	h.callLogMu.Lock()
	defer h.callLogMu.Unlock()
	if h.activeCallLog != nil && (callEpoch == "" || h.activeCallLog.callEpoch == callEpoch) {
		h.activeCallLog.answered = true
	}
}

// finalizeCallLog updates the active call log message in # obrolan to [CALL_ENDED:<sec>] or [CALL_MISSED:<caller>].
// If onlyIfUnanswered is true (e.g. ring rejected/canceled/timed out), it skips finalization if the call was already answered.
func (h *Hub) finalizeCallLog(ctx context.Context, onlyIfUnanswered bool) {
	if h.hooks.OnCallLogUpdate == nil {
		return
	}

	h.callLogMu.Lock()
	logEntry := h.activeCallLog
	if logEntry == nil {
		h.callLogMu.Unlock()
		return
	}
	if onlyIfUnanswered && logEntry.answered {
		h.callLogMu.Unlock()
		return
	}
	h.activeCallLog = nil
	h.callLogMu.Unlock()

	var body string
	if logEntry.answered {
		durSec := (time.Now().UnixMilli() - logEntry.startedAtMs) / 1000
		if durSec < 0 {
			durSec = 0
		}
		body = fmt.Sprintf("[CALL_ENDED:%d]", durSec)
	} else {
		body = fmt.Sprintf("[CALL_MISSED:%s]", logEntry.callerName)
	}

	msgPayload, err := h.hooks.OnCallLogUpdate(ctx, logEntry.messageID, body)
	if err != nil {
		h.logger.Warn("update call log system message failed", "message_id", logEntry.messageID, "err", err)
		return
	}
	if msgPayload != nil {
		h.BroadcastEvent("chat.message_updated", msgPayload)
	}
}

func (h *Hub) telemetryLoop() {
	defer h.wg.Done()
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-h.ctx.Done():
			return
		case <-ticker.C:
			subs, totalDevices := h.collectTelemetrySubscribers()
			if len(subs) == 0 {
				continue
			}
			for _, sub := range subs {
				stats := h.rtcMgr.TelemetrySnapshot(sub.rttMs.Load(), totalDevices)
				h.sendToClient(sub, "telemetry.server_stats", "", stats)
			}
		}
	}
}

func (h *Hub) collectTelemetrySubscribers() ([]*clientConn, int) {
	h.mu.RLock()
	defer h.mu.RUnlock()

	total := len(h.slots[0]) + len(h.slots[1])
	var subs []*clientConn
	for _, m := range h.slots {
		for _, c := range m {
			if c.telemetrySub.Load() {
				subs = append(subs, c)
			}
		}
	}
	return subs, total
}

// --- Public Methods Implementing httpapi Narrow Interfaces ---

// BroadcastEvent broadcasts a v1 WS event to all connected devices of both users.
func (h *Hub) BroadcastEvent(eventType string, payload any) {
	raw, err := encodeEnvelope(eventType, "", payload)
	if err != nil {
		return
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, m := range h.slots {
		for _, c := range m {
			h.enqueueRaw(c, raw)
		}
	}
}

// BroadcastToUser sends a v1 WS event to all connected devices of userID.
func (h *Hub) BroadcastToUser(userID int, eventType string, payload any) {
	if userID != 1 && userID != 2 {
		return
	}
	raw, err := encodeEnvelope(eventType, "", payload)
	if err != nil {
		return
	}
	slot := rtc.UserSlot(userID)
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, c := range h.slots[slot] {
		h.enqueueRaw(c, raw)
	}
}

// IsUserOnline reports whether userID currently has at least one active WS connection.
func (h *Hub) IsUserOnline(userID int) bool {
	if userID != 1 && userID != 2 {
		return false
	}
	slot := rtc.UserSlot(userID)
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.slots[slot]) > 0
}

// IsUserInVoiceRoom reports whether userID is currently in Ruang Berdua.
func (h *Hub) IsUserInVoiceRoom(userID int) bool {
	return h.rtcMgr.IsUserInVoiceRoom(userID)
}

// ConnectedDeviceCount returns total active WebSocket connections across both users.
func (h *Hub) ConnectedDeviceCount() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.slots[0]) + len(h.slots[1])
}

// GetICEConfig returns ephemeral TURN/STUN credentials for userID (satisfies httpapi.RTCConfigProvider).
func (h *Hub) GetICEConfig(userID int) any {
	return h.rtcMgr.GetICEConfig(userID)
}

// GetTelemetrySnapshot returns a one-shot TelemetryServerStats snapshot (satisfies httpapi.TelemetryProvider).
func (h *Hub) GetTelemetrySnapshot() any {
	var avgRTT int64
	var count int64
	h.mu.RLock()
	total := len(h.slots[0]) + len(h.slots[1])
	for _, m := range h.slots {
		for _, c := range m {
			if r := c.rttMs.Load(); r > 0 {
				avgRTT += r
				count++
			}
		}
	}
	h.mu.RUnlock()
	if count > 0 {
		avgRTT /= count
	}
	return h.rtcMgr.TelemetrySnapshot(avgRTT, total)
}

// Shutdown broadcasts system.shutdown, closes all WS connections cleanly, and stops background goroutines.
func (h *Hub) Shutdown(ctx context.Context) {
	if !h.shuttingDown.CompareAndSwap(false, true) {
		return
	}

	raw, err := encodeEnvelope("system.shutdown", "", SystemShutdownPayload{
		Reason:           "server_restarting",
		ReconnectAfterMs: 2000,
	})

	h.mu.RLock()
	var conns []*clientConn
	for _, m := range h.slots {
		for _, c := range m {
			conns = append(conns, c)
		}
	}
	h.mu.RUnlock()

	for _, c := range conns {
		if err == nil {
			h.enqueueRaw(c, raw)
		}
	}

	// Brief yield for queued shutdown frames to flush.
	select {
	case <-time.After(150 * time.Millisecond):
	case <-ctx.Done():
	}

	for _, c := range conns {
		_ = c.conn.Close(websocket.StatusGoingAway, "server shutting down")
		c.cancel()
	}

	h.cancel()
	h.rtcMgr.Close()

	done := make(chan struct{})
	go func() {
		h.wg.Wait()
		close(done)
	}()
	select {
	case <-done:
	case <-ctx.Done():
	}
}

func (h *Hub) sendToUserDevice(userID int, deviceID, eventType, reqID string, payload any) int {
	raw, err := encodeEnvelope(eventType, reqID, payload)
	if err != nil {
		return 0
	}
	slot := rtc.UserSlot(userID)
	h.mu.RLock()
	defer h.mu.RUnlock()
	sent := 0
	for _, c := range h.slots[slot] {
		if c.deviceID == deviceID {
			h.enqueueRaw(c, raw)
			sent++
		}
	}
	return sent
}

func (h *Hub) broadcastToUserExceptConn(userID int, skipConnID, eventType string, payload any) {
	raw, err := encodeEnvelope(eventType, "", payload)
	if err != nil {
		return
	}
	slot := rtc.UserSlot(userID)
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, c := range h.slots[slot] {
		if c.id == skipConnID {
			continue
		}
		h.enqueueRaw(c, raw)
	}
}

func (h *Hub) sendToClient(c *clientConn, eventType, reqID string, payload any) {
	raw, err := encodeEnvelope(eventType, reqID, payload)
	if err != nil {
		return
	}
	h.enqueueRaw(c, raw)
}

func (h *Hub) sendError(c *clientConn, code, msg, refID string) {
	h.sendToClient(c, "error", refID, ErrorPayload{
		Code:    code,
		Message: msg,
		RefID:   refID,
	})
}

func (h *Hub) enqueueRaw(c *clientConn, raw []byte) {
	if c.closed.Load() {
		return
	}
	select {
	case c.sendCh <- raw:
	default:
		// Slow/dead client protection: drop conn so client triggers clean reconnect + snapshot resync.
		if c.closed.CompareAndSwap(false, true) {
			c.cancel()
			_ = c.conn.Close(websocket.StatusPolicyViolation, "slow consumer")
		}
	}
}

func encodeEnvelope(eventType, reqID string, payload any) ([]byte, error) {
	env := OutgoingEnvelope{
		V:       ProtocolVersion,
		Type:    eventType,
		ID:      reqID,
		Ts:      time.Now().UnixMilli(),
		Payload: payload,
	}
	return json.Marshal(env)
}
