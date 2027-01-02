package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"ridhotasa/backend/internal/auth"
	"ridhotasa/backend/internal/httpapi"
	"ridhotasa/backend/internal/push"
	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/storage"
	"ridhotasa/backend/internal/syncengine"
	"ridhotasa/backend/internal/turnserver"
	"ridhotasa/backend/internal/updater"
	"ridhotasa/backend/internal/ws"
)

func main() {
	var (
		resetPassword = flag.Bool("reset-password", false, "Reset password for fixed user slot (1 or 2) and exit")
		resetSlot     = flag.Int64("slot", 1, "Target user slot (1=admin, 2=partner) for --reset-password")
		newPassword   = flag.String("password", "", "New password for --reset-password")
	)
	flag.Parse()

	cfg := loadConfigFromEnv()
	logger := newLogger(cfg.AppEnv)
	slog.SetDefault(logger)

	if *resetPassword {
		if err := runResetPassword(cfg, *resetSlot, *newPassword, logger); err != nil {
			logger.Error("password reset failed", "err", err)
			os.Exit(1)
		}
		return
	}

	if err := runServer(cfg, logger); err != nil {
		logger.Error("server exited with error", "err", err)
		os.Exit(1)
	}
}

func newLogger(appEnv string) *slog.Logger {
	level := slog.LevelInfo
	if appEnv == "dev" {
		level = slog.LevelDebug
		return slog.New(slog.NewTextHandler(os.Stdout, &slog.HandlerOptions{Level: level}))
	}
	return slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: level}))
}

