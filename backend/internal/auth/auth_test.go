package auth_test

import (
	"context"
	"errors"
	"path/filepath"
	"testing"
	"time"

	"ridhotasa/backend/internal/auth"
	"ridhotasa/backend/internal/storage"
)

func newTestAuth(t *testing.T) (*auth.Service, *storage.Store) {
	t.Helper()
	ctx := context.Background()
	store, err := storage.Open(ctx, filepath.Join(t.TempDir(), "auth_test.db"))
	if err != nil {
		t.Fatalf("storage.Open: %v", err)
	}
	t.Cleanup(func() { _ = store.Close() })

	svc := auth.NewService(store, auth.Config{
		Secret:       "test-hmac-secret-0123456789",
		AccessTTL:    time.Hour,
		RefreshTTL:   24 * time.Hour,
		RefreshGrace: 5 * time.Second,
		WSTicketTTL:  10 * time.Second,
		PairingTTL:   5 * time.Minute,
	})
	if err := svc.BootstrapDefaultUsers(ctx, auth.BootstrapConfig{
		User1Username: "ridho", User1DisplayName: "Ridho", User1Password: "ridho-dev",
		User2Username: "tasa", User2DisplayName: "Tasa", User2Password: "tasa-dev",
	}); err != nil {
		t.Fatalf("BootstrapDefaultUsers: %v", err)
	}
	return svc, store
}

func TestLoginAndTwoFixedSlots(t *testing.T) {
	svc, _ := newTestAuth(t)
	ctx := context.Background()

	// Bad password fails.
	if _, err := svc.Login(ctx, auth.LoginInput{
		Username: "ridho", Password: "wrong", DeviceName: "PC", Platform: "windows",
	}, nil); !errors.Is(err, auth.ErrInvalidCredentials) {
		t.Fatalf("expected ErrInvalidCredentials, got %v", err)
	}

	// Unknown user fails.
	if _, err := svc.Login(ctx, auth.LoginInput{
		Username: "intruder", Password: "any", DeviceName: "PC", Platform: "windows",
	}, nil); !errors.Is(err, auth.ErrInvalidCredentials) {
		t.Fatalf("expected ErrInvalidCredentials for unknown user, got %v", err)
	}

	// Slot 1 login succeeds and returns partner slot 2.
	resp, err := svc.Login(ctx, auth.LoginInput{
		Username: "ridho", Password: "ridho-dev", DeviceName: "Win Laptop", Platform: "windows", AppVersion: "1.0.0",
	}, nil)
	if err != nil {
		t.Fatalf("Login slot 1: %v", err)
	}
	if resp.User.ID != 1 || resp.User.Role != "admin" || resp.Partner.ID != 2 || resp.Partner.Role != "partner" {
		t.Fatalf("unexpected user/partner pair: %+v / %+v", resp.User, resp.Partner)
	}

	claims, err := svc.VerifyAccessToken(resp.AccessToken)
	if err != nil {
		t.Fatalf("VerifyAccessToken: %v", err)
	}
	if claims.UserID != 1 || claims.DeviceID != resp.DeviceID {
		t.Fatalf("claims mismatch: %+v", claims)
	}
}

func TestPairingCode_SingleUseAndAdminOnly(t *testing.T) {
	svc, _ := newTestAuth(t)
	ctx := context.Background()

	adminResp, err := svc.Login(ctx, auth.LoginInput{
		Username: "ridho", Password: "ridho-dev", DeviceName: "Win", Platform: "windows",
	}, nil)
	if err != nil {
		t.Fatalf("admin login: %v", err)
	}
	adminClaims, _ := svc.VerifyAccessToken(adminResp.AccessToken)

	partnerResp, err := svc.Login(ctx, auth.LoginInput{
		Username: "tasa", Password: "tasa-dev", DeviceName: "Phone", Platform: "android",
	}, nil)
	if err != nil {
		t.Fatalf("partner login: %v", err)
	}
	partnerClaims, _ := svc.VerifyAccessToken(partnerResp.AccessToken)

	// Partner (slot 2) cannot generate pairing code.
	if _, err := svc.GeneratePairingCode(ctx, partnerClaims, "http://127.0.0.1:8080"); !errors.Is(err, auth.ErrAdminOnly) {
		t.Fatalf("expected ErrAdminOnly for partner, got %v", err)
	}

	// Admin (slot 1) generates 6-char pairing code.
	codeResp, err := svc.GeneratePairingCode(ctx, adminClaims, "http://127.0.0.1:8080")
	if err != nil {
		t.Fatalf("GeneratePairingCode: %v", err)
	}
	if len(codeResp.Code) != 6 || codeResp.QRPayload == "" {
		t.Fatalf("unexpected pairing code response: %+v", codeResp)
	}

	// First redeem succeeds and logs in partner (slot 2).
	paired, err := svc.Pair(ctx, auth.PairInput{
		Code: codeResp.Code, DeviceName: "Tasa Android", Platform: "android",
	}, nil)
	if err != nil {
		t.Fatalf("Pair: %v", err)
	}
	if paired.User.ID != 2 || paired.User.Role != "partner" {
		t.Fatalf("paired user = %+v, want slot 2 partner", paired.User)
	}

	// Second redeem must fail (single-use).
	if _, err := svc.Pair(ctx, auth.PairInput{
		Code: codeResp.Code, DeviceName: "Replay", Platform: "android",
	}, nil); !errors.Is(err, auth.ErrInvalidPairingCode) {
		t.Fatalf("expected ErrInvalidPairingCode on replay, got %v", err)
	}
}

