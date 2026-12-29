package httpapi_test

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"

	"ridhotasa/backend/internal/auth"
	"ridhotasa/backend/internal/httpapi"
	"ridhotasa/backend/internal/push"
	"ridhotasa/backend/internal/rtc"
	"ridhotasa/backend/internal/storage"
	"ridhotasa/backend/internal/updater"
)

type testEnv struct {
	handler  http.Handler
	store    *storage.Store
	authSvc  *auth.Service
	notifier *push.NoopNotifier
}

func newTestEnv(t *testing.T) *testEnv {
	t.Helper()
	ctx := context.Background()
	tmp := t.TempDir()

	store, err := storage.Open(ctx, filepath.Join(tmp, "api.db"))
	if err != nil {
		t.Fatalf("storage.Open: %v", err)
	}
	t.Cleanup(func() { _ = store.Close() })

	authSvc := auth.NewService(store, auth.Config{Secret: "httpapi-test-secret"})
	if err := authSvc.BootstrapDefaultUsers(ctx, auth.BootstrapConfig{
		User1Username: "ridho", User1DisplayName: "Ridho", User1Password: "ridho-dev",
		User2Username: "tasa", User2DisplayName: "Tasa", User2Password: "tasa-dev",
	}); err != nil {
		t.Fatalf("BootstrapDefaultUsers: %v", err)
	}

	notifier := push.NewNoopNotifier(nil)
	updSvc, err := updater.NewService(store, updater.Config{
		Mode:       "selfhosted",
		StorageDir: filepath.Join(tmp, "releases"),
		AdminToken: "ci-admin-token-xyz",
	}, nil)
	if err != nil {
		t.Fatalf("updater.NewService: %v", err)
	}

	rtcMgr := rtc.NewManager(nil)
	t.Cleanup(rtcMgr.Close)

	api := httpapi.NewServer(httpapi.Dependencies{
		Store:    store,
		Auth:     authSvc,
		Push:     notifier,
		Updater:  updSvc,
		MediaDir: filepath.Join(tmp, "media"),
		RTCConfig: rtcConfigAdapter{mgr: rtcMgr},
		Telemetry: telemetryAdapter{mgr: rtcMgr},
	})
	mux := http.NewServeMux()
	api.RegisterRoutes(mux)

	return &testEnv{handler: api.Handler(mux), store: store, authSvc: authSvc, notifier: notifier}
}

type rtcConfigAdapter struct{ mgr *rtc.Manager }

func (a rtcConfigAdapter) GetICEConfig(userID int) any { return a.mgr.GetICEConfig(userID) }

type telemetryAdapter struct{ mgr *rtc.Manager }

func (a telemetryAdapter) GetTelemetrySnapshot() any { return a.mgr.TelemetrySnapshot(12, 2) }

func (e *testEnv) doJSON(t *testing.T, method, path, bearer string, body any) *httptest.ResponseRecorder {
	t.Helper()
	var rdr io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			t.Fatalf("marshal body: %v", err)
		}
		rdr = bytes.NewReader(b)
	}
	req := httptest.NewRequest(method, "http://test.local"+path, rdr)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	e.handler.ServeHTTP(rec, req)
	return rec
}

func TestHTTPAPI_ZeroPublicRegistrationAndAuthFlow(t *testing.T) {
	env := newTestEnv(t)

	// Zero public registration endpoint exists.
	regResp := env.doJSON(t, http.MethodPost, "/api/auth/register", "", map[string]string{"username": "stranger"})
	if regResp.Code != http.StatusNotFound {
		t.Fatalf("expected 404 for /api/auth/register, got %d", regResp.Code)
	}

	// Health & public slots.
	hResp := env.doJSON(t, http.MethodGet, "/api/health", "", nil)
	if hResp.Code != http.StatusOK {
		t.Fatalf("health status = %d, want 200", hResp.Code)
	}

	// Login slot 1 (admin).
	loginResp := env.doJSON(t, http.MethodPost, "/api/auth/login", "", map[string]string{
		"username": "ridho", "password": "ridho-dev", "device_name": "Win", "platform": "windows",
	})
	if loginResp.Code != http.StatusOK {
		t.Fatalf("login status = %d", loginResp.Code)
	}
	var adminAuth storage.AuthLoginResponse
	if err := json.NewDecoder(loginResp.Body).Decode(&adminAuth); err != nil {
		t.Fatalf("decode login: %v", err)
	}
	if adminAuth.User.ID != 1 || adminAuth.Partner.ID != 2 {
		t.Fatalf("unexpected login users: %+v", adminAuth)
	}

	// Generate pairing code & pair partner (slot 2).
	codeResp := env.doJSON(t, http.MethodPost, "/api/auth/pairing-code", adminAuth.AccessToken, nil)
	if codeResp.Code != http.StatusOK {
		t.Fatalf("pairing-code status = %d", codeResp.Code)
	}
	var codeBody struct {
		Code string `json:"code"`
	}
	_ = json.NewDecoder(codeResp.Body).Decode(&codeBody)

	pairResp := env.doJSON(t, http.MethodPost, "/api/auth/pair", "", map[string]string{
		"code": codeBody.Code, "device_name": "Tasa Phone", "platform": "android",
	})
	if pairResp.Code != http.StatusOK {
		t.Fatalf("pair status = %d", pairResp.Code)
	}
	var partnerAuth storage.AuthLoginResponse
	_ = json.NewDecoder(pairResp.Body).Decode(&partnerAuth)
	if partnerAuth.User.ID != 2 {
		t.Fatalf("paired user = %d, want 2", partnerAuth.User.ID)
	}
}

