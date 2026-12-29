package syncengine

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"
)

const (
	SourceNone      = "none"
	SourceYouTube   = "youtube"
	SourceLocalFile = "local_file"

	StatePlaying   = "playing"
	StatePaused    = "paused"
	StateBuffering = "buffering"

	DefaultTickInterval    = 5 * time.Second
	DefaultBufferTimeout   = 15 * time.Second
	DefaultSeekDebounceGap = 150 * time.Millisecond
)

// FileMeta describes a local video file for fast cross-peer identity & duration matching.
type FileMeta struct {
	Name       string `json:"name"`
	DurationMs int64  `json:"duration_ms"`
	SizeBytes  int64  `json:"size_bytes"`
	QuickHash  string `json:"quick_hash"`
}

// State is the authoritative Watch-Sync state matching contracts/examples/ws_sync_state.json.
type State struct {
	Active            bool      `json:"active"`
	SessionID         string    `json:"session_id"`
	Version           int64     `json:"version"`
	SourceType        string    `json:"source_type"`
	MediaID           string    `json:"media_id"`
	Title             string    `json:"title"`
	FileMeta          *FileMeta `json:"file_meta"`
	State             string    `json:"state"`
	PositionMs        int64     `json:"position_ms"`
	PlaybackRate      float64   `json:"playback_rate"`
	UpdatedAtServerMs int64     `json:"updated_at_server_ms"`
	ControllerUserID  int       `json:"controller_user_id"`
	ActorUserID       int       `json:"actor_user_id"`
	OpID              string    `json:"op_id"`
	ReadyUserIDs      []int     `json:"ready_user_ids"`
	BufferingUserIDs  []int     `json:"buffering_user_ids"`
}

// TickPayload is broadcast periodically while playing so clients silently converge drift.
type TickPayload struct {
	SessionID         string `json:"session_id"`
	Version           int64  `json:"version"`
	PositionMs        int64  `json:"position_ms"`
	UpdatedAtServerMs int64  `json:"updated_at_server_ms"`
}

// LoadCmd loads a new YouTube or local file Watch-Sync session.
type LoadCmd struct {
	OpID       string    `json:"op_id"`
	SourceType string    `json:"source_type"`
	MediaID    string    `json:"media_id"`
	Title      string    `json:"title"`
	FileMeta   *FileMeta `json:"file_meta"`
}

// ReadyCmd reports a peer's readiness and optional local file metadata.
type ReadyCmd struct {
	SessionID string    `json:"session_id"`
	Ready     bool      `json:"ready"`
	FileMeta  *FileMeta `json:"file_meta"`
}

// PlayCmd resumes playback at an optional position.
type PlayCmd struct {
	OpID       string `json:"op_id"`
	SessionID  string `json:"session_id"`
	PositionMs *int64 `json:"position_ms,omitempty"`
}

// PauseCmd pauses playback at an optional position.
type PauseCmd struct {
	OpID       string `json:"op_id"`
	SessionID  string `json:"session_id"`
	PositionMs *int64 `json:"position_ms,omitempty"`
}

// SeekCmd moves the authoritative timeline to position_ms.
type SeekCmd struct {
	OpID       string `json:"op_id"`
	SessionID  string `json:"session_id"`
	PositionMs int64  `json:"position_ms"`
}

// RateCmd adjusts playback speed.
type RateCmd struct {
	OpID         string  `json:"op_id"`
	SessionID    string  `json:"session_id"`
	PlaybackRate float64 `json:"playback_rate"`
}

// BufferCmd marks a user as buffering or recovered.
type BufferCmd struct {
	SessionID  string `json:"session_id"`
	Buffering  bool   `json:"buffering"`
	PositionMs *int64 `json:"position_ms,omitempty"`
	ForcePause bool   `json:"force_pause,omitempty"`
}

// CloseCmd ends the active Watch-Sync session.
type CloseCmd struct {
	SessionID string `json:"session_id"`
}

// Options configures intervals and clock injection for testing.
type Options struct {
	NowFn          func() time.Time
	TickInterval   time.Duration
	BufferTimeout  time.Duration
	SeekDebounceMs int64
}

