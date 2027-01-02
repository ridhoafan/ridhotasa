package httpapi

import (
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"time"

	"ridhotasa/backend/internal/auth"
	"ridhotasa/backend/internal/push"
	"ridhotasa/backend/internal/storage"
	"ridhotasa/backend/internal/updater"
)

// EventBroadcaster is implemented by ws.Hub so REST mutations broadcast real-time WS events.
type EventBroadcaster interface {
	BroadcastEvent(eventType string, payload any)
	BroadcastToUser(userID int, eventType string, payload any)
}

// PresenceProvider is implemented by ws.Hub / rtc.Manager for live online & voice-room status.
type PresenceProvider interface {
	IsUserOnline(userID int) bool
	IsUserInVoiceRoom(userID int) bool
}

// RTCConfigProvider is implemented by rtc.Manager to return ephemeral ICE/TURN configuration.
type RTCConfigProvider interface {
	GetICEConfig(userID int) any
}

// TelemetryProvider is implemented by rtc.Manager for the hidden Tech Inspector.
type TelemetryProvider interface {
	GetTelemetrySnapshot() any
}

// Dependencies wires storage, auth, push, updater, and optional real-time peers.
type Dependencies struct {
	Store          *storage.Store
	Auth           *auth.Service
	Push           push.Notifier
	Updater        *updater.Service
	MediaDir       string
	MaxUploadBytes int64
	PublicBaseURL  string
	Broadcaster    EventBroadcaster
	Presence       PresenceProvider
	RTCConfig      RTCConfigProvider
	Telemetry      TelemetryProvider
	Logger         *slog.Logger
}

// Server holds HTTP handlers and middleware dependencies for ridhotasa REST API.
type Server struct {
	store          *storage.Store
	auth           *auth.Service
	push           push.Notifier
	updater        *updater.Service
	mediaDir       string
	maxUploadBytes int64
	publicBaseURL  string
	broadcaster    EventBroadcaster
	presence       PresenceProvider
	rtcConfig      RTCConfigProvider
	telemetry      TelemetryProvider
	logger         *slog.Logger

	authLimiter   *rateLimiter
	nudgeLimiter  *rateLimiter
	beRealLimiter *rateLimiter
}

// NewServer constructs a Server with safe defaults.
func NewServer(deps Dependencies) *Server {
	logger := deps.Logger
	if logger == nil {
		logger = slog.Default()
	}
	mediaDir := deps.MediaDir
	if mediaDir == "" {
		mediaDir = filepath.Join("data", "media")
	}
	_ = os.MkdirAll(mediaDir, 0o755)

	maxUpload := deps.MaxUploadBytes
	if maxUpload <= 0 {
		maxUpload = 50 << 20 // 50 MiB
	}
	notifier := deps.Push
	if notifier == nil {
		notifier = push.NewNoopNotifier(logger)
	}

	return &Server{
		store:          deps.Store,
		auth:           deps.Auth,
		push:           notifier,
		updater:        deps.Updater,
		mediaDir:       mediaDir,
		maxUploadBytes: maxUpload,
		publicBaseURL:  deps.PublicBaseURL,
		broadcaster:    deps.Broadcaster,
		presence:       deps.Presence,
		rtcConfig:      deps.RTCConfig,
		telemetry:      deps.Telemetry,
		logger:         logger,
		authLimiter:   newRateLimiter(10, time.Minute),
		nudgeLimiter:  newRateLimiter(3, 15*time.Second),
		beRealLimiter: newRateLimiter(3, time.Minute),
	}
}

