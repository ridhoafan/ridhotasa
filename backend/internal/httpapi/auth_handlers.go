package httpapi

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"ridhotasa/backend/internal/auth"
)

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"status":    "ok",
		"service":   "ridhotasa",
		"push_mode": s.push.Mode(),
		"ts":        time.Now().UnixMilli(),
	})
}

func (s *Server) handleAuthSlots(w http.ResponseWriter, r *http.Request) {
	slots, err := s.store.ListSlotCards(r.Context())
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"slots": slots})
}

func (s *Server) handleAuthLogin(w http.ResponseWriter, r *http.Request) {
	if !s.authLimiter.Allow("login:" + clientIP(r)) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "Terlalu banyak percobaan masuk, tunggu sebentar ya")
		return
	}
	var req auth.LoginInput
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	resp, err := s.auth.Login(r.Context(), req, s.isOnline)
	if err != nil {
		if errors.Is(err, auth.ErrInvalidCredentials) {
			writeError(w, http.StatusUnauthorized, "invalid_credentials", "Username atau kata sandi belum pas")
			return
		}
		writeError(w, http.StatusInternalServerError, "login_failed", "Gagal masuk")
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleAuthPair(w http.ResponseWriter, r *http.Request) {
	if !s.authLimiter.Allow("pair:" + clientIP(r)) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "Terlalu banyak percobaan kode, tunggu sebentar ya")
		return
	}
	var req auth.PairInput
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	resp, err := s.auth.Pair(r.Context(), req, s.isOnline)
	if err != nil {
		if errors.Is(err, auth.ErrInvalidPairingCode) {
			writeError(w, http.StatusUnauthorized, "invalid_pairing_code", "Kode pairing tidak valid atau sudah kedaluwarsa")
			return
		}
		writeError(w, http.StatusInternalServerError, "pair_failed", "Gagal pairing perangkat")
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleCreatePairingCode(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	serverURL := s.publicBaseURL
	if serverURL == "" {
		scheme := "http"
		if r.TLS != nil || strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https") {
			scheme = "https"
		}
		serverURL = scheme + "://" + r.Host
	}
	resp, err := s.auth.GeneratePairingCode(r.Context(), claims, serverURL)
	if err != nil {
		if errors.Is(err, auth.ErrAdminOnly) {
			writeError(w, http.StatusForbidden, "admin_only", "Hanya akun utama yang bisa membuat kode pairing")
			return
		}
		writeError(w, http.StatusInternalServerError, "pairing_code_failed", "Gagal membuat kode pairing")
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleAuthRefresh(w http.ResponseWriter, r *http.Request) {
	var req struct {
		RefreshToken string `json:"refresh_token"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	resp, err := s.auth.Refresh(r.Context(), req.RefreshToken, s.isOnline)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "invalid_refresh_token", "Sesi refresh sudah tidak berlaku, silakan masuk ulang")
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleAuthLogout(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	if err := s.auth.RevokeDevice(r.Context(), claims.UserID, claims.DeviceID); err != nil {
		writeStoreError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handleWSTicket(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	resp, err := s.auth.IssueWSTicket(claims)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "ws_ticket_failed", "Gagal membuat tiket koneksi")
		return
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleListDevices(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	devices, err := s.store.ListDevicesByUser(r.Context(), claims.UserID)
	if err != nil {
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"devices": devices})
}

func (s *Server) handleUpdateFCMToken(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	var req struct {
		FCMToken string `json:"fcm_token"`
	}
	if err := decodeJSON(w, r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Format permintaan tidak valid")
		return
	}
	if err := s.store.UpdateDeviceFCMToken(r.Context(), claims.UserID, claims.DeviceID, strings.TrimSpace(req.FCMToken)); err != nil {
		writeStoreError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handleDeleteDevice(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	deviceID := r.PathValue("id")
	if err := s.auth.RevokeDevice(r.Context(), claims.UserID, deviceID); err != nil {
		writeStoreError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