func TestRefreshRotationGraceAndRevocation(t *testing.T) {
	svc, _ := newTestAuth(t)
	ctx := context.Background()

	login, err := svc.Login(ctx, auth.LoginInput{
		Username: "tasa", Password: "tasa-dev", DeviceName: "Android", Platform: "android",
	}, nil)
	if err != nil {
		t.Fatalf("Login: %v", err)
	}

	// First refresh rotates token.
	rot1, err := svc.Refresh(ctx, login.RefreshToken, nil)
	if err != nil {
		t.Fatalf("Refresh #1: %v", err)
	}
	if rot1.RefreshToken == login.RefreshToken {
		t.Fatalf("expected rotated refresh token")
	}

	// Previous token still works within 30s grace window (flaky mobile retry).
	rotGrace, err := svc.Refresh(ctx, login.RefreshToken, nil)
	if err != nil {
		t.Fatalf("Refresh within grace window failed: %v", err)
	}

	// Revoking the device immediately invalidates access token AND refresh token.
	if err := svc.RevokeDevice(ctx, 2, login.DeviceID); err != nil {
		t.Fatalf("RevokeDevice: %v", err)
	}
	if _, err := svc.VerifyAccessToken(rotGrace.AccessToken); !errors.Is(err, auth.ErrRevokedToken) {
		t.Fatalf("expected ErrRevokedToken after revoke, got %v", err)
	}
	if _, err := svc.Refresh(ctx, rotGrace.RefreshToken, nil); !errors.Is(err, auth.ErrRevokedToken) {
		t.Fatalf("expected ErrRevokedToken on refresh after revoke, got %v", err)
	}
}

func TestWSTicket_SingleUseAndResetPassword(t *testing.T) {
	svc, _ := newTestAuth(t)
	ctx := context.Background()

	login, err := svc.Login(ctx, auth.LoginInput{
		Username: "ridho", Password: "ridho-dev", DeviceName: "Win", Platform: "windows",
	}, nil)
	if err != nil {
		t.Fatalf("Login: %v", err)
	}
	claims, _ := svc.VerifyAccessToken(login.AccessToken)

	ticketResp, err := svc.IssueWSTicket(claims)
	if err != nil {
		t.Fatalf("IssueWSTicket: %v", err)
	}
	consumed, err := svc.ConsumeWSTicket(ticketResp.Ticket)
	if err != nil || consumed.UserID != 1 {
		t.Fatalf("ConsumeWSTicket #1: %v, claims=%+v", err, consumed)
	}
	// Replay must fail.
	if _, err := svc.ConsumeWSTicket(ticketResp.Ticket); err == nil {
		t.Fatalf("expected error on WS ticket replay")
	}

	// ResetPassword rejects invalid slot 3 and updates slot 2.
	if err := svc.ResetPassword(ctx, 3, "newpass"); err == nil {
		t.Fatalf("expected error resetting slot 3")
	}
	if err := svc.ResetPassword(ctx, 2, "tasa-new-pass"); err != nil {
		t.Fatalf("ResetPassword slot 2: %v", err)
	}
	if _, err := svc.Login(ctx, auth.LoginInput{
		Username: "tasa", Password: "tasa-new-pass", DeviceName: "Phone", Platform: "android",
	}, nil); err != nil {
		t.Fatalf("login with reset password failed: %v", err)
	}
}