// RegisterRoutes attaches all OpenAPI REST endpoints to mux using Go 1.22+ ServeMux patterns.
func (s *Server) RegisterRoutes(mux *http.ServeMux) {
	// System
	mux.HandleFunc("GET /api/health", s.handleHealth)

	// Public Auth & Pairing
	mux.HandleFunc("GET /api/auth/slots", s.handleAuthSlots)
	mux.HandleFunc("POST /api/auth/login", s.handleAuthLogin)
	mux.HandleFunc("POST /api/auth/pair", s.handleAuthPair)
	mux.HandleFunc("POST /api/auth/refresh", s.handleAuthRefresh)

	// Authenticated Auth & Devices
	mux.HandleFunc("POST /api/auth/pairing-code", s.requireAuth(s.handleCreatePairingCode))
	mux.HandleFunc("POST /api/auth/logout", s.requireAuth(s.handleAuthLogout))
	mux.HandleFunc("POST /api/auth/ws-ticket", s.requireAuth(s.handleWSTicket))
	mux.HandleFunc("GET /api/devices", s.requireAuth(s.handleListDevices))
	mux.HandleFunc("PUT /api/devices/fcm-token", s.requireAuth(s.handleUpdateFCMToken))
	mux.HandleFunc("DELETE /api/devices/{id}", s.requireAuth(s.handleDeleteDevice))

	// Users, Status & Daily Mood
	mux.HandleFunc("GET /api/me", s.requireAuth(s.handleGetMe))
	mux.HandleFunc("GET /api/partner", s.requireAuth(s.handleGetPartner))
	mux.HandleFunc("PATCH /api/me/profile", s.requireAuth(s.handleUpdateProfile))
	mux.HandleFunc("PUT /api/me/status", s.requireAuth(s.handleUpdateStatus))
	mux.HandleFunc("PUT /api/me/mood", s.requireAuth(s.handleUpdateMood))

	// Channels (starter + custom CRUD)
	mux.HandleFunc("GET /api/channels", s.requireAuth(s.handleListChannels))
	mux.HandleFunc("POST /api/channels", s.requireAuth(s.handleCreateChannel))
	mux.HandleFunc("PATCH /api/channels/{id}", s.requireAuth(s.handleUpdateChannel))
	mux.HandleFunc("DELETE /api/channels/{id}", s.requireAuth(s.handleDeleteChannel))

	// Messages & Shared Channel Media Gallery
	mux.HandleFunc("GET /api/channels/{id}/messages", s.requireAuth(s.handleListMessages))
	mux.HandleFunc("GET /api/channels/{id}/media", s.requireAuth(s.handleListChannelMedia))
	mux.HandleFunc("POST /api/channels/{id}/messages", s.requireAuth(s.handleCreateMessage))
	mux.HandleFunc("PATCH /api/messages/{id}", s.requireAuth(s.handleUpdateMessage))
	mux.HandleFunc("DELETE /api/messages/{id}", s.requireAuth(s.handleDeleteMessage))
	mux.HandleFunc("PUT /api/messages/{id}/pin", s.requireAuth(s.handlePinMessage))
	mux.HandleFunc("PUT /api/messages/{id}/reactions", s.requireAuth(s.handleToggleReaction))
	mux.HandleFunc("PATCH /api/messages/{id}/album", s.requireAuth(s.handleSetMessageAlbum))

	// Memories & Albums (v1.1.0)
	mux.HandleFunc("GET /api/memories/albums", s.requireAuth(s.handleListMemoryAlbums))
	mux.HandleFunc("POST /api/memories/albums", s.requireAuth(s.handleCreateMemoryAlbum))
	mux.HandleFunc("PATCH /api/memories/albums/{id}", s.requireAuth(s.handleUpdateMemoryAlbum))
	mux.HandleFunc("DELETE /api/memories/albums/{id}", s.requireAuth(s.handleDeleteMemoryAlbum))
	mux.HandleFunc("GET /api/memories", s.requireAuth(s.handleListMemories))

	// Media
	mux.HandleFunc("POST /api/media", s.requireAuth(s.handleUploadMedia))
	mux.HandleFunc("GET /api/media/{id}", s.requireAuthOrQueryToken(s.handleDownloadMedia))
	mux.HandleFunc("GET /api/media/{id}/thumb", s.requireAuthOrQueryToken(s.handleDownloadMediaThumb))

	// Watchlist
	mux.HandleFunc("GET /api/watchlist", s.requireAuth(s.handleListWatchlist))
	mux.HandleFunc("POST /api/watchlist", s.requireAuth(s.handleCreateWatchlist))
	mux.HandleFunc("PATCH /api/watchlist/{id}", s.requireAuth(s.handleUpdateWatchlist))
	mux.HandleFunc("DELETE /api/watchlist/{id}", s.requireAuth(s.handleDeleteWatchlist))

	// LDR Widget, Locket Photo, Nudges & Checklist
	mux.HandleFunc("GET /api/ldr/widget-snapshot", s.requireAuth(s.handleGetWidgetSnapshot))
	mux.HandleFunc("PATCH /api/ldr/meta", s.requireAuth(s.handleUpdateCoupleMeta))
	mux.HandleFunc("POST /api/ldr/locket", s.requireAuth(s.handleSendLocket))
	mux.HandleFunc("GET /api/ldr/locket/history", s.requireAuth(s.handleListLocketHistory))
	mux.HandleFunc("POST /api/ldr/nudge", s.requireAuth(s.handleSendNudge))
	mux.HandleFunc("POST /api/ldr/streak-nudge", s.requireAuth(s.handleStreakNudge))
	mux.HandleFunc("POST /api/ldr/bereal-prompt", s.requireAuth(s.handleBeRealPrompt))
	mux.HandleFunc("GET /api/ldr/checklist", s.requireAuth(s.handleListChecklist))
	mux.HandleFunc("POST /api/ldr/checklist", s.requireAuth(s.handleCreateChecklist))
	mux.HandleFunc("PATCH /api/ldr/checklist/{id}", s.requireAuth(s.handleUpdateChecklist))
	mux.HandleFunc("DELETE /api/ldr/checklist/{id}", s.requireAuth(s.handleDeleteChecklist))

	// Couple Milestones (v1.2.0)
	mux.HandleFunc("GET /api/ldr/milestones", s.requireAuth(s.handleListMilestones))
	mux.HandleFunc("POST /api/ldr/milestones", s.requireAuth(s.handleCreateMilestone))
	mux.HandleFunc("PATCH /api/ldr/milestones/{id}", s.requireAuth(s.handleUpdateMilestone))
	mux.HandleFunc("DELETE /api/ldr/milestones/{id}", s.requireAuth(s.handleDeleteMilestone))

	// RTC & Telemetry (bridged with go-rtc)
	mux.HandleFunc("GET /api/rtc/ice-config", s.requireAuth(s.handleGetICEConfig))
	mux.HandleFunc("GET /api/rtc/telemetry", s.requireAuth(s.handleGetTelemetry))

	// In-App Auto-Updater (latest check & binary download are public so
	// clients can self-update even if their 24h access token expired;
	// publish & history remain strictly protected).
	mux.HandleFunc("GET /api/releases/latest", s.handleReleaseLatest)
	mux.HandleFunc("GET /api/releases/download/{id}", s.handleReleaseDownload)
	mux.HandleFunc("POST /api/releases/publish", s.handleReleasePublish)
	mux.HandleFunc("GET /api/releases", s.requireAuth(s.handleReleaseList))
}

// Handler wraps a ServeMux with panic recovery, CORS, and structured request logging.
func (s *Server) Handler(mux *http.ServeMux) http.Handler {
	return s.recoverMiddleware(s.corsMiddleware(s.logMiddleware(mux)))
}

func (s *Server) isOnline(userID int64) bool {
	if s.presence == nil {
		return false
	}
	return s.presence.IsUserOnline(int(userID))
}

func (s *Server) isInVoice(userID int64) bool {
	if s.presence == nil {
		return false
	}
	return s.presence.IsUserInVoiceRoom(int(userID))
}

func (s *Server) broadcast(eventType string, payload any) {
	if s.broadcaster != nil {
		s.broadcaster.BroadcastEvent(eventType, payload)
	}
}

func (s *Server) broadcastToUser(userID int64, eventType string, payload any) {
	if s.broadcaster != nil {
		s.broadcaster.BroadcastToUser(int(userID), eventType, payload)
	}
}

func partnerIDOf(userID int64) int64 {
	if userID == 1 {
		return 2
	}
	return 1
}
