package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"

	"ridhotasa/backend/internal/storage"
)

var (
	ErrInvalidCredentials = errors.New("invalid username or password")
	ErrInvalidPairingCode = errors.New("invalid or expired pairing code")
	ErrAdminOnly          = errors.New("admin role required")
)

// Verifier is the narrow interface consumed by ws/ and httpapi/ middleware.
type Verifier interface {
	VerifyAccessToken(token string) (*Claims, error)
	ConsumeWSTicket(ticket string) (*Claims, error)
}

// Config configures token lifetimes and HMAC secret.
type Config struct {
	Secret       string
	AccessTTL    time.Duration
	RefreshTTL   time.Duration
	RefreshGrace time.Duration
	WSTicketTTL  time.Duration
	PairingTTL   time.Duration
}

// BootstrapConfig holds first-boot credentials for the 2 fixed accounts.
type BootstrapConfig struct {
	User1Username    string
	User1DisplayName string
	User1Password    string
	User2Username    string
	User2DisplayName string
	User2Password    string
}

type wsTicketEntry struct {
	claims    Claims
	expiresAt time.Time
}

// Service implements 2-person zero-registration auth, pairing, refresh rotation, and WS tickets.
type Service struct {
	store        *storage.Store
	secret       []byte
	accessTTL    time.Duration
	refreshTTL   time.Duration
	refreshGrace time.Duration
	wsTicketTTL  time.Duration
	pairingTTL   time.Duration

	revMu          sync.RWMutex
	revokedDevices map[string]struct{}

	ticketMu  sync.Mutex
	wsTickets map[string]wsTicketEntry
}

// NewService initializes the auth service and loads revoked devices into memory.
func NewService(store *storage.Store, cfg Config) *Service {
	if cfg.Secret == "" {
		cfg.Secret = "ridhotasa-dev-secret-change-in-prod"
	}
	if cfg.AccessTTL <= 0 {
		cfg.AccessTTL = 24 * time.Hour
	}
	if cfg.RefreshTTL <= 0 {
		cfg.RefreshTTL = 180 * 24 * time.Hour
	}
	if cfg.RefreshGrace <= 0 {
		cfg.RefreshGrace = 30 * time.Second
	}
	if cfg.WSTicketTTL <= 0 {
		cfg.WSTicketTTL = 30 * time.Second
	}
	if cfg.PairingTTL <= 0 {
		cfg.PairingTTL = 10 * time.Minute
	}

	svc := &Service{
		store:          store,
		secret:         []byte(cfg.Secret),
		accessTTL:      cfg.AccessTTL,
		refreshTTL:     cfg.RefreshTTL,
		refreshGrace:   cfg.RefreshGrace,
		wsTicketTTL:    cfg.WSTicketTTL,
		pairingTTL:     cfg.PairingTTL,
		revokedDevices: make(map[string]struct{}),
		wsTickets:      make(map[string]wsTicketEntry),
	}

	if store != nil {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		if ids, err := store.ListRevokedDeviceIDs(ctx); err == nil {
			for _, id := range ids {
				svc.revokedDevices[id] = struct{}{}
			}
		}
		cancel()
	}
	return svc
}