func TestHTTPAPI_CustomChannelsProtectionAndLocketWidgetAndNoopPush(t *testing.T) {
	env := newTestEnv(t)

	loginResp := env.doJSON(t, http.MethodPost, "/api/auth/login", "", map[string]string{
		"username": "ridho", "password": "ridho-dev", "device_name": "Win", "platform": "windows",
	})
	var adminAuth storage.AuthLoginResponse
	_ = json.NewDecoder(loginResp.Body).Decode(&adminAuth)

	// Deleting system channel 'obrolan' must be rejected.
	delSys := env.doJSON(t, http.MethodDelete, "/api/channels/obrolan", adminAuth.AccessToken, nil)
	if delSys.Code != http.StatusForbidden && delSys.Code != http.StatusBadRequest {
		t.Fatalf("expected 403/400 deleting system channel, got %d", delSys.Code)
	}

	// Create & delete custom channel.
	cr := env.doJSON(t, http.MethodPost, "/api/channels", adminAuth.AccessToken, map[string]string{
		"name": "resep-masak", "kind": "chat", "icon": "ramen",
	})
	var ch storage.Channel
	_ = json.NewDecoder(cr.Body).Decode(&ch)
	if cr.Code != http.StatusCreated || ch.IsSystem {
		t.Fatalf("create custom channel failed: status=%d ch=%+v", cr.Code, ch)
	}

	delCustom := env.doJSON(t, http.MethodDelete, "/api/channels/"+ch.ID, adminAuth.AccessToken, nil)
	if delCustom.Code != http.StatusNoContent {
		t.Fatalf("delete custom channel status = %d, want 204", delCustom.Code)
	}

	// Send nudge -> recorded by NoopNotifier.
	nudgeResp := env.doJSON(t, http.MethodPost, "/api/ldr/nudge", adminAuth.AccessToken, map[string]string{
		"kind": "kangen", "message": "Kangen banget nih!",
	})
	if nudgeResp.Code != http.StatusOK {
		t.Fatalf("nudge status = %d", nudgeResp.Code)
	}

	// Wait briefly for async push goroutine to record in NoopNotifier.
	deadline := time.Now().Add(time.Second)
	for time.Now().Before(deadline) {
		if len(env.notifier.Recorded()) > 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	recs := env.notifier.Recorded()
	if len(recs) == 0 || recs[0].Type != "nudge" || recs[0].TargetUserID != 2 {
		t.Fatalf("expected NoopNotifier to record nudge for user 2, got %+v", recs)
	}
}

func TestHTTPAPI_AutoUpdaterPublishLatestDownloadAndRangeSHA256(t *testing.T) {
	env := newTestEnv(t)

	// Login partner (slot 2) to verify partner CANNOT publish releases.
	pLogin := env.doJSON(t, http.MethodPost, "/api/auth/login", "", map[string]string{
		"username": "tasa", "password": "tasa-dev", "device_name": "Phone", "platform": "android",
	})
	var partnerAuth storage.AuthLoginResponse
	_ = json.NewDecoder(pLogin.Body).Decode(&partnerAuth)

	// Prepare multipart APK payload.
	payload := bytes.Repeat([]byte("RIDHOTASA_APK_BYTES_"), 512)
	sum := sha256.Sum256(payload)
	wantSHA := hex.EncodeToString(sum[:])

	makePublishReq := func(authHeaderKey, authHeaderVal string) *httptest.ResponseRecorder {
		var buf bytes.Buffer
		mw := multipart.NewWriter(&buf)
		_ = mw.WriteField("platform", "android")
		_ = mw.WriteField("version", "1.1.0")
		_ = mw.WriteField("version_code", "2")
		_ = mw.WriteField("release_notes", "Locket widget + Nobar sync!")
		fw, _ := mw.CreateFormFile("file", "ridhotasa-1.1.0.apk")
		_, _ = fw.Write(payload)
		_ = mw.Close()

		req := httptest.NewRequest(http.MethodPost, "http://test.local/api/releases/publish", &buf)
		req.Header.Set("Content-Type", mw.FormDataContentType())
		req.Header.Set(authHeaderKey, authHeaderVal)
		rec := httptest.NewRecorder()
		env.handler.ServeHTTP(rec, req)
		return rec
	}

	// Partner bearer rejected with 401.
	unauth := makePublishReq("Authorization", "Bearer "+partnerAuth.AccessToken)
	if unauth.Code != http.StatusUnauthorized {
		t.Fatalf("partner publish status = %d, want 401", unauth.Code)
	}

	// X-Admin-Token succeeds.
	pub := makePublishReq("X-Admin-Token", "ci-admin-token-xyz")
	if pub.Code != http.StatusCreated {
		t.Fatalf("admin token publish status = %d, want 201", pub.Code)
	}
	var pubBody storage.ReleaseLatestResponse
	_ = json.NewDecoder(pub.Body).Decode(&pubBody)
	if pubBody.SHA256 != wantSHA || pubBody.VersionCode != 2 {
		t.Fatalf("publish metadata mismatch: %+v", pubBody)
	}

	// Latest check for current_code=1 -> update_available=true.
	lat := env.doJSON(t, http.MethodGet, "/api/releases/latest?platform=android&current_code=1", partnerAuth.AccessToken, nil)
	var latest storage.ReleaseLatestResponse
	_ = json.NewDecoder(lat.Body).Decode(&latest)
	if !latest.UpdateAvailable || latest.SHA256 != wantSHA {
		t.Fatalf("latest mismatch: %+v", latest)
	}

	// Download full artifact & verify X-Checksum-SHA256 + body digest.
	dl := env.doJSON(t, http.MethodGet, latest.DownloadURL, partnerAuth.AccessToken, nil)
	gotBytes := dl.Body.Bytes()
	gotSum := sha256.Sum256(gotBytes)
	if dl.Header().Get("X-Checksum-SHA256") != wantSHA || hex.EncodeToString(gotSum[:]) != wantSHA {
		t.Fatalf("download checksum mismatch: header=%q body=%q want=%q", dl.Header().Get("X-Checksum-SHA256"), hex.EncodeToString(gotSum[:]), wantSHA)
	}

	// Download with HTTP Range header -> 206 Partial Content.
	rangeReq := httptest.NewRequest(http.MethodGet, "http://test.local"+latest.DownloadURL, nil)
	rangeReq.Header.Set("Authorization", "Bearer "+partnerAuth.AccessToken)
	rangeReq.Header.Set("Range", "bytes=0-19")
	rangeResp := httptest.NewRecorder()
	env.handler.ServeHTTP(rangeResp, rangeReq)
	if rangeResp.Code != http.StatusPartialContent || rangeResp.Body.String() != "RIDHOTASA_APK_BYTES_" {
		t.Fatalf("range download failed: status=%d part=%q", rangeResp.Code, rangeResp.Body.String())
	}
}

func TestHTTPAPI_V110_MemoryAlbumsLocketHistoryAndProfileUpdate(t *testing.T) {
	env := newTestEnv(t)

	loginResp := env.doJSON(t, http.MethodPost, "/api/auth/login", "", map[string]string{
		"username": "ridho", "password": "ridho-dev", "device_name": "Win", "platform": "windows",
	})
	var adminAuth storage.AuthLoginResponse
	_ = json.NewDecoder(loginResp.Body).Decode(&adminAuth)

	// 1. Memory Albums CRUD + /api/memories + /api/messages/{id}/album
	albRes := env.doJSON(t, http.MethodPost, "/api/memories/albums", adminAuth.AccessToken, map[string]string{
		"title": "Date Night",
	})
	if albRes.Code != http.StatusCreated {
		t.Fatalf("POST /api/memories/albums status=%d body=%s", albRes.Code, albRes.Body.String())
	}
	var album storage.MemoryAlbum
	_ = json.NewDecoder(albRes.Body).Decode(&album)

	msgRes := env.doJSON(t, http.MethodPost, "/api/channels/memori/messages", adminAuth.AccessToken, map[string]any{
		"kind": "moment", "body": "Momen manis", "album_id": album.ID,
	})
	if msgRes.Code != http.StatusCreated {
		t.Fatalf("POST memori message status=%d body=%s", msgRes.Code, msgRes.Body.String())
	}
	var msg storage.Message
	_ = json.NewDecoder(msgRes.Body).Decode(&msg)
	if msg.AlbumID == nil || *msg.AlbumID != album.ID {
		t.Fatalf("expected album_id=%d on created memory message, got %+v", album.ID, msg.AlbumID)
	}

	memList := env.doJSON(t, http.MethodGet, "/api/memories?sort=oldest&limit=10", adminAuth.AccessToken, nil)
	if memList.Code != http.StatusOK {
		t.Fatalf("GET /api/memories status=%d", memList.Code)
	}

	// Remove from album via PATCH /api/messages/{id}/album
	unassign := env.doJSON(t, http.MethodPatch, "/api/messages/"+itoa64(msg.ID)+"/album", adminAuth.AccessToken, map[string]any{
		"album_id": nil,
	})
	if unassign.Code != http.StatusOK {
		t.Fatalf("PATCH /api/messages/{id}/album status=%d body=%s", unassign.Code, unassign.Body.String())
	}

	// Rename & delete album
	ren := env.doJSON(t, http.MethodPatch, "/api/memories/albums/"+itoa64(album.ID), adminAuth.AccessToken, map[string]string{
		"title": "Bandung Trip",
	})
	if ren.Code != http.StatusOK {
		t.Fatalf("PATCH /api/memories/albums/{id} status=%d", ren.Code)
	}
	del := env.doJSON(t, http.MethodDelete, "/api/memories/albums/"+itoa64(album.ID), adminAuth.AccessToken, nil)
	if del.Code != http.StatusNoContent {
		t.Fatalf("DELETE /api/memories/albums/{id} status=%d", del.Code)
	}

	// 2. Locket photo + GET /api/ldr/locket/history
	_ = env.store.CreateMedia(context.Background(), storage.MediaRecord{
		ID: "med_locket_v110", UploaderID: 1, StoragePath: "media/locket.jpg",
		OriginalName: "locket.jpg", MimeType: "image/jpeg", SizeBytes: 2048, SHA256: "abc",
	})
	locketRes := env.doJSON(t, http.MethodPost, "/api/ldr/locket", adminAuth.AccessToken, map[string]string{
		"media_id": "med_locket_v110", "caption": "Kopi sore",
	})
	if locketRes.Code != http.StatusOK {
		t.Fatalf("POST /api/ldr/locket status=%d body=%s", locketRes.Code, locketRes.Body.String())
	}
	histRes := env.doJSON(t, http.MethodGet, "/api/ldr/locket/history?limit=10", adminAuth.AccessToken, nil)
	if histRes.Code != http.StatusOK {
		t.Fatalf("GET /api/ldr/locket/history status=%d", histRes.Code)
	}
	var histBody struct {
		Items []storage.LocketHistoryItem `json:"items"`
	}
	_ = json.NewDecoder(histRes.Body).Decode(&histBody)
	if len(histBody.Items) != 1 || histBody.Items[0].MediaID != "med_locket_v110" {
		t.Fatalf("unexpected locket history: %+v", histBody.Items)
	}

	// 3. PATCH /api/me/profile updates display_name & triggers widget_sync push
	profRes := env.doJSON(t, http.MethodPatch, "/api/me/profile", adminAuth.AccessToken, map[string]string{
		"display_name": "Ridho Ganteng",
	})
	if profRes.Code != http.StatusOK {
		t.Fatalf("PATCH /api/me/profile status=%d body=%s", profRes.Code, profRes.Body.String())
	}
}

func itoa64(v int64) string {
	return json.Number(bytes.TrimSpace(mustMarshal(v))).String()
}

func mustMarshal(v any) []byte {
	b, _ := json.Marshal(v)
	return b
}
