# ridhotasa — Product Specification

> **"Ruang teduh & manis buat berdua — ngobrol, nobar, sampai ketiduran."**

`ridhotasa` is a strictly private, self-hosted 2-person Discord-inspired companion app built exclusively for two fixed accounts (slot `1` and slot `2`). There is **zero public registration**, zero server-list clutter, zero Nitro paywalls, and zero tech jargon exposed to the non-tech partner.

Built from a single Go binary (`backend/`) and a single Flutter codebase (`app/`) targeting **Windows Desktop (`.exe`)** and **Android Mobile (`.apk`, portrait & landscape)**.

---

## 1. Product Philosophy & Non-Tech Partner Guardrails

1. **Private Sanctuary, Never a Gamer Platform**: No multi-server rails, no role permissions, no bot spam, no streaks or guilt mechanics, no virtual pets that "die".
2. **Warm, Cute & Expressive**: Crafted with original cute mascot companions (**Kopi & Mochi**), cozy Indonesian primary microcopy, gentle haptics, and tactile warmth—zero generic Material 3 purple or cold Discord blurple.
3. **Zero Jargon by Default**: Technical metrics (`ICE`, `TURN`, `bitrate`, `codec`, `jitter`) are 100% hidden behind a developer-only **Tech Inspector** unlock (`7x` tap on App Version or `Ctrl+Shift+D`). Normal users only see calm human messages (*"Koneksi lagi goyang, menyambung ulang..."*, *"Suara film dikecilin otomatis pas dia ngomong"*).
4. **1-Tap Everything**: Opening the app immediately shows partner presence and a single tap to join **Ruang Berdua**, launch **Nobar**, send a **"Kangen ♡"** nudge, snap a **Locket Photo**, or install an in-app update.
5. **Self-Healing & Sleep-Safe**: Permanent living-room voice channel that never kicks a solo participant on a Wi-Fi blip, silent auto-reconnect at 3 AM, Android Foreground Service persistence, and true `#000000` OLED Sleep Mode.

---

## 2. Core Features (Full MVP Scope)

### A. Strictly 2-Person Access & Zero-Friction Pairing
- Fixed 2 slots enforced at DB level (`users.id IN (1, 2)`): Slot 1 (`admin`, WebRTC impolite) & Slot 2 (`partner`, WebRTC polite).
- **1-Tap Pairing**: Admin generates a single-use 6-character code / QR payload (`POST /api/auth/pairing-code`); partner scans QR or enters 6 characters (`POST /api/auth/pair`) — never types a server URL or complex password.
- Long-lived rotating refresh tokens per device so the partner stays signed in seamlessly.
- **Android Survival Card**: Friendly 2-step first-launch helper (*"Biar call nggak putus pas tidur"*) deep-linking to Notifications & Battery Optimization exemption.

### B. Spaces & Custom Channels (CRUD)
- **Starter System Spaces** (cannot be deleted):
  - `# obrolan` — Daily chat with full-resolution photo/video/voice-note attachments, replies, emoji reactions, pinning, typing indicator, and read receipts.
  - `# watchlist` — Shared movie/anime/YouTube queue (`To Watch`, `Watching`, `Watched`, 1–5 star ratings, notes, and 1-tap **"Tonton Bareng"** launcher).
  - `# memori` — Dedicated photo & moment vault grouped by date so favorite memories never get buried in daily chat.
  - **Checklist Bareng** — Lightweight shared date-ideas & next-meetup checklist.
- **Custom Channels CRUD**: Create, rename, pick a cozy icon, and delete custom spaces (`chat`, `watchlist`, or `memories` kinds) via `POST/PATCH/DELETE /api/channels`.

### C. Ruang Berdua — Cozy Voice, Video & 1080p60 Screen Share
- **Permanent Living Room**: Drop-in/drop-out 2-person voice room (`room.join` / `room.leave`) plus active ringing (`call.ring` → FCM Doze wake-up → full-screen lockscreen incoming call UI).
- **Audio-First Comfort**: Joins with camera OFF by default; 1-tap Camera toggle, 1080p60 Screen Share (Windows desktop audio capture + Android MediaProjection), and **Whisper-Friendly** vs **Normal** voice presets.
- **Adaptive TURN Bitrate Protection**: Automatically detects `relay` ICE candidate pairs, caps screen-share bitrate to protect VPS bandwidth, and displays a friendly banner suggesting Watch-Sync Mode.
- **Mode Tidur (OLED Sleep-Call)**: Crossfades UI to true `#000000` OLED black with dimmed warm text, disables camera, switches mic to Whisper-Friendly preset, displays sleeping **Kopi & Mochi** + dim clock, and keeps audio alive silently overnight.

