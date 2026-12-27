package rtc

import (
	"errors"
	"math"
	"runtime"
	"sync"
	"time"

	"github.com/google/uuid"

	"ridhotasa/backend/internal/turnserver"
)

const (
	DefaultReconnectGrace = 10 * time.Second
	DefaultRingTimeout    = 45 * time.Second

	ConnStateConnected    = "connected"
	ConnStateReconnecting = "reconnecting"

	AudioPresetNormal  = "normal"
	AudioPresetWhisper = "whisper"
)

// Options configures timers and clock injection for Manager.
type Options struct {
	ReconnectGrace time.Duration
	RingTimeout    time.Duration
	NowFn          func() time.Time
}

// Manager owns the permanent 2-person Ruang Berdua voice/video room, call ringing, ICE config, and server telemetry.
type Manager struct {
	turnSrv        *turnserver.Server
	reconnectGrace time.Duration
	ringTimeout    time.Duration
	nowFn          func() time.Time
	startedAt      time.Time

	mu           sync.Mutex
	closed       bool
	callEpoch    string
	roomStarted  int64
	participants [2]*RoomParticipant
	graceTimers  [2]*time.Timer
	activeRing   *CallIncomingPayload
	ringTimer    *time.Timer
}

// NewManager creates an RTC Manager backed by an optional embedded turnserver.Server.
func NewManager(turnSrv *turnserver.Server, opts ...Options) *Manager {
	var opt Options
	if len(opts) > 0 {
		opt = opts[0]
	}
	grace := opt.ReconnectGrace
	if grace <= 0 {
		grace = DefaultReconnectGrace
	}
	ringTimeout := opt.RingTimeout
	if ringTimeout <= 0 {
		ringTimeout = DefaultRingTimeout
	}
	nowFn := opt.NowFn
	if nowFn == nil {
		nowFn = time.Now
	}

	return &Manager{
		turnSrv:        turnSrv,
		reconnectGrace: grace,
		ringTimeout:    ringTimeout,
		nowFn:          nowFn,
		startedAt:      nowFn(),
	}
}

// UserSlot maps fixed user ID (1 or 2) to deterministic slot (0 or 1).
func UserSlot(userID int) int {
	if userID == 2 {
		return 1
	}
	return 0
}

// IsPolite returns deterministic Perfect Negotiation role: user 1 = impolite (false), user 2 = polite (true).
func IsPolite(userID int) bool {
	return userID == 2
}

// PartnerUserID returns the opposite user ID in the fixed 2-person system.
func PartnerUserID(userID int) int {
	if userID == 1 {
		return 2
	}
	return 1
}

// GetICEConfig generates ephemeral HMAC-SHA1 TURN/STUN credentials and deterministic polite role for userID.
func (m *Manager) GetICEConfig(userID int) ICEConfigResponse {
	slot := UserSlot(userID)
	polite := IsPolite(userID)
	now := m.nowFn()

	resp := ICEConfigResponse{
		ICEServers: []ICEServerEntry{},
		TTLSeconds: 43200,
		ExpiresAt:  now.Add(12 * time.Hour).UnixMilli(),
		Polite:     polite,
		UserSlot:   slot,
	}

	if m.turnSrv == nil {
		resp.ICEServers = append(resp.ICEServers, ICEServerEntry{
			URLs: []string{"stun:stun.l.google.com:19302"},
		})
		return resp
	}

	stunURLs := m.turnSrv.STUNURLs()
	if len(stunURLs) > 0 {
		resp.ICEServers = append(resp.ICEServers, ICEServerEntry{
			URLs: stunURLs,
		})
	}

	turnURLs := m.turnSrv.TURNURLs()
	if len(turnURLs) > 0 {
		username, cred, expiresAtMs, ttlSec, err := m.turnSrv.GenerateCredentials(userID)
		if err == nil {
			resp.TTLSeconds = ttlSec
			resp.ExpiresAt = expiresAtMs
			resp.ICEServers = append(resp.ICEServers, ICEServerEntry{
				URLs:       turnURLs,
				Username:   username,
				Credential: cred,
			})
		}
	}

	return resp
}

// RoomSnapshot returns a thread-safe copy of Ruang Berdua state.
func (m *Manager) RoomSnapshot() RoomState {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.roomSnapshotLocked()
}

// ActiveRing returns a copy of the currently ringing call, or nil if none.
func (m *Manager) ActiveRing() *CallIncomingPayload {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.activeRing == nil {
		return nil
	}
	cp := *m.activeRing
	return &cp
}