// BootstrapDefaultUsers seeds the strictly 2 fixed user slots when the database has no users yet.
func (s *Service) BootstrapDefaultUsers(ctx context.Context, cfg BootstrapConfig) error {
	count, err := s.store.CountUsers(ctx)
	if err != nil {
		return err
	}
	if count >= 2 {
		return nil
	}

	if cfg.User1Username == "" {
		cfg.User1Username = "ridho"
	}
	if cfg.User1DisplayName == "" {
		cfg.User1DisplayName = "Ridho"
	}
	if cfg.User1Password == "" {
		cfg.User1Password = "ridho-dev"
	}
	if cfg.User2Username == "" {
		cfg.User2Username = "tasa"
	}
	if cfg.User2DisplayName == "" {
		cfg.User2DisplayName = "Tasa"
	}
	if cfg.User2Password == "" {
		cfg.User2Password = "tasa-dev"
	}

	if _, err := s.store.GetUserByID(ctx, 1); errors.Is(err, storage.ErrNotFound) {
		hash1, err := HashPassword(cfg.User1Password)
		if err != nil {
			return fmt.Errorf("hash user 1 password: %w", err)
		}
		if err := s.store.CreateUserSlot(ctx, storage.UserRecord{
			ID:           1,
			Username:     cfg.User1Username,
			DisplayName:  cfg.User1DisplayName,
			PasswordHash: hash1,
			Role:         "admin",
			StatusPreset: "online",
		}); err != nil && !errors.Is(err, storage.ErrConflict) {
			return err
		}
	}

	if _, err := s.store.GetUserByID(ctx, 2); errors.Is(err, storage.ErrNotFound) {
		hash2, err := HashPassword(cfg.User2Password)
		if err != nil {
			return fmt.Errorf("hash user 2 password: %w", err)
		}
		if err := s.store.CreateUserSlot(ctx, storage.UserRecord{
			ID:           2,
			Username:     cfg.User2Username,
			DisplayName:  cfg.User2DisplayName,
			PasswordHash: hash2,
			Role:         "partner",
			StatusPreset: "online",
		}); err != nil && !errors.Is(err, storage.ErrConflict) {
			return err
		}
	}
	return nil
}

// ResetPassword resets the password for fixed slot 1 or 2 (used by CLI --reset-password).
func (s *Service) ResetPassword(ctx context.Context, slot int64, newPassword string) error {
	if slot != 1 && slot != 2 {
		return fmt.Errorf("%w: slot must be 1 or 2", storage.ErrInvalidInput)
	}
	hash, err := HashPassword(newPassword)
	if err != nil {
		return err
	}
	return s.store.UpdateUserPasswordHash(ctx, slot, hash)
}

// LoginInput holds credentials + device metadata for POST /api/auth/login.
type LoginInput struct {
	Username   string `json:"username"`
	Password   string `json:"password"`
	DeviceName string `json:"device_name"`
	Platform   string `json:"platform"`
	AppVersion string `json:"app_version"`
}

// Login authenticates one of the 2 fixed accounts and creates a device session.
func (s *Service) Login(ctx context.Context, in LoginInput, isOnline func(int64) bool) (storage.AuthLoginResponse, error) {
	u, err := s.store.GetUserByUsername(ctx, strings.TrimSpace(in.Username))
	if err != nil {
		return storage.AuthLoginResponse{}, ErrInvalidCredentials
	}
	ok, err := VerifyPassword(in.Password, u.PasswordHash)
	if err != nil || !ok {
		return storage.AuthLoginResponse{}, ErrInvalidCredentials
	}
	return s.createSessionForUser(ctx, u, in.DeviceName, in.Platform, in.AppVersion, isOnline)
}

// PairingCodeResponse is returned by POST /api/auth/pairing-code.
type PairingCodeResponse struct {
	Code      string `json:"code"`
	QRPayload string `json:"qr_payload"`
	ExpiresAt int64  `json:"expires_at"`
}

// GeneratePairingCode lets admin (slot 1) generate a single-use 6-char code for partner (slot 2).
func (s *Service) GeneratePairingCode(ctx context.Context, claims *Claims, serverURL string) (PairingCodeResponse, error) {
	if claims == nil || claims.Role != "admin" || claims.UserID != 1 {
		return PairingCodeResponse{}, ErrAdminOnly
	}
	code, err := GeneratePairingCode()
	if err != nil {
		return PairingCodeResponse{}, err
	}
	expiresAt := time.Now().Add(s.pairingTTL).UnixMilli()
	if err := s.store.CreatePairingCode(ctx, HashSHA256Hex(code), 2, claims.UserID, expiresAt); err != nil {
		return PairingCodeResponse{}, err
	}
	qrBytes, _ := json.Marshal(map[string]string{
		"server_url": serverURL,
		"code":       code,
	})
	return PairingCodeResponse{
		Code:      code,
		QRPayload: string(qrBytes),
		ExpiresAt: expiresAt,
	}, nil
}

// PairInput holds fields for POST /api/auth/pair.
type PairInput struct {
	Code       string `json:"code"`
	DeviceName string `json:"device_name"`
	Platform   string `json:"platform"`
	AppVersion string `json:"app_version"`
}