func runResetPassword(cfg ServerConfig, slot int64, password string, logger *slog.Logger) error {
	if password == "" {
		return errors.New("--password is required with --reset-password")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	store, err := storage.Open(ctx, cfg.DBPath)
	if err != nil {
		return fmt.Errorf("open storage: %w", err)
	}
	defer store.Close()

	authSvc := auth.NewService(store, auth.Config{Secret: cfg.AuthSecret})
	if err := authSvc.BootstrapDefaultUsers(ctx, auth.BootstrapConfig{
		User1Username:    cfg.User1Username,
		User1DisplayName: cfg.User1DisplayName,
		User1Password:    cfg.User1Password,
		User2Username:    cfg.User2Username,
		User2DisplayName: cfg.User2DisplayName,
		User2Password:    cfg.User2Password,
	}); err != nil {
		return fmt.Errorf("bootstrap users: %w", err)
	}

	if err := authSvc.ResetPassword(ctx, slot, password); err != nil {
		return err
	}
	logger.Info("password updated successfully", "slot", slot)
	return nil
}

func runServer(cfg ServerConfig, logger *slog.Logger) error {
	rootCtx, stopSignals := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stopSignals()

	// 1. Open Pure-Go SQLite WAL Store (auto-runs embedded migrations)
	bootCtx, bootCancel := context.WithTimeout(rootCtx, 10*time.Second)
	store, err := storage.Open(bootCtx, cfg.DBPath)
	bootCancel()
	if err != nil {
		return fmt.Errorf("open sqlite store: %w", err)
	}
	defer func() {
		if cerr := store.Close(); cerr != nil {
			logger.Warn("sqlite close error", "err", cerr)
		}
	}()

	// Periodic non-blocking WAL checkpoint every 5 minutes.
	go func() {
		t := time.NewTicker(5 * time.Minute)
		defer t.Stop()
		for {
			select {
			case <-rootCtx.Done():
				return
			case <-t.C:
				cpCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				if err := store.CheckpointPassive(cpCtx); err != nil {
					logger.Warn("sqlite wal checkpoint warning", "err", err)
				}
				cancel()
			}
		}
	}()

	// 2. Initialize 2-Person Auth & Bootstrap fixed slots (1 & 2)
	authSvc := auth.NewService(store, auth.Config{
		Secret: cfg.AuthSecret,
	})
	if err := authSvc.BootstrapDefaultUsers(rootCtx, auth.BootstrapConfig{
		User1Username:    cfg.User1Username,
		User1DisplayName: cfg.User1DisplayName,
		User1Password:    cfg.User1Password,
		User2Username:    cfg.User2Username,
		User2DisplayName: cfg.User2DisplayName,
		User2Password:    cfg.User2Password,
	}); err != nil {
		return fmt.Errorf("bootstrap default users: %w", err)
	}

	// 3. Initialize Push Notifier (FCM HTTP v1 or graceful NoopNotifier)
	notifier, err := push.NewNotifier(store, cfg.FCMCredentialsFile, logger)
	if err != nil {
		return fmt.Errorf("init push notifier: %w", err)
	}

	// 4. Initialize In-App Auto-Updater (selfhosted default or github upstream)
	updaterSvc, err := updater.NewService(store, updater.Config{
		Mode:            cfg.UpdaterMode,
		StorageDir:      cfg.ReleasesDir,
		GitHubRepo:      cfg.GitHubRepo,
		GitHubToken:     cfg.GitHubToken,
		AdminToken:      cfg.ReleaseAdminToken,
		KeepPerPlatform: cfg.ReleaseKeepPerPlat,
	}, logger)
	if err != nil {
		return fmt.Errorf("init updater service: %w", err)
	}

	// 5. Start Embedded pion/turn/v4 Server
	turnSrv, err := turnserver.New(turnserver.Config{
		Enabled:           cfg.TURNEnabled,
		PublicIP:          cfg.TURNPublicIP,
		BindAddress:       cfg.TURNBindAddress,
		Realm:             cfg.TURNRealm,
		Secret:            cfg.TURNSecret,
		Port:              cfg.TURNPort,
		TCPEnabled:        cfg.TURNTCPEnabled,
		TLSPort:           cfg.TURNTLSPort,
		TLSCertFile:       cfg.TURNTLSCertFile,
		TLSKeyFile:        cfg.TURNTLSKeyFile,
		MinPort:           cfg.TURNMinPort,
		MaxPort:           cfg.TURNMaxPort,
		CredentialTTL:     cfg.TURNCredentialTTL,
		IncludeGoogleSTUN: cfg.TURNGoogleSTUN,
		Logger:            logger,
	})
	if err != nil {
		return fmt.Errorf("start embedded turn server: %w", err)
	}
	defer func() {
		if cerr := turnSrv.Close(); cerr != nil {
			logger.Warn("turn server close error", "err", cerr)
		}
	}()

	// 6. Initialize RTC Manager, Watch-Sync Engine, and 2-Person WebSocket Hub
	rtcMgr := rtc.NewManager(turnSrv)
	syncEng := syncengine.New()

	var hub *ws.Hub
	hub = ws.NewHub(ws.HubConfig{
		Auth:            &authVerifierAdapter{svc: authSvc},
		RTC:             rtcMgr,
		Sync:            syncEng,
		Logger:          logger,
		AllowedOrigins:  cfg.AllowedOrigins,
		SkipOriginCheck: len(cfg.AllowedOrigins) == 0,
		Hooks: ws.Hooks{
			GetUserProfiles: func(ctx context.Context, userID int) (ws.UserProfile, ws.UserProfile, error) {
				selfRec, err := store.GetUserByID(ctx, int64(userID))
				if err != nil {
					return ws.UserProfile{}, ws.UserProfile{}, err
				}
				partnerRec, err := store.GetPartnerByUserID(ctx, int64(userID))
				if err != nil {
					return ws.UserProfile{}, ws.UserProfile{}, err
				}
				return toWSProfile(selfRec.ToProfile(hub.IsUserOnline(int(selfRec.ID)))),
					toWSProfile(partnerRec.ToProfile(hub.IsUserOnline(int(partnerRec.ID)))),
					nil
			},
			GetWidgetSnapshot: func(ctx context.Context, userID int) (any, error) {
				partnerID := rtc.PartnerUserID(userID)
				return store.GetWidgetSnapshot(ctx, int64(userID), hub.IsUserOnline(partnerID), hub.IsUserInVoiceRoom(partnerID))
			},
			OnPresenceUpdate: func(ctx context.Context, userID int, preset, text string) error {
				if _, err := store.UpdateUserStatus(ctx, int64(userID), preset, text); err != nil {
					return err
				}
				partnerID := int64(rtc.PartnerUserID(userID))
				go func() {
					pCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					defer cancel()
					meta, _ := store.GetCoupleMeta(pCtx)
					locketID := ""
					if meta.LocketMediaID != nil {
						locketID = *meta.LocketMediaID
					}
					_ = notifier.SendWidgetSync(pCtx, partnerID, push.WidgetSyncPayload{
						StatusPreset:  preset,
						StatusText:    text,
						PinnedNote:    meta.PinnedNote,
						LocketMediaID: locketID,
						UpdatedAtMs:   time.Now().UnixMilli(),
					})
				}()
				return nil
			},
			OnUserOnlineChanged: func(ctx context.Context, userID int, _ bool) {
				_ = store.TouchUserLastSeen(ctx, int64(userID))
			},
			OnNudgeSend: func(ctx context.Context, senderID int, kind, message string) (int64, error) {
				nudge, err := store.CreateNudge(ctx, int64(senderID), kind, message)
				if err != nil {
					return 0, err
				}
				senderName := "Pasanganmu"
				if rec, err := store.GetUserByID(ctx, int64(senderID)); err == nil && rec.DisplayName != "" {
					senderName = rec.DisplayName
				}
				partnerID := int64(rtc.PartnerUserID(senderID))
				go func() {
					pCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					defer cancel()
					_ = notifier.SendNudge(pCtx, partnerID, push.NudgePushPayload{
						NudgeID:    nudge.ID,
						SenderName: senderName,
						Kind:       nudge.Kind,
						Message:    nudge.Message,
						SentAtMs:   nudge.CreatedAt,
					})
				}()
				return nudge.ID, nil
			},
			OnChatRead: func(ctx context.Context, userID int, channelID string, lastMessageID int64) {
				_ = store.MarkChannelRead(ctx, channelID, int64(userID), lastMessageID)
			},
			OnIncomingCall: func(ctx context.Context, partnerID int, call rtc.CallIncomingPayload) {
				go func() {
					pCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					defer cancel()
					_ = notifier.SendIncomingCall(pCtx, int64(partnerID), push.CallPushPayload{
						CallID:     call.CallID,
						CallerID:   int64(call.CallerID),
						CallerName: call.CallerName,
						CallMode:   call.CallMode,
						SentAtMs:   time.Now().UnixMilli(),
					})
				}()
			},
			OnCallCancel: func(ctx context.Context, partnerID int, callID string) {
				go func() {
					pCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					defer cancel()
					_ = notifier.SendCallCancel(pCtx, int64(partnerID), push.CallCancelPayload{
						CallID: callID,
						Reason: "canceled",
					})
				}()
			},
			OnCallLogCreate: func(ctx context.Context, callerID int, body string) (int64, any, error) {
				msg, err := store.CreateSystemMessage(ctx, "obrolan", int64(callerID), body)
				if err != nil {
					return 0, nil, err
				}
				return msg.ID, msg, nil
			},
			OnCallLogUpdate: func(ctx context.Context, messageID int64, body string) (any, error) {
				return store.UpdateSystemMessageBody(ctx, messageID, body)
			},
		},
	})

	// 7. Wire REST API + WebSocket Signaling onto one ServeMux
	apiServer := httpapi.NewServer(httpapi.Dependencies{
		Store:          store,
		Auth:           authSvc,
		Push:           notifier,
		Updater:        updaterSvc,
		MediaDir:       cfg.MediaDir,
		MaxUploadBytes: cfg.MaxUploadBytes,
		PublicBaseURL:  cfg.PublicBaseURL,
		Broadcaster:    hub,
		Presence:       hub,
		RTCConfig:      hub,
		Telemetry:      hub,
		Logger:         logger,
	})

	mux := http.NewServeMux()
	apiServer.RegisterRoutes(mux)
	mux.Handle("GET /ws", hub)

	httpSrv := &http.Server{
		Addr:              cfg.HTTPAddr,
		Handler:           apiServer.Handler(mux),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		logger.Info("ridhotasa single-binary server listening",
			"http_addr", cfg.HTTPAddr,
			"app_env", cfg.AppEnv,
			"db_path", cfg.DBPath,
			"push_mode", notifier.Mode(),
			"updater_mode", cfg.UpdaterMode,
			"turn_enabled", turnSrv.Enabled(),
			"turn_port", turnSrv.Port(),
		)
		if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case err := <-errCh:
		hub.Shutdown(context.Background())
		return err
	case <-rootCtx.Done():
		logger.Info("shutdown signal received", "cause", context.Cause(rootCtx))
	}

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	// Graceful order: WS shutdown frame -> HTTP drain -> TURN close (deferred) -> SQLite close (deferred).
	hub.Shutdown(shutdownCtx)
	if err := httpSrv.Shutdown(shutdownCtx); err != nil {
		logger.Warn("http graceful shutdown timeout", "err", err)
	}
	logger.Info("ridhotasa server stopped cleanly")
	return nil
}

type authVerifierAdapter struct {
	svc *auth.Service
}

func (a *authVerifierAdapter) VerifyAccessToken(token string) (*ws.AuthIdentity, error) {
	c, err := a.svc.VerifyAccessToken(token)
	if err != nil {
		return nil, err
	}
	return &ws.AuthIdentity{
		UserID:   int(c.UserID),
		DeviceID: c.DeviceID,
	}, nil
}

func (a *authVerifierAdapter) ConsumeWSTicket(ticket string) (*ws.AuthIdentity, error) {
	c, err := a.svc.ConsumeWSTicket(ticket)
	if err != nil {
		return nil, err
	}
	return &ws.AuthIdentity{
		UserID:   int(c.UserID),
		DeviceID: c.DeviceID,
	}, nil
}

func toWSProfile(p storage.UserProfile) ws.UserProfile {
	return ws.UserProfile{
		ID:              int(p.ID),
		Username:        p.Username,
		DisplayName:     p.DisplayName,
		Role:            p.Role,
		AvatarURL:       p.AvatarURL,
		StatusPreset:    p.StatusPreset,
		StatusText:      p.StatusText,
		IsOnline:        p.IsOnline,
		LastSeenAt:      p.LastSeenAt,
		MoodEmoji:       p.MoodEmoji,
		MoodLabel:       p.MoodLabel,
		MoodNote:        p.MoodNote,
		MoodUpdatedAt:   p.MoodUpdatedAt,
		StatusExpiresAt: p.StatusExpiresAt,
	}
}