// IsUserInVoiceRoom reports whether userID is currently a participant in Ruang Berdua.
func (m *Manager) IsUserInVoiceRoom(userID int) bool {
	if userID != 1 && userID != 2 {
		return false
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.participants[UserSlot(userID)] != nil
}

// ActiveRTCDeviceID returns the device currently holding the user's voice/video lock, or "".
func (m *Manager) ActiveRTCDeviceID(userID int) string {
	if userID != 1 && userID != 2 {
		return ""
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	p := m.participants[UserSlot(userID)]
	if p == nil {
		return ""
	}
	return p.DeviceID
}

// CurrentCallEpoch returns the active room's call_epoch (or active ring's call_epoch if room is empty).
func (m *Manager) CurrentCallEpoch() string {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.callEpoch != "" {
		return m.callEpoch
	}
	if m.activeRing != nil {
		return m.activeRing.CallEpoch
	}
	return ""
}

// JoinRoom joins or transfers userID's active RTC device into Ruang Berdua.
// Returns the updated RoomState and any previously displaced deviceID for the same user.
func (m *Manager) JoinRoom(userID int, deviceID string, req JoinRoomRequest) (RoomState, string) {
	m.mu.Lock()
	defer m.mu.Unlock()

	slot := UserSlot(userID)
	nowMs := m.nowFn().UnixMilli()

	// Cancel any pending reconnect grace timer for this user.
	m.stopGraceTimerLocked(slot)

	var displacedDeviceID string
	if existing := m.participants[slot]; existing != nil && existing.DeviceID != deviceID {
		displacedDeviceID = existing.DeviceID
	}

	if m.callEpoch == "" {
		if m.activeRing != nil && m.activeRing.CallEpoch != "" {
			m.callEpoch = m.activeRing.CallEpoch
		} else {
			m.callEpoch = "epoch_" + uuid.NewString()[:12]
		}
		m.roomStarted = nowMs
	}

	preset := req.AudioPreset
	if preset != AudioPresetWhisper {
		preset = AudioPresetNormal
	}
	if req.SleepMode {
		preset = AudioPresetWhisper
		req.CamOn = false
	}

	joinedAt := nowMs
	if existing := m.participants[slot]; existing != nil {
		joinedAt = existing.JoinedAt
	}

	m.participants[slot] = &RoomParticipant{
		UserID:          userID,
		UserSlot:        slot,
		DeviceID:        deviceID,
		ConnectionState: ConnStateConnected,
		Muted:           req.Muted,
		Deafened:        false,
		CamOn:           req.CamOn,
		ScreenOn:        false,
		SleepMode:       req.SleepMode,
		AudioPreset:     preset,
		JoinedAt:        joinedAt,
	}

	// If an incoming ring was targeting this user, clear the ring upon joining.
	if m.activeRing != nil && m.activeRing.CallerID != userID {
		m.clearRingLocked()
	}

	return m.roomSnapshotLocked(), displacedDeviceID
}

// LeaveRoom removes userID from Ruang Berdua. Never kicks the remaining partner.
func (m *Manager) LeaveRoom(userID int, deviceID string) (RoomState, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	slot := UserSlot(userID)
	p := m.participants[slot]
	if p == nil {
		return m.roomSnapshotLocked(), false
	}
	if deviceID != "" && p.DeviceID != deviceID {
		return m.roomSnapshotLocked(), false
	}

	m.stopGraceTimerLocked(slot)
	m.participants[slot] = nil

	if m.participants[0] == nil && m.participants[1] == nil {
		m.callEpoch = ""
		m.roomStarted = 0
	}

	return m.roomSnapshotLocked(), true
}

// UpdateMediaState updates mute/deafen/cam/screen/sleep/preset flags for an active participant.
func (m *Manager) UpdateMediaState(userID int, deviceID string, req MediaStateRequest) (RoomState, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	slot := UserSlot(userID)
	p := m.participants[slot]
	if p == nil {
		return m.roomSnapshotLocked(), false
	}
	if deviceID != "" && p.DeviceID != deviceID {
		return m.roomSnapshotLocked(), false
	}

	if req.Muted != nil {
		p.Muted = *req.Muted
	}
	if req.Deafened != nil {
		p.Deafened = *req.Deafened
	}
	if req.CamOn != nil {
		p.CamOn = *req.CamOn
	}
	if req.ScreenOn != nil {
		p.ScreenOn = *req.ScreenOn
	}
	if req.SleepMode != nil {
		p.SleepMode = *req.SleepMode
		if p.SleepMode {
			p.CamOn = false
			p.AudioPreset = AudioPresetWhisper
		}
	}
	if req.AudioPreset == AudioPresetNormal || req.AudioPreset == AudioPresetWhisper {
		p.AudioPreset = req.AudioPreset
	}

	return m.roomSnapshotLocked(), true
}

// MarkDeviceDisconnected puts an active RTC participant into "reconnecting" for reconnectGrace (default 10s).
// If the grace timer expires without reconnect, ONLY that user is removed and onGraceExpired is called.
func (m *Manager) MarkDeviceDisconnected(userID int, deviceID string, onGraceExpired func(RoomState)) (RoomState, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.closed {
		return m.roomSnapshotLocked(), false
	}

	slot := UserSlot(userID)
	p := m.participants[slot]
	if p == nil || p.DeviceID != deviceID {
		return m.roomSnapshotLocked(), false
	}

	p.ConnectionState = ConnStateReconnecting
	m.stopGraceTimerLocked(slot)
	expectedDevice := deviceID
	m.graceTimers[slot] = time.AfterFunc(m.reconnectGrace, func() {
		m.mu.Lock()
		if m.closed {
			m.mu.Unlock()
			return
		}
		curr := m.participants[slot]
		if curr == nil || curr.DeviceID != expectedDevice || curr.ConnectionState != ConnStateReconnecting {
			m.mu.Unlock()
			return
		}
		m.participants[slot] = nil
		m.graceTimers[slot] = nil
		if m.participants[0] == nil && m.participants[1] == nil {
			m.callEpoch = ""
			m.roomStarted = 0
		}
		snap := m.roomSnapshotLocked()
		m.mu.Unlock()

		if onGraceExpired != nil {
			onGraceExpired(snap)
		}
	})

	return m.roomSnapshotLocked(), true
}

// MarkDeviceReconnected restores a reconnecting participant back to "connected" and cancels the grace timer.
func (m *Manager) MarkDeviceReconnected(userID int, deviceID string) (RoomState, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	slot := UserSlot(userID)
	p := m.participants[slot]
	if p == nil || p.DeviceID != deviceID || p.ConnectionState != ConnStateReconnecting {
		return m.roomSnapshotLocked(), false
	}

	m.stopGraceTimerLocked(slot)
	p.ConnectionState = ConnStateConnected
	return m.roomSnapshotLocked(), true
}

// StartRing initiates a call ring (with 45s timeout) and ensures the caller has a call_epoch.
func (m *Manager) StartRing(callerID int, callerName, callMode string, onTimeout func(CallEndedPayload)) (*CallIncomingPayload, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.closed {
		return nil, errors.New("rtc manager closed")
	}
	if m.activeRing != nil {
		return nil, errors.New("call ring already active")
	}
	if callMode == "" {
		callMode = "voice"
	}

	now := m.nowFn()
	epoch := m.callEpoch
	if epoch == "" {
		epoch = "epoch_" + uuid.NewString()[:12]
		m.callEpoch = epoch
		m.roomStarted = now.UnixMilli()
	}

	callID := "call_" + uuid.NewString()[:12]
	ring := &CallIncomingPayload{
		CallID:     callID,
		CallEpoch:  epoch,
		CallerID:   callerID,
		CallerName: callerName,
		CallMode:   callMode,
		ExpiresAt:  now.Add(m.ringTimeout).UnixMilli(),
	}
	m.activeRing = ring

	m.ringTimer = time.AfterFunc(m.ringTimeout, func() {
		m.mu.Lock()
		if m.closed || m.activeRing == nil || m.activeRing.CallID != callID {
			m.mu.Unlock()
			return
		}
		m.activeRing = nil
		m.ringTimer = nil
		if m.participants[0] == nil && m.participants[1] == nil {
			m.callEpoch = ""
			m.roomStarted = 0
		}
		m.mu.Unlock()

		if onTimeout != nil {
			onTimeout(CallEndedPayload{
				CallID: callID,
				Reason: "timeout",
			})
		}
	})

	cp := *ring
	return &cp, nil
}

// AcceptRing atomically clears the ring and joins userID into Ruang Berdua.
func (m *Manager) AcceptRing(userID int, deviceID, callID string, camOn bool) (RoomState, *CallAnsweredPayload, string, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.activeRing == nil || (callID != "" && m.activeRing.CallID != callID) {
		return m.roomSnapshotLocked(), nil, "", false
	}

	ring := *m.activeRing
	m.clearRingLocked()

	slot := UserSlot(userID)
	m.stopGraceTimerLocked(slot)

	var displaced string
	if existing := m.participants[slot]; existing != nil && existing.DeviceID != deviceID {
		displaced = existing.DeviceID
	}

	nowMs := m.nowFn().UnixMilli()
	if m.callEpoch == "" {
		m.callEpoch = ring.CallEpoch
		m.roomStarted = nowMs
	}

	m.participants[slot] = &RoomParticipant{
		UserID:          userID,
		UserSlot:        slot,
		DeviceID:        deviceID,
		ConnectionState: ConnStateConnected,
		Muted:           false,
		Deafened:        false,
		CamOn:           camOn,
		ScreenOn:        false,
		SleepMode:       false,
		AudioPreset:     AudioPresetNormal,
		JoinedAt:        nowMs,
	}

	ans := &CallAnsweredPayload{
		CallID:       ring.CallID,
		CallEpoch:    m.callEpoch,
		AnsweredByID: userID,
	}
	return m.roomSnapshotLocked(), ans, displaced, true
}

// RejectRing rejects an incoming call ring.
func (m *Manager) RejectRing(userID int, callID, reason string) (*CallEndedPayload, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.activeRing == nil || (callID != "" && m.activeRing.CallID != callID) {
		return nil, false
	}
	if reason == "" {
		reason = "rejected"
	}
	ended := &CallEndedPayload{
		CallID: m.activeRing.CallID,
		Reason: reason,
	}
	m.clearRingLocked()
	if m.participants[0] == nil && m.participants[1] == nil {
		m.callEpoch = ""
		m.roomStarted = 0
	}
	return ended, true
}

// CancelRing cancels an outgoing call ring.
func (m *Manager) CancelRing(userID int, callID string) (*CallEndedPayload, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.activeRing == nil || (callID != "" && m.activeRing.CallID != callID) {
		return nil, false
	}
	if m.activeRing.CallerID != userID {
		return nil, false
	}
	ended := &CallEndedPayload{
		CallID: m.activeRing.CallID,
		Reason: "canceled",
	}
	m.clearRingLocked()
	if m.participants[0] == nil && m.participants[1] == nil {
		m.callEpoch = ""
		m.roomStarted = 0
	}
	return ended, true
}

// Hangup leaves the room and cancels any active ring originated by userID.
func (m *Manager) Hangup(userID int, deviceID, callEpoch string) (RoomState, *CallEndedPayload, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()

	var ended *CallEndedPayload
	if m.activeRing != nil && (callEpoch == "" || m.activeRing.CallEpoch == callEpoch) {
		ended = &CallEndedPayload{
			CallID: m.activeRing.CallID,
			Reason: "hangup",
		}
		m.clearRingLocked()
	}

	slot := UserSlot(userID)
	changed := false
	if p := m.participants[slot]; p != nil && (deviceID == "" || p.DeviceID == deviceID) {
		m.stopGraceTimerLocked(slot)
		m.participants[slot] = nil
		changed = true
	}

	if m.participants[0] == nil && m.participants[1] == nil {
		m.callEpoch = ""
		m.roomStarted = 0
	}

	return m.roomSnapshotLocked(), ended, changed || ended != nil
}

// TelemetrySnapshot returns server telemetry formatted for ws_telemetry_server_stats.json.
func (m *Manager) TelemetrySnapshot(wsRTTMs int64, connectedDevices int) TelemetryServerStats {
	var mem runtime.MemStats
	runtime.ReadMemStats(&mem)
	memMB := math.Round((float64(mem.Alloc)/(1024*1024))*10) / 10

	var turnMetrics turnserver.MetricsSnapshot
	if m.turnSrv != nil {
		turnMetrics = m.turnSrv.SnapshotMetrics()
	}

	uptime := int64(m.nowFn().Sub(m.startedAt).Seconds())
	if uptime < 0 {
		uptime = 0
	}

	return TelemetryServerStats{
		Goroutines:       runtime.NumGoroutine(),
		MemAllocMB:       memMB,
		TurnActiveAllocs: turnMetrics.ActiveAllocations,
		TurnRxBps:        turnMetrics.RxBps,
		TurnTxBps:        turnMetrics.TxBps,
		WsRttMs:          wsRTTMs,
		ConnectedDevices: connectedDevices,
		UptimeSec:        uptime,
	}
}

// Close cancels all active grace/ring timers cleanly.
func (m *Manager) Close() {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.closed = true
	m.stopGraceTimerLocked(0)
	m.stopGraceTimerLocked(1)
	m.clearRingLocked()
}

func (m *Manager) roomSnapshotLocked() RoomState {
	participants := make([]RoomParticipant, 0, 2)
	for _, p := range m.participants {
		if p != nil {
			participants = append(participants, *p)
		}
	}
	return RoomState{
		CallEpoch:    m.callEpoch,
		StartedAt:    m.roomStarted,
		Participants: participants,
	}
}

func (m *Manager) stopGraceTimerLocked(slot int) {
	if m.graceTimers[slot] != nil {
		m.graceTimers[slot].Stop()
		m.graceTimers[slot] = nil
	}
}

func (m *Manager) clearRingLocked() {
	if m.ringTimer != nil {
		m.ringTimer.Stop()
		m.ringTimer = nil
	}
	m.activeRing = nil
}
