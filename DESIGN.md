# ridhotasa — Design System & Craft Specification

> **Aesthetic Direction**: *"Warm Lamp-Lit Sanctuary with Cute Companions"* — Cozy Indonesian twilight warmth meets handcrafted original characters (**Kopi & Mochi**). Zero AI slop, zero default Material 3 purple, zero cold Discord blurple, zero nested card bloat.

---

## 1. Anti-AI-Slop Principles

1. **Warm Stone & Lamp-Light Palette**: Every neutral carries a subtle roasted-espresso or warm-linen undertone—never sterile `#FFFFFF`, cold `#0F172A` slate, or `#313338` Discord gray.
2. **Flat Tonal Layering + 1px Hairlines**: Depth is communicated via tonal steps (`bgCanvas` → `bgRail` → `bgSurface`) and crisp `1px` `borderHairline` dividers, not heavy Material drop shadows.
3. **Zero Nested Cards**: Chat messages flow directly on `bgCanvas` with compact consecutive grouping (<5 min same sender). Watchlist, checklist, and memory rows use clean dividers or soft tinted bands—never cards inside cards.
4. **Original Handcrafted Cute Characters (`app/lib/ui/mascots/`)**: Every empty state, login screen, presence mood, Sleep Mode, Locket frame, and Update sheet features bespoke vector `CustomPainter` illustrations of **Kopi** (caramel-espresso bear-cat) and **Mochi** (vanilla-cream bunny-cat) styled directly from our `ThemeExtension` palette.
5. **Strict Token Discipline**: **Zero hardcoded hex colors** or magic spacing constants inside `app/lib/ui/`. Every widget reads exclusively from `context.colors`, `context.space`, `context.radii`, and `context.text`.

---

## 2. Theme Modes & Exact Color Tokens (`AppColorsExtension`)

Implemented in `app/lib/theme/app_colors.dart` via `ThemeExtension<AppColorsExtension>` with full `lerp` interpolation so entering **Mode Tidur (Lampu Mati)** crossfades gently without jarring flashes.

| Token | **Senja** *(Cozy Dark — Default)* | **Lampu Mati** *(OLED Sleep-Call)* | **Pagi** *(Warm Morning Light)* | Contrast / Purpose |
|---|---|---|---|---|
| `bgCanvas` | `#141210` | `#000000` | `#F8F4EE` | Root window, chat stream, Cinema stage |
| `bgRail` | `#1A1715` | `#080706` | `#F1EBE2` | Desktop left rail, Android bottom nav |
| `bgSurface` | `#221E1B` | `#110E0C` | `#FFFDF9` | Composer, sheets, modals, PiP border |
| `bgSurfaceHover` | `#2B2622` | `#191512` | `#EBE3D7` | Hover, pressed, chip surface |
| `borderHairline` | `#332D28` | `#1E1A17` | `#E3DBD0` | 1px dividers & subtle outlines |
| `textPrimary` | `#F4EFEA` | `#A59A90` | `#241E1A` | Body copy & headings (>= 4.5:1 AA; ~14:1 in Senja) |
| `textSecondary` | `#B8AEA5` | `#857B72` | `#5E544D` | Timestamps, secondary captions (>= 4.5:1 AA) |
| `textMuted` | `#948A81` | `#5A524B` | `#786D65` | Input hints, offline meta |
| `accentPrimary` | `#E59866` | `#B07249` | `#B05422` | Warm apricot lamp-light: primary CTA, voice ring, active sliders |
| `accentOnPrimary` | `#1A120D` | `#0D0906` | `#FFFDF9` | High-contrast label/icon on `accentPrimary` (>= 7:1) |
| `accentSoft` | `#3A281E` | `#211610` | `#F4E2D4` | Active channel pill, subtle highlight fill |
| `accentPartner` | `#E08B84` | `#995D58` | `#BD5D55` | Soft terracotta rose: partner speaking ring, Kangen heart, Mochi blush |
| `statusOnline` | `#7FB069` | `#679255` | `#4E803B` | Calm sage green presence & connected WebRTC |
| `statusSleep` | `#9FA8DA` | `#666D91` | `#5B65A3` | Moonlight periwinkle ("Tidur 🌙") |
| `statusWarn` | `#E8B86D` | `#A6824A` | `#B0781E` | Honey amber notice (TURN cap / reconnecting) |
| `statusDanger` | `#E07070` | `#BC6363` | `#BF4242` | Muted coral crimson (Hangup / destructive confirm) |
| `videoScrim` | `#D9141210` | `#E6000000` | `#D9141210` | Semi-opaque Cinema HUD scrim (replaces blur!) |
| `mascotKopiFur` | `#C88D5E` | `#7A5539` | `#B57848` | Kopi warm caramel coat |
| `mascotMochiFur` | `#F4EAE0` | `#8C847C` | `#FFF7EE` | Mochi soft vanilla-cream coat |
| `mascotBlush` | `#E6918A` | `#8C5651` | `#E0837B` | Rosy cheeks for both mascots |
| `mascotInk` | `#2E231D` | `#1C1612` | `#2E231D` | Soft espresso linework & expressive eyes |