// Engine manages authoritative server-clock Watch-Sync state for the 2-person app.
type Engine struct {
	mu                sync.Mutex
	nowFn             func() time.Time
	tickInterval      time.Duration
	bufferTimeout     time.Duration
	seekDebounce      time.Duration
	state             State
	resumeAfterBuffer bool
	bufferStartedAt   time.Time
	lastSeekByUser    map[int]time.Time
	recentOpIDs       map[string]struct{}
	recentOpOrder     []string
}

// New creates a Watch-Sync engine in its idle paused state.
func New(opts ...Options) *Engine {
	var opt Options
	if len(opts) > 0 {
		opt = opts[0]
	}
	nowFn := opt.NowFn
	if nowFn == nil {
		nowFn = time.Now
	}
	tickInterval := opt.TickInterval
	if tickInterval <= 0 {
		tickInterval = DefaultTickInterval
	}
	bufferTimeout := opt.BufferTimeout
	if bufferTimeout <= 0 {
		bufferTimeout = DefaultBufferTimeout
	}
	seekDebounce := DefaultSeekDebounceGap
	if opt.SeekDebounceMs > 0 {
		seekDebounce = time.Duration(opt.SeekDebounceMs) * time.Millisecond
	}

	nowMs := nowFn().UnixMilli()
	return &Engine{
		nowFn:          nowFn,
		tickInterval:   tickInterval,
		bufferTimeout:  bufferTimeout,
		seekDebounce:   seekDebounce,
		lastSeekByUser: make(map[int]time.Time, 2),
		recentOpIDs:    make(map[string]struct{}, 64),
		state: State{
			Active:            false,
			SessionID:         "",
			Version:           0,
			SourceType:        SourceNone,
			MediaID:           "",
			Title:             "",
			FileMeta:          nil,
			State:             StatePaused,
			PositionMs:        0,
			PlaybackRate:      1.0,
			UpdatedAtServerMs: nowMs,
			ControllerUserID:  0,
			ActorUserID:       0,
			OpID:              "",
			ReadyUserIDs:      []int{},
			BufferingUserIDs:  []int{},
		},
	}
}

// Snapshot returns an immutable copy of the current authoritative state.
func (e *Engine) Snapshot() State {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.cloneStateLocked()
}

// Load starts or replaces the Watch-Sync session with YouTube or a local file.
func (e *Engine) Load(userID int, cmd LoadCmd) (State, error) {
	if cmd.SourceType != SourceYouTube && cmd.SourceType != SourceLocalFile {
		return State{}, fmt.Errorf("invalid source_type %q: must be youtube or local_file", cmd.SourceType)
	}
	if cmd.MediaID == "" {
		return State{}, errors.New("media_id is required")
	}

	e.mu.Lock()
	defer e.mu.Unlock()

	if e.isDuplicateOpLocked(cmd.OpID) {
		return e.cloneStateLocked(), nil
	}

	nowMs := e.nowFn().UnixMilli()
	var metaCopy *FileMeta
	if cmd.FileMeta != nil {
		cp := *cmd.FileMeta
		metaCopy = &cp
	}

	e.state.Active = true
	e.state.SessionID = "sync_" + uuid.NewString()[:12]
	e.state.Version++
	e.state.SourceType = cmd.SourceType
	e.state.MediaID = cmd.MediaID
	e.state.Title = cmd.Title
	if e.state.Title == "" && metaCopy != nil {
		e.state.Title = metaCopy.Name
	}
	e.state.FileMeta = metaCopy
	e.state.State = StatePaused
	e.state.PositionMs = 0
	e.state.PlaybackRate = 1.0
	e.state.UpdatedAtServerMs = nowMs
	e.state.ControllerUserID = userID
	e.state.ActorUserID = userID
	e.state.OpID = cmd.OpID
	e.state.ReadyUserIDs = []int{userID}
	e.state.BufferingUserIDs = []int{}
	e.resumeAfterBuffer = false
	e.bufferStartedAt = time.Time{}

	e.recordOpLocked(cmd.OpID)
	return e.cloneStateLocked(), nil
}