// Pair redeems a single-use 6-char pairing code and issues a full device session.
func (s *Service) Pair(ctx context.Context, in PairInput, isOnline func(int64) bool) (storage.AuthLoginResponse, error) {
	norm := NormalizePairingCode(in.Code)
	if len(norm) != 6 {
		return storage.AuthLoginResponse{}, ErrInvalidPairingCode
	}
	targetUserID, err := s.store.ConsumePairingCode(ctx, HashSHA256Hex(norm))
	if err != nil {
		return storage.AuthLoginResponse{}, ErrInvalidPairingCode
	}
	u, err := s.store.GetUserByID(ctx, targetUserID)
	if err != nil {
		return storage.AuthLoginResponse{}, ErrInvalidPairingCode
	}
	return s.createSessionForUser(ctx, u, in.DeviceName, in.Platform, in.AppVersion, isOnline)
}

// Refresh rotates a refresh token (with a 30s grace window for flaky mobile retries)
// and returns a fresh access token + refresh token pair.
func (s *Service) Refresh(ctx context.Context, refreshToken string, isOnline func(int64) bool) (storage.AuthLoginResponse, error) {
	refreshToken = strings.TrimSpace(refreshToken)
	if refreshToken == "" {
		return storage.AuthLoginResponse{}, ErrInvalidToken
	}
	now := time.Now()
	nowMs := now.UnixMilli()
	hash := HashSHA256Hex(refreshToken)

	dev, _, err := s.store.GetDeviceByRefreshHash(ctx, hash, nowMs)
	if err != nil {
		return storage.AuthLoginResponse{}, ErrInvalidToken
	}
	if dev.RevokedAt != nil || s.isDeviceRevoked(dev.ID) {
		return storage.AuthLoginResponse{}, ErrRevokedToken
	}
	if nowMs > dev.ExpiresAt {
		return storage.AuthLoginResponse{}, ErrExpiredToken
	}

	u, err := s.store.GetUserByID(ctx, dev.UserID)
	if err != nil {
		return storage.AuthLoginResponse{}, ErrInvalidToken
	}

	newRefresh, newRefreshHash, err := GenerateOpaqueToken("rt_")
	if err != nil {
		return storage.AuthLoginResponse{}, err
	}
	graceUntil := now.Add(s.refreshGrace).UnixMilli()
	newRefreshExp := now.Add(s.refreshTTL).UnixMilli()
	if err := s.store.RotateDeviceRefreshToken(ctx, dev.ID, dev.RefreshTokenHash, newRefreshHash, graceUntil, newRefreshExp); err != nil {
		return storage.AuthLoginResponse{}, err
	}

	return s.buildAuthResponse(ctx, u, dev.ID, newRefresh, now, isOnline)
}

// RevokeDevice permanently revokes a device session both in SQLite and in memory.
func (s *Service) RevokeDevice(ctx context.Context, userID int64, deviceID string) error {
	if err := s.store.RevokeDevice(ctx, userID, deviceID); err != nil {
		return err
	}
	s.revMu.Lock()
	s.revokedDevices[deviceID] = struct{}{}
	s.revMu.Unlock()
	return nil
}

// VerifyAccessToken validates signature, expiry, and device revocation state.
func (s *Service) VerifyAccessToken(token string) (*Claims, error) {
	claims, err := ParseAccessToken(token, s.secret, time.Now())
	if err != nil {
		return nil, err
	}
	if s.isDeviceRevoked(claims.DeviceID) {
		return nil, ErrRevokedToken
	}
	return claims, nil
}

// WSTicketResponse is returned by POST /api/auth/ws-ticket.
type WSTicketResponse struct {
	Ticket    string `json:"ticket"`
	ExpiresAt int64  `json:"expires_at"`
}

// IssueWSTicket issues a short-lived single-use WebSocket upgrade ticket (30s TTL).
func (s *Service) IssueWSTicket(claims *Claims) (WSTicketResponse, error) {
	if claims == nil {
		return WSTicketResponse{}, ErrInvalidToken
	}
	plain, _, err := GenerateOpaqueToken("wst_")
	if err != nil {
		return WSTicketResponse{}, err
	}
	now := time.Now()
	exp := now.Add(s.wsTicketTTL)

	s.ticketMu.Lock()
	for k, v := range s.wsTickets {
		if now.After(v.expiresAt) {
			delete(s.wsTickets, k)
		}
	}
	s.wsTickets[plain] = wsTicketEntry{
		claims:    *claims,
		expiresAt: exp,
	}
	s.ticketMu.Unlock()

	return WSTicketResponse{
		Ticket:    plain,
		ExpiresAt: exp.UnixMilli(),
	}, nil
}