> **Accessibility Check (D1)**: All primary and secondary text tokens maintain >= 4.5:1 WCAG AA contrast against their respective canvas/surface backgrounds across **Senja**, **Lampu Mati** (where `#A59A90` on `#000000` yields 7.5:1 while keeping low bedroom glare!), and **Pagi**.

---

## 3. Typography System (`AppTypographyExtension`)

- **Display / Warm Editorial (`display`)**: Warm humanist serif styling (`Georgia` / `Fraunces` when bundled) used *sparingly* for the `ridhotasa` wordmark, welcome greeting, Sleep Mode clock, incoming call partner name, and `# memori` date banners.
- **UI & Chat Body (`body` / `label`)**: Crisp geometric-humanist sans (`Plus Jakarta Sans` / system UI sans fallback) optimized for Indonesian readability across Windows & Android DPI.
  - `displayLg`: `28sp`, w600, `-0.4` tracking
  - `titleLg`: `20sp`, w600, `-0.2` tracking
  - `titleMd`: `16sp`, w600
  - `bodyMd`: `14.5sp`, w400, height `1.45` (chat messages)
  - `bodySm`: `13sp`, w400, height `1.4`
  - `labelSm`: `12sp`, w600, `+0.2` tracking
  - `overline`: `11sp`, w600, `+0.8` tracking
- **Telemetry & Timers (`mono`)**: Monospace (`JetBrains Mono` / `Consolas` / `monospace`) with `FontFeature.tabularFigures()` for call timers (`01:42:08`), download progress, and the hidden Tech/WebRTC Inspector.

---

## 4. Spacing, Radii & Touch Targets (`AppSpacingExtension`)

- **Spacing Scale**: `xxs=4`, `xs=8`, `sm=12`, `md=16`, `lg=24`, `xl=32`, `xxl=48`.
- **Border Radii**: `sm=8` (buttons, badges), `md=12` (inputs, PiP frame, message bubbles), `lg=18` (sheets, dialogs, widget), `pill=999` (status pills, call controls).
- **Touch Target Floor**: Every interactive control on Android (tabs, icon buttons, mixer sliders, reaction chips, call actions) enforces `minWidth >= 48dp` and `minHeight >= 48dp` (64dp for incoming call accept/decline).
- **Desktop Reading Comfort**: Chat stream enforces a comfortable max content width (`880dp`) inside wide windows while letting Cinema/Video scale edge-to-edge.

---

## 5. Original Cute Mascot System (`app/lib/ui/mascots/`)

All mascots are pure Flutter `CustomPainter` vector illustrations (zero external PNG bloat, razor-sharp at 1x–4x DPI, theme-reactive, wrapped in `RepaintBoundary`):