// Ready updates a user's readiness for the active Watch-Sync session.
func (e *Engine) Ready(userID int, cmd ReadyCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}

	nowMs := e.nowFn().UnixMilli()
	if cmd.Ready {
		if !slices.Contains(e.state.ReadyUserIDs, userID) {
			e.state.ReadyUserIDs = append(e.state.ReadyUserIDs, userID)
			slices.Sort(e.state.ReadyUserIDs)
		}
	} else {
		e.state.ReadyUserIDs = removeInt(e.state.ReadyUserIDs, userID)
	}

	if e.state.FileMeta == nil && cmd.FileMeta != nil {
		cp := *cmd.FileMeta
		e.state.FileMeta = &cp
	}

	e.state.PositionMs = e.projectedPositionLocked(nowMs)
	e.state.UpdatedAtServerMs = nowMs
	e.state.Version++
	e.state.ActorUserID = userID
	e.state.OpID = ""
	return e.cloneStateLocked(), true
}

// Play transitions the timeline to playing (or marks pending resume if partner is buffering).
func (e *Engine) Play(userID int, cmd PlayCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}
	if e.isDuplicateOpLocked(cmd.OpID) {
		return e.cloneStateLocked(), false
	}

	nowMs := e.nowFn().UnixMilli()
	if cmd.PositionMs != nil && *cmd.PositionMs >= 0 {
		e.state.PositionMs = *cmd.PositionMs
	} else {
		e.state.PositionMs = e.projectedPositionLocked(nowMs)
	}

	e.state.BufferingUserIDs = removeInt(e.state.BufferingUserIDs, userID)
	if len(e.state.BufferingUserIDs) > 0 && e.state.SourceType != SourceYouTube {
		e.state.State = StateBuffering
		e.resumeAfterBuffer = true
	} else {
		e.state.State = StatePlaying
		e.resumeAfterBuffer = false
		e.bufferStartedAt = time.Time{}
	}

	e.state.UpdatedAtServerMs = nowMs
	e.state.Version++
	e.state.ControllerUserID = userID
	e.state.ActorUserID = userID
	e.state.OpID = cmd.OpID
	e.recordOpLocked(cmd.OpID)
	return e.cloneStateLocked(), true
}

// Pause freezes the timeline at the requested or projected position.
func (e *Engine) Pause(userID int, cmd PauseCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}
	if e.isDuplicateOpLocked(cmd.OpID) {
		return e.cloneStateLocked(), false
	}

	nowMs := e.nowFn().UnixMilli()
	if cmd.PositionMs != nil && *cmd.PositionMs >= 0 {
		e.state.PositionMs = *cmd.PositionMs
	} else {
		e.state.PositionMs = e.projectedPositionLocked(nowMs)
	}

	e.state.State = StatePaused
	e.resumeAfterBuffer = false
	e.bufferStartedAt = time.Time{}
	e.state.UpdatedAtServerMs = nowMs
	e.state.Version++
	e.state.ControllerUserID = userID
	e.state.ActorUserID = userID
	e.state.OpID = cmd.OpID
	e.recordOpLocked(cmd.OpID)
	return e.cloneStateLocked(), true
}

// Seek moves the playback cursor to cmd.PositionMs with anti-spam debouncing.
func (e *Engine) Seek(userID int, cmd SeekCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}
	if e.isDuplicateOpLocked(cmd.OpID) {
		return e.cloneStateLocked(), false
	}

	now := e.nowFn()
	if last, ok := e.lastSeekByUser[userID]; ok && now.Sub(last) < e.seekDebounce && cmd.OpID == "" {
		return e.cloneStateLocked(), false
	}
	e.lastSeekByUser[userID] = now

	pos := cmd.PositionMs
	if pos < 0 {
		pos = 0
	}
	e.state.PositionMs = pos
	e.state.UpdatedAtServerMs = now.UnixMilli()
	e.state.Version++
	e.state.ControllerUserID = userID
	e.state.ActorUserID = userID
	e.state.OpID = cmd.OpID
	e.recordOpLocked(cmd.OpID)
	return e.cloneStateLocked(), true
}

// SetRate updates playback_rate while preserving timeline continuity.
func (e *Engine) SetRate(userID int, cmd RateCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}
	if e.isDuplicateOpLocked(cmd.OpID) {
		return e.cloneStateLocked(), false
	}

	rate := cmd.PlaybackRate
	if rate < 0.25 {
		rate = 0.25
	} else if rate > 4.0 {
		rate = 4.0
	}

	nowMs := e.nowFn().UnixMilli()
	e.state.PositionMs = e.projectedPositionLocked(nowMs)
	e.state.PlaybackRate = rate
	e.state.UpdatedAtServerMs = nowMs
	e.state.Version++
	e.state.ControllerUserID = userID
	e.state.ActorUserID = userID
	e.state.OpID = cmd.OpID
	e.recordOpLocked(cmd.OpID)
	return e.cloneStateLocked(), true
}