### D. Nobar (Watch-Together) Experience
- **Cinema Mode + Draggable PiP**: Edge-to-edge video (auto-triggered on Android landscape rotation or Desktop `F` key) with auto-hiding gesture HUD and magnetic 4-corner Draggable PiP **strictly above the bottom subtitle safe-zone**.
- **Dual Audio Mixer + Auto-Ducking**:
  - Independent sliders for **Suara Dia** (`0–150%`) and **Suara Tontonan** (`0–100%`).
  - **Auto-Ducking** (ON by default): smoothly dips movie/screen audio when partner speaks and restores gently after silence, with a subtle visual pulse.
  - 1-tap audio route pills (`Speaker`, `Bluetooth`, `Earpiece` on Android; device selector on Windows).
- **Watch-Sync Engine (Both YouTube & Local File)**:
  - **YouTube Watch-Sync** (`flutter_inappwebview`) & **Local File Watch-Sync** (`media_kit` with file duration/hash check) synchronized via server-authoritative clock offset (`sync.*` WS events). Solves DRM black screens and bandwidth limits.
- **Floating Quick Reactions**: 6 warm emojis (`😂 😭 ❤️ 😱 🔥 🍿`) + cute mascot reaction bursts floating gently at the screen edge without opening the keyboard.

### E. Android 4x2 Home Screen LDR + Locket Photo Widget
- Powered by `GET /api/ldr/widget-snapshot` and pushed in real time via WebSocket `widget.updated` + FCM `widget_sync`.
- Displays:
  1. **Locket-Style Photo**: Snap or pick a photo + cute caption (`POST /api/ldr/locket`) straight onto the partner's Android Home Screen!
  2. **Live Partner Status & Activity Pill** (`Online`, `Kerja`, `Nobar`, `Tidur 🌙`, or *"Di Ruang Berdua — Tap buat gabung"*).
  3. **Sticky Love Note** (1–2 lines pinned from the app).
  4. **1-Tap "Kangen ♡" Button** directly on the widget (rate-limited gentle chime & haptic).
  5. **LDR Day Counter & Next Meetup Countdown**.

### F. In-App Auto-Updater (Android `.apk` & Windows `.exe`)
- Default **Self-Hosted Go Server** (`GET /api/releases/latest`, `GET /api/releases/download/{id}`, `POST /api/releases/publish`) with optional GitHub Releases upstream mode.
- Friendly warm banner (*"Ada versi baru v1.x — Update Sekarang"*), human-written Indonesian release notes, determinate progress bar, SHA-256 verification, and 1-tap native install (Android `FileProvider` installer / Windows detached updater script).

### G. Hidden Developer Tech / WebRTC Inspector
- **100% invisible by default** (zero UI elements or telemetry polling).
- Unlocked via **7x tap on App Version** in Settings or **`Ctrl+Shift+D`** on Windows.
- Non-blocking monospace drawer/sheet showing live ICE candidate type (`host`/`srflx`/`relay`), TURN cap state, resolution/FPS/codec, RTT/jitter/packet loss, and server telemetry (`goroutines`, TURN allocations, WS RTT).

---

## 3. Navigation & Platform Surfaces

| Surface | Windows Desktop (`.exe`) | Android Portrait (`.apk`) | Android Landscape (`.apk`) |
|---|---|---|---|
| **Primary Nav** | Fixed `240px` warm left rail (Partner card, Channels + `+ Ruang Baru`, Ruang Berdua dock, Self bar) | 3-tab bottom bar (`Obrolan`, `Ruang`, `Bareng`) + top Partner Presence Pill | Full-bleed immersive Cinema Mode (auto-hiding HUD) |
| **Chat + Call** | Split stage: Video/Nobar left + optional collapsible `# obrolan` drawer right | Persistent Floating Call Pill above bottom nav when browsing chat/spaces | Slide-in quick chat peek overlay without stopping video |
| **Audio Mixer** | Anchored popover in call bar | 1-tap bottom sheet (`48dp+` slider tracks) | Non-blocking right side sheet |
| **Tech Inspector** | Right slide-over drawer (`340px`, `Ctrl+Shift+D`) | Modal bottom sheet (only when Dev Mode unlocked) | Compact right drawer (only when Dev Mode unlocked) |
