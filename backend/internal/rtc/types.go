package rtc

// ICEServerEntry matches contracts/examples/rest_rtc_ice_config_response.json.
type ICEServerEntry struct {
	URLs       []string `json:"urls"`
	Username   string   `json:"username,omitempty"`
	Credential string   `json:"credential,omitempty"`
}

// ICEConfigResponse matches contracts/examples/rest_rtc_ice_config_response.json.
type ICEConfigResponse struct {
	ICEServers []ICEServerEntry `json:"ice_servers"`
	TTLSeconds int              `json:"ttl_seconds"`
	ExpiresAt  int64            `json:"expires_at"`
	Polite     bool             `json:"polite"`
	UserSlot   int              `json:"user_slot"`
}

// RoomParticipant matches contracts/examples/ws_room_state.json.
type RoomParticipant struct {
	UserID          int    `json:"user_id"`
	UserSlot        int    `json:"user_slot"`
	DeviceID        string `json:"device_id"`
	ConnectionState string `json:"connection_state"`
	Muted           bool   `json:"muted"`
	Deafened        bool   `json:"deafened"`
	CamOn           bool   `json:"cam_on"`
	ScreenOn        bool   `json:"screen_on"`
	SleepMode       bool   `json:"sleep_mode"`
	AudioPreset     string `json:"audio_preset"`
	JoinedAt        int64  `json:"joined_at"`
}

// RoomState matches contracts/examples/ws_room_state.json.
type RoomState struct {
	CallEpoch    string            `json:"call_epoch"`
	StartedAt    int64             `json:"started_at"`
	Participants []RoomParticipant `json:"participants"`
}

// JoinRoomRequest is the client payload for room.join.
type JoinRoomRequest struct {
	CallMode    string `json:"call_mode"`
	Muted       bool   `json:"muted"`
	CamOn       bool   `json:"cam_on"`
	SleepMode   bool   `json:"sleep_mode"`
	AudioPreset string `json:"audio_preset,omitempty"`
}

// LeaveRoomRequest is the client payload for room.leave.
type LeaveRoomRequest struct {
	Reason string `json:"reason"`
}

// MediaStateRequest is the client payload for room.media_state.
type MediaStateRequest struct {
	Muted       *bool  `json:"muted,omitempty"`
	Deafened    *bool  `json:"deafened,omitempty"`
	CamOn       *bool  `json:"cam_on,omitempty"`
	ScreenOn    *bool  `json:"screen_on,omitempty"`
	SleepMode   *bool  `json:"sleep_mode,omitempty"`
	AudioPreset string `json:"audio_preset,omitempty"`
}

// CallRingRequest is the client payload for call.ring.
type CallRingRequest struct {
	CallMode string `json:"call_mode"`
}

// CallIncomingPayload matches contracts/examples/ws_call_incoming.json.
type CallIncomingPayload struct {
	CallID     string `json:"call_id"`
	CallEpoch  string `json:"call_epoch"`
	CallerID   int    `json:"caller_id"`
	CallerName string `json:"caller_name"`
	CallMode   string `json:"call_mode"`
	ExpiresAt  int64  `json:"expires_at"`
}

// CallAcceptRequest is the client payload for call.accept.
type CallAcceptRequest struct {
	CallID string `json:"call_id"`
	CamOn  bool   `json:"cam_on"`
}

// CallRejectRequest is the client payload for call.reject.
type CallRejectRequest struct {
	CallID string `json:"call_id"`
	Reason string `json:"reason"`
}

// CallCancelRequest is the client payload for call.cancel.
type CallCancelRequest struct {
	CallID string `json:"call_id"`
}

// CallHangupRequest is the client payload for call.hangup.
type CallHangupRequest struct {
	CallEpoch string `json:"call_epoch"`
}

// CallEndedPayload is sent on call.ended.
type CallEndedPayload struct {
	CallID string `json:"call_id"`
	Reason string `json:"reason"`
}

// CallAnsweredPayload is sent on call.answered.
type CallAnsweredPayload struct {
	CallID       string `json:"call_id"`
	CallEpoch    string `json:"call_epoch"`
	AnsweredByID int    `json:"answered_by_id"`
}

// DescriptionPayload matches contracts/examples/ws_rtc_description.json.
type DescriptionPayload struct {
	CallEpoch  string `json:"call_epoch"`
	FromUserID int    `json:"from_user_id"`
	SDPType    string `json:"sdp_type"`
	SDP        string `json:"sdp"`
}

// IceCandidatePayload matches contracts/examples/ws_rtc_ice_candidate.json.
type IceCandidatePayload struct {
	CallEpoch     string `json:"call_epoch"`
	FromUserID    int    `json:"from_user_id"`
	Candidate     string `json:"candidate"`
	SDPMid        string `json:"sdp_mid"`
	SDPMLineIndex int    `json:"sdp_mline_index"`
}

// TrackMetaPayload matches contracts/examples/ws_rtc_track_meta.json.
type TrackMetaPayload struct {
	CallEpoch   string `json:"call_epoch"`
	FromUserID  int    `json:"from_user_id"`
	StreamID    string `json:"stream_id"`
	TrackID     string `json:"track_id"`
	Purpose     string `json:"purpose"`
	ContentHint string `json:"content_hint"`
}

// IceRestartPayload is relayed on rtc.ice_restart.
type IceRestartPayload struct {
	CallEpoch  string `json:"call_epoch"`
	FromUserID int    `json:"from_user_id,omitempty"`
	Reason     string `json:"reason"`
}

// TelemetryServerStats matches contracts/examples/ws_telemetry_server_stats.json.
type TelemetryServerStats struct {
	Goroutines       int     `json:"goroutines"`
	MemAllocMB       float64 `json:"mem_alloc_mb"`
	TurnActiveAllocs int32   `json:"turn_active_allocs"`
	TurnRxBps        int64   `json:"turn_rx_bps"`
	TurnTxBps        int64   `json:"turn_tx_bps"`
	WsRttMs          int64   `json:"ws_rtt_ms"`
	ConnectedDevices int     `json:"connected_devices"`
	UptimeSec        int64   `json:"uptime_sec"`
}