// Buffer marks a user as buffering or finished buffering.
func (e *Engine) Buffer(userID int, cmd BufferCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.matchesActiveSessionLocked(cmd.SessionID) {
		return e.cloneStateLocked(), false
	}

	now := e.nowFn()
	nowMs := now.UnixMilli()

	// Smooth YouTube Sync: do not force-pause the whole session on brief YouTube
	// client micro-buffering (prevents cross-peer seek/buffer ping-pong).
	if e.state.SourceType == SourceYouTube && !cmd.ForcePause {
		if cmd.Buffering {
			if !slices.Contains(e.state.BufferingUserIDs, userID) {
				e.state.BufferingUserIDs = append(e.state.BufferingUserIDs, userID)
				slices.Sort(e.state.BufferingUserIDs)
			}
		} else {
			e.state.BufferingUserIDs = removeInt(e.state.BufferingUserIDs, userID)
		}
		return e.cloneStateLocked(), false
	}

	if cmd.Buffering {
		if !slices.Contains(e.state.BufferingUserIDs, userID) {
			e.state.BufferingUserIDs = append(e.state.BufferingUserIDs, userID)
			slices.Sort(e.state.BufferingUserIDs)
		}
		if e.state.State == StatePlaying {
			e.resumeAfterBuffer = true
		}
		if cmd.PositionMs != nil && *cmd.PositionMs >= 0 {
			e.state.PositionMs = *cmd.PositionMs
		} else {
			e.state.PositionMs = e.projectedPositionLocked(nowMs)
		}
		e.state.State = StateBuffering
		if e.bufferStartedAt.IsZero() {
			e.bufferStartedAt = now
		}
	} else {
		e.state.BufferingUserIDs = removeInt(e.state.BufferingUserIDs, userID)
		if len(e.state.BufferingUserIDs) == 0 {
			e.bufferStartedAt = time.Time{}
			if e.state.State == StateBuffering && e.resumeAfterBuffer {
				e.state.State = StatePlaying
				e.resumeAfterBuffer = false
			} else if e.state.State == StateBuffering {
				e.state.State = StatePaused
			}
		}
	}

	e.state.UpdatedAtServerMs = nowMs
	e.state.Version++
	e.state.ActorUserID = userID
	e.state.OpID = ""
	return e.cloneStateLocked(), true
}

// CloseSession terminates the active Watch-Sync session.
func (e *Engine) CloseSession(userID int, cmd CloseCmd) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.state.Active {
		return e.cloneStateLocked(), false
	}
	if cmd.SessionID != "" && cmd.SessionID != e.state.SessionID {
		return e.cloneStateLocked(), false
	}

	nowMs := e.nowFn().UnixMilli()
	e.state.Active = false
	e.state.SessionID = ""
	e.state.Version++
	e.state.SourceType = SourceNone
	e.state.MediaID = ""
	e.state.Title = ""
	e.state.FileMeta = nil
	e.state.State = StatePaused
	e.state.PositionMs = 0
	e.state.PlaybackRate = 1.0
	e.state.UpdatedAtServerMs = nowMs
	e.state.ControllerUserID = 0
	e.state.ActorUserID = userID
	e.state.OpID = ""
	e.state.ReadyUserIDs = []int{}
	e.state.BufferingUserIDs = []int{}
	e.resumeAfterBuffer = false
	e.bufferStartedAt = time.Time{}
	return e.cloneStateLocked(), true
}