| Widget | Visual Character Scene | Where Used |
|---|---|---|
| `MochiKopiPair` | Kopi (caramel bear-cat with tiny amber scarf) & Mochi (cream bunny-cat with tiny sprout/heart) sitting snugly side-by-side with a softly pulsing heart between them | Login/Welcome, Pairing, Ruang Berdua idle hero |
| `MascotAvatarBadge` | Individual Kopi or Mochi portrait with live mood accessories (`online` sparkle, `busy` mini coffee mug, `nobar` striped popcorn cup, `sleep` crescent moon + closed happy eyes, `offline` cozy blanket) | Partner Presence Card, Chat Header, Status Picker, Widget preview |
| `SleepingMascotsScene` | Dimmed OLED-friendly Kopi & Mochi curled up sleeping side-by-side under a soft crescent moon with gentle floating `zZz` | **Mode Tidur (Sleep-Call)** screen |
| `CuteEmptyIllustration` | 5 bespoke empty-state scenes: `chat` (paper airplane note), `watchlist` (popcorn & clapper), `memories` (warm Polaroid camera), `checklist` (star notebook), `locket` (cute Polaroid frame) | Empty states across all spaces & custom channels |
| `CuteGiftMascot` | Mochi happily holding a warm ribboned amber package | In-App Auto-Updater banner & update bottom sheet |
| `FloatingReactionOverlay` | Spring-physics floating emojis (`😂 😭 ❤️ 😱 🔥 🍿`) + mini terracotta hearts & sparkles | Nobar Cinema Mode & `"Kangen ♡"` nudge feedback |

---

## 6. Adaptive Layout Breakpoints & Safe Zones

| Breakpoint | Mode | Navigation & Stage Layout |
|---|---|---|
| `< 720dp` | **Mobile Portrait** | Top Partner Pill + 3-Tab Bottom Nav (`Obrolan`, `Ruang`, `Bareng`) + Floating Call Pill docked cleanly above nav |
| `720–1023dp` | **Mobile Landscape / Compact** | Automatic **Cinema Mode** during Video/Nobar/Screen-Share: edge-to-edge video, tap-to-toggle auto-hiding HUD, right side-sheet for Dual Audio Mixer & Quick Chat |
| `>= 1024dp` | **Windows Desktop Split** | Left Rail (`248dp`, collapsible to `68dp` or hidden in Cinema Mode) + Main Stage (with optional `320dp` collapsible chat drawer during Nobar/Call) |

### Draggable PiP Subtitle Safe-Zone Spec
- PiP frame (`148x100` compact mobile / `220x136` desktop, `rMd=12`, `1.5px` warm hairline border, magnetic spring snap to 4 corners).
- Bottom snap inset reserves a strict **Subtitle Safe-Zone** (`bottomSafeInset = 88dp` in Landscape Cinema, `96dp` in Desktop Cinema) so the partner's camera bubble **never covers anime/movie subtitles**!

---

## 7. 60/120fps Performance & Isolation Contract (D2)

1. **ZERO `BackdropFilter` / `ImageFilter.blur` over Live Video**: Cinema HUD bars, PiP overlays, audio mixer popovers, and floating reactions use solid `bgSurface` or linear gradient `videoScrim` (`#D9141210` → transparent). Never trigger GPU offscreen blur passes over `RTCVideoView` or `media_kit` video frames.
2. **Strict `RepaintBoundary` Boundaries**:
   - Every `RTCVideoView` / Watch-Sync video viewport
   - Draggable PiP overlay
   - Animated mascot scenes & voice speaking rings (VU meters)
   - `FloatingReactionOverlay`
3. **Granular Leaf `ValueListenableBuilder`s**:
   - Call timer (`1Hz`), audio VU energy (`~15Hz`), auto-ducking indicator, and Tech Inspector stats (`1Hz`, subscribed ONLY while open) each listen inside tiny leaf widgets so parent stage trees and video renderers undergo **0 rebuilds/sec**.

---

## 8. Keyboard Shortcuts (Windows Desktop) & Accessibility

- `Ctrl+Shift+D` — Unlock / toggle hidden Tech/WebRTC Inspector drawer
- `M` — Toggle Mute (when in Ruang Berdua & text input unfocused)
- `F` — Toggle Cinema Mode during Video / Nobar
- `Escape` — Exit Cinema Mode / close active drawer or modal
- Every icon-only button carries explicit `Semantics(label: ...)` and `Tooltip` in warm Indonesian.


