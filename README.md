# ridhotasa

Private, super-lightweight 2-person Discord-inspired LDR app built strictly for two people (zero public registration, zero strangers).

## Stack (2 Languages Only)
- **Backend (`backend/`)**: Single-binary Go (`go1.27`), `coder/websocket` signaling + Watch-Sync engine, embedded `pion/turn/v4` STUN/TURN relay, Pure-Go SQLite WAL (`modernc.org/sqlite`, zero CGO), direct FCM HTTP v1 wake-up (`NoopNotifier` fallback in local dev), and In-App Auto-Updater API.
- **Client (`app/`)**: Single-codebase Flutter (`3.29.1` / Dart `3.7.0`) targeting **Android (`.apk`)** and **Windows Desktop (`.exe`)** with identical `flutter_webrtc` (`libwebrtc`) stack, Dual Audio Mixer + Auto-Ducking, Watch-Sync (YouTube + Local File), Android Foreground Service sleep-call, 4x2 Home Screen LDR + Locket Photo Widget, and In-App Auto-Updater.
- **Golden Contracts (`contracts/`)**: Shared OpenAPI (`contracts/openapi.yaml`), WebSocket signaling spec (`contracts/ws-signaling.md`), and Golden JSON Fixtures (`contracts/examples/*.json`) tested by both Go and Flutter.

## Quick Local Dev

### 1. Run Backend
```powershell
cd backend
go run ./cmd/server
```
Defaults in `APP_ENV=dev`:
- HTTP & WebSocket: `http://127.0.0.1:8080`
- Embedded STUN/TURN: `127.0.0.1:3478`
- Pure-Go SQLite WAL: `./data/ridhotasa.db`
- Dev accounts auto-seeded if DB empty (`USER1_USERNAME=ridho`, `USER1_PASSWORD=ridho-dev`, `USER2_USERNAME=tasa`, `USER2_PASSWORD=tasa-dev`)
- FCM gracefully runs in `NoopNotifier` mode when `FCM_CREDENTIALS_FILE` is not set.

### 2. Run Tests
```powershell
cd backend; go test -race -v ./...
cd app; flutter analyze; flutter test
```