// OnUserDisconnected ensures a dropped user cannot permanently freeze playback in buffering state.
func (e *Engine) OnUserDisconnected(userID int) (State, bool) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.state.Active {
		return e.cloneStateLocked(), false
	}

	changed := false
	if slices.Contains(e.state.BufferingUserIDs, userID) {
		e.state.BufferingUserIDs = removeInt(e.state.BufferingUserIDs, userID)
		changed = true
		if len(e.state.BufferingUserIDs) == 0 {
			e.bufferStartedAt = time.Time{}
			if e.state.State == StateBuffering && e.resumeAfterBuffer {
				e.state.State = StatePlaying
				e.resumeAfterBuffer = false
			} else if e.state.State == StateBuffering {
				e.state.State = StatePaused
			}
		}
	}
	if !changed {
		return e.cloneStateLocked(), false
	}

	e.state.UpdatedAtServerMs = e.nowFn().UnixMilli()
	e.state.Version++
	e.state.ActorUserID = userID
	e.state.OpID = ""
	return e.cloneStateLocked(), true
}

// Step evaluates periodic tick emission and buffer safety timeout.
func (e *Engine) Step() (tick *TickPayload, recoveredState *State) {
	e.mu.Lock()
	defer e.mu.Unlock()

	if !e.state.Active {
		return nil, nil
	}

	now := e.nowFn()
	nowMs := now.UnixMilli()

	// Safety timeout: never freeze forever if a peer stalled while buffering.
	if e.state.State == StateBuffering && !e.bufferStartedAt.IsZero() && now.Sub(e.bufferStartedAt) >= e.bufferTimeout {
		e.state.BufferingUserIDs = []int{}
		e.bufferStartedAt = time.Time{}
		if e.resumeAfterBuffer {
			e.state.State = StatePlaying
			e.resumeAfterBuffer = false
		} else {
			e.state.State = StatePaused
		}
		e.state.UpdatedAtServerMs = nowMs
		e.state.Version++
		e.state.ActorUserID = 0
		e.state.OpID = ""
		st := e.cloneStateLocked()
		return nil, &st
	}

	if e.state.State == StatePlaying {
		pos := e.projectedPositionLocked(nowMs)
		return &TickPayload{
			SessionID:         e.state.SessionID,
			Version:           e.state.Version,
			PositionMs:        pos,
			UpdatedAtServerMs: nowMs,
		}, nil
	}

	return nil, nil
}

// RunLoop runs the periodic 5s tick & buffer-timeout loop until ctx is canceled.
func (e *Engine) RunLoop(ctx context.Context, onTick func(TickPayload), onState func(State)) {
	ticker := time.NewTicker(e.tickInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			tick, recovered := e.Step()
			if recovered != nil && onState != nil {
				onState(*recovered)
			}
			if tick != nil && onTick != nil {
				onTick(*tick)
			}
		}
	}
}

func (e *Engine) matchesActiveSessionLocked(sessionID string) bool {
	if !e.state.Active {
		return false
	}
	return sessionID == "" || sessionID == e.state.SessionID
}

func (e *Engine) projectedPositionLocked(nowMs int64) int64 {
	if !e.state.Active || e.state.State != StatePlaying {
		return e.state.PositionMs
	}
	elapsed := nowMs - e.state.UpdatedAtServerMs
	if elapsed <= 0 {
		return e.state.PositionMs
	}
	return e.state.PositionMs + int64(float64(elapsed)*e.state.PlaybackRate)
}

func (e *Engine) isDuplicateOpLocked(opID string) bool {
	if opID == "" {
		return false
	}
	_, exists := e.recentOpIDs[opID]
	return exists
}

func (e *Engine) recordOpLocked(opID string) {
	if opID == "" {
		return
	}
	e.recentOpIDs[opID] = struct{}{}
	e.recentOpOrder = append(e.recentOpOrder, opID)
	if len(e.recentOpOrder) > 64 {
		evict := e.recentOpOrder[0]
		e.recentOpOrder = e.recentOpOrder[1:]
		delete(e.recentOpIDs, evict)
	}
}

func (e *Engine) cloneStateLocked() State {
	cp := e.state
	if e.state.FileMeta != nil {
		fm := *e.state.FileMeta
		cp.FileMeta = &fm
	}
	cp.ReadyUserIDs = make([]int, len(e.state.ReadyUserIDs))
	copy(cp.ReadyUserIDs, e.state.ReadyUserIDs)
	cp.BufferingUserIDs = make([]int, len(e.state.BufferingUserIDs))
	copy(cp.BufferingUserIDs, e.state.BufferingUserIDs)
	return cp
}

func removeInt(items []int, target int) []int {
	out := items[:0]
	for _, v := range items {
		if v != target {
			out = append(out, v)
		}
	}
	return out
}