---

## v1.2.0 Additions ("WhatsApp × Discord" Cozy Sanctuary & Theme Studio)

### 1. Theme & Accent Studio (`AccentPalette` × 3 Base Themes)
- **3 Base Themes**: `Senja` (default dark cozy), `Lampu Mati` (true `#000000` OLED Sleep Mode), `Pagi` (warm sunlit paper).
- **6 Curated WCAG-AA (`>= 4.5:1`) Couple Accent Palettes**: `Senja Apricot`, `Sakura Rose`, `Matcha Sage`, `Lavender Dusk`, `Ocean Twilight`, `Caramel Honey` — plus `selfBubbleBg` / `partnerBubbleBg` tokens derived strictly via `AppColors.withAccentPalette(...)` (zero hardcoded hex literals in `app/lib/ui/`).
- **Text Scale**: `0.9` (Kompak) / `1.0` (Normal) / `1.15` (Nyaman) applied live via `MediaQuery.textScaler`.

### 2. Mobile Navigation Overhaul (Zero Triple Top Bar)
- Replaced the stacked 3-bar mobile header with a **single `56dp` WhatsApp × Discord AppBar** (`[☰]` Drawer trigger + Partner Avatar & live status/typing + Call / Locket / Overflow Menu).
- **Discord-Style Slide-Out Left Drawer**: Couple Header Banner (`Hari ke-N` + pinned `H-N` milestone), live **Ruang Suara** card, **Ruang Obrolan** channel list (`+ Ruang Baru`, long-press rename/delete), **Ruang Bareng** shortcuts, and sticky bottom **Studio Kustomisasi** bar.
- **Persistent Slim Voice Room Floating Dock**: Visible above the 3-tab bottom bar (`Obrolan`, `Ruang`, `Kita`) whenever you are in call OR your partner is waiting inside `Ruang Berdua`.

### 3. WhatsApp × Discord Chat & Voice Notes
- **Chat Wallpapers** (`ChatWallpaperLayer`, `RepaintBoundary` isolated): Solid, 3 procedural `CustomPainter` patterns (`doodles`, `stars`, `hearts`), or custom gallery photo + dim slider.
- **Dual Bubble Style**: `Bubble WA` (right/left bubbles, asymmetric tails, `✓` / `✓✓` read receipts, date divider pills) or `Discord Kompak` (full-width editorial stream).
- **Gestures & Composer**: Swipe-Right-to-Reply, Double-Tap `❤️`, Copy & Edit (`(diedit)`), In-Chat Search, Shared Media Gallery, and Unified Floating Pill Composer with dynamic Send / Hold-to-Record Voice Note Mic + playable `VoiceNoteBubble` (`1x / 1.5x / 2x`).

### 4. Interactive Crop-Box Photo Editor (`PhotoEditorScreen`)
- `_CropBoxOverlayPainter` (`RepaintBoundary` isolated): 4 visible L-shaped corner brackets (`48dp` hit zones), 4 edge bars, 65% outer dim mask, 3×3 rule-of-thirds grid, drag-to-move crop frame, aspect presets (`Bebas`, `1:1`, `4:3`, `16:9`, `9:16`), Rotate 90°, Reset, Undo, `44dp` Draw swatches, Draggable Text & Kopi/Mochi Stickers + red Trash Drop-Zone, and true offscreen `ui.PictureRecorder` cropped PNG export.

### 5. Full-Screen `Profil & Studio Kustomisasi` & LDR Delights
- 3 focused tabs (`Tampilan` + 3 Android Locket Widget style previews, `Suara & Notif` + instant `Tes` sound previews + Quiet Hours + Android Keep-Alive toggle, `Profil` + 1:1 Avatar Editor + Daily Mood + Auto-Expire Status + Pairing Code + 7-tap Hidden Tech Inspector unlock).
- **LDR Delights**: `CoupleMilestonesView` (`Hari Spesial Kita` + Pin to Widget), `DailyMoodCard`, and `DateRouletteCard` (`Putar Ide Kencan`) inside Checklist.