// ConsumeWSTicket atomically validates and deletes a single-use WebSocket upgrade ticket.
func (s *Service) ConsumeWSTicket(ticket string) (*Claims, error) {
	now := time.Now()
	s.ticketMu.Lock()
	entry, ok := s.wsTickets[ticket]
	if ok {
		delete(s.wsTickets, ticket)
	}
	s.ticketMu.Unlock()

	if !ok {
		return nil, ErrInvalidToken
	}
	if now.After(entry.expiresAt) {
		return nil, ErrExpiredToken
	}
	if s.isDeviceRevoked(entry.claims.DeviceID) {
		return nil, ErrRevokedToken
	}
	c := entry.claims
	return &c, nil
}

func (s *Service) isDeviceRevoked(deviceID string) bool {
	s.revMu.RLock()
	_, ok := s.revokedDevices[deviceID]
	s.revMu.RUnlock()
	return ok
}

func (s *Service) createSessionForUser(
	ctx context.Context,
	u storage.UserRecord,
	deviceName, platform, appVersion string,
	isOnline func(int64) bool,
) (storage.AuthLoginResponse, error) {
	platform = strings.ToLower(strings.TrimSpace(platform))
	switch platform {
	case "android", "windows", "other":
	default:
		platform = "other"
	}
	deviceName = strings.TrimSpace(deviceName)
	if deviceName == "" {
		deviceName = platform + " device"
	}

	now := time.Now()
	nowMs := now.UnixMilli()
	deviceID := "dev_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	refreshPlain, refreshHash, err := GenerateOpaqueToken("rt_")
	if err != nil {
		return storage.AuthLoginResponse{}, err
	}
	dev := storage.Device{
		ID:               deviceID,
		UserID:           u.ID,
		DeviceName:       deviceName,
		Platform:         platform,
		AppVersion:       strings.TrimSpace(appVersion),
		RefreshTokenHash: refreshHash,
		LastActiveAt:     nowMs,
		ExpiresAt:        now.Add(s.refreshTTL).UnixMilli(),
		CreatedAt:        nowMs,
	}
	if err := s.store.CreateDevice(ctx, dev); err != nil {
		return storage.AuthLoginResponse{}, err
	}
	_ = s.store.TouchUserLastSeen(ctx, u.ID)
	return s.buildAuthResponse(ctx, u, deviceID, refreshPlain, now, isOnline)
}

func (s *Service) buildAuthResponse(
	ctx context.Context,
	u storage.UserRecord,
	deviceID, refreshPlain string,
	now time.Time,
	isOnline func(int64) bool,
) (storage.AuthLoginResponse, error) {
	accessExp := now.Add(s.accessTTL)
	claims := Claims{
		UserID:   u.ID,
		DeviceID: deviceID,
		Role:     u.Role,
		Exp:      accessExp.Unix(),
	}
	accessToken, err := SignAccessToken(claims, s.secret)
	if err != nil {
		return storage.AuthLoginResponse{}, err
	}

	userOnline := true
	partnerOnline := false
	if isOnline != nil {
		userOnline = isOnline(u.ID) || true
	}
	partnerRec, err := s.store.GetPartnerByUserID(ctx, u.ID)
	var partnerProfile storage.UserProfile
	if err == nil {
		if isOnline != nil {
			partnerOnline = isOnline(partnerRec.ID)
		}
		partnerProfile = partnerRec.ToProfile(partnerOnline)
	}

	return storage.AuthLoginResponse{
		AccessToken:  accessToken,
		RefreshToken: refreshPlain,
		ExpiresAt:    accessExp.UnixMilli(),
		DeviceID:     deviceID,
		User:         u.ToProfile(userOnline),
		Partner:      partnerProfile,
	}, nil
}
