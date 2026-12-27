# ridhotasa — WebSocket Signaling, Presence & Watch-Sync Contract (v1)

Endpoint: `GET /ws`  
Auth: `Authorization: Bearer <access_token>` header (primary) OR `GET /ws?ticket=<single_use_30s_ticket>` (fallback).

## 1. Standard Envelope

Every WebSocket frame (Client → Server and Server → Client) is UTF-8 JSON wrapped in:

```json
{
  "v": 1,
  "type": "<namespace.action>",
  "id": "optional-client-or-server-correlation-id",
  "ts": 1735280000000,
  "payload": {}
}
```

- `v`: Always integer `1`.
- `type`: Namespaced event string (`<ns>.<action>`).
- `id`: Optional string correlation ID (echoed on `error` / acks when provided).
- `ts`: Server Unix timestamp in milliseconds (`int64`). Clients may send `0` or local unix ms; server overwrites `ts` on broadcast.
- `payload`: Event-specific JSON object.

## 2. Deterministic 2-Person Role Assignment

- `user_id == 1` → `user_slot: 0` → `polite: false` (`impolite` in WebRTC Perfect Negotiation).
- `user_id == 2` → `user_slot: 1` → `polite: true` (`polite` in WebRTC Perfect Negotiation).
- Each user can hold multiple simultaneous WebSocket connections (e.g., Windows laptop + Android phone), but at most **one** `active_rtc_device_id` in the permanent **Ruang Berdua** voice/video room at a time.

## 3. Event Catalog

### A. Session & Clock Sync
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C → S | `session.resume` | `{ "device_id": "..." }` | — |
| S → C | `state.snapshot` | Full state on connect/reconnect: `self`, `partner`, `room`, `active_ring`, `sync`, `ice_config`, `widget` | `ws_state_snapshot.json` |
| C → S | `clock.ping` | `{ "client_send_ms": 1735280000000 }` | — |
| S → C | `clock.pong` | `{ "client_send_ms": ..., "server_recv_ms": ..., "server_send_ms": ... }` | — |
| S → C | `system.shutdown` | `{ "reason": "server_restarting", "reconnect_after_ms": 2000 }` | — |
| S → C | `error` | `{ "code": "...", "message": "...", "ref_id": "..." }` | — |

### B. Presence, Cozy Rituals & Locket Widget
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C → S | `presence.update` | `{ "status_preset": "online\|busy\|nobar\|sleep", "status_text": "..." }` | — |
| S → C | `presence.changed` | `{ "user_id": 2, "is_online": true, "status_preset": "...", "status_text": "...", "last_seen_at": ... }` | — |
| C → S | `nudge.send` | `{ "kind": "kangen", "message": "Kangen nih~" }` | — |
| S → C | `nudge.received` | `{ "id": 42, "sender_id": 1, "kind": "kangen", "message": "Kangen nih~", "created_at": ... }` | `ws_nudge_received.json` |
| C → S / S → C | `nobar.reaction` | `{ "sender_id": 2, "emoji": "🍿" }` | — |
| S → C | `widget.updated` | Full `WidgetSnapshotResponse` (including latest `locket_photo`) pushed whenever status/note/locket changes | `rest_widget_snapshot_response.json` |

### C. Living Room Voice ("Ruang Berdua") & Call Ringing
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C → S | `room.join` | `{ "call_mode": "voice\|video\|nobar", "muted": false, "cam_on": false, "sleep_mode": false }` | — |
| C → S | `room.leave` | `{ "reason": "user_left" }` | — |
| C → S | `room.media_state` | `{ "muted": false, "deafened": false, "cam_on": true, "screen_on": false, "sleep_mode": false, "audio_preset": "normal\|whisper" }` | — |
| S → C | `room.state` | `{ "call_epoch": "...", "participants": [...], "started_at": ... }` | `ws_room_state.json` |
| C → S | `call.ring` | `{ "call_mode": "voice\|video\|nobar" }` (also triggers FCM wake-up to partner's Android devices) | — |
| S → C | `call.incoming` | `{ "call_id": "...", "call_epoch": "...", "caller_id": 1, "caller_name": "...", "call_mode": "voice", "expires_at": ... }` | `ws_call_incoming.json` |
| C → S | `call.accept` | `{ "call_id": "...", "cam_on": false }` (atomically joins room) | — |
| C → S | `call.reject` | `{ "call_id": "...", "reason": "busy" }` | — |
| C → S | `call.cancel` | `{ "call_id": "..." }` | — |
| C → S | `call.hangup` | `{ "call_epoch": "..." }` | — |
| S → C | `call.ended` | `{ "call_id": "...", "reason": "rejected\|canceled\|timeout\|hangup\|answered_elsewhere" }` | — |

### D. WebRTC Perfect Negotiation & ICE
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C ↔ S | `rtc.description` | `{ "call_epoch": "...", "from_user_id": 1, "sdp_type": "offer\|answer", "sdp": "v=0..." }` | `ws_rtc_description.json` |
| C ↔ S | `rtc.ice_candidate` | `{ "call_epoch": "...", "from_user_id": 1, "candidate": "candidate:...", "sdp_mid": "0", "sdp_mline_index": 0 }` | `ws_rtc_ice_candidate.json` |
| C ↔ S | `rtc.track_meta` | `{ "call_epoch": "...", "from_user_id": 1, "stream_id": "...", "track_id": "...", "purpose": "voice\|camera\|screen_video\|screen_audio", "content_hint": "motion\|detail" }` | `ws_rtc_track_meta.json` |
| C ↔ S | `rtc.ice_restart` | `{ "call_epoch": "...", "reason": "network_change" }` | — |
| C → S | `rtc.ice_config_request` | `{}` | — |
| S → C | `rtc.ice_config` | Same schema as `GET /api/rtc/ice-config` | `rest_rtc_ice_config_response.json` |

### E. Watch-Sync Engine (YouTube & Local File)
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C → S | `sync.load` | `{ "op_id": "...", "source_type": "youtube\|local_file", "media_id": "...", "title": "...", "file_meta": { "name": "...", "duration_ms": ..., "size_bytes": ..., "quick_hash": "..." } }` | — |
| C → S | `sync.ready` | `{ "session_id": "...", "ready": true, "file_meta": { ... } }` | — |
| C → S | `sync.play` | `{ "op_id": "...", "session_id": "...", "position_ms": 124500 }` | — |
| C → S | `sync.pause` | `{ "op_id": "...", "session_id": "...", "position_ms": 124500 }` | — |
| C → S | `sync.seek` | `{ "op_id": "...", "session_id": "...", "position_ms": 180000 }` | — |
| C → S | `sync.rate` | `{ "op_id": "...", "session_id": "...", "playback_rate": 1.0 }` | — |
| C → S | `sync.buffer` | `{ "session_id": "...", "buffering": true, "position_ms": 124500 }` | — |
| C → S | `sync.close` | `{ "session_id": "..." }` | — |
| S → C | `sync.state` | Full authoritative Watch-Sync state (monotonic `version`, `updated_at_server_ms`, `actor_user_id`, `op_id`) | `ws_sync_state.json` |
| S → C | `sync.tick` | `{ "session_id": "...", "version": 7, "position_ms": 129500, "updated_at_server_ms": ... }` (every 5s while playing) | — |

### F. Chat, Custom Spaces & Hidden Tech Inspector Telemetry
| Direction | Type | Payload Summary | Golden Fixture |
| :--- | :--- | :--- | :--- |
| C ↔ S | `chat.typing` | `{ "channel_id": "obrolan", "user_id": 2, "is_typing": true }` | — |
| C → S / S → C | `chat.read` | `{ "channel_id": "obrolan", "user_id": 2, "last_message_id": 105 }` | — |
| S → C | `chat.message_created` | Full `Message` object | `rest_message_response.json` |
| S → C | `chat.message_updated` | Full `Message` object | — |
| S → C | `chat.message_deleted` | `{ "channel_id": "obrolan", "message_id": 105 }` | — |
| S → C | `chat.reaction_updated` | `{ "channel_id": "obrolan", "message_id": 105, "reactions": [...] }` | — |
| S → C | `space.updated` | `{ "entity": "channel\|watchlist\|checklist\|couple_meta", "action": "created\|updated\|deleted" }` | — |
| C → S | `telemetry.subscribe` | `{ "enabled": true }` (opt-in ONLY when hidden Tech Inspector is open) | — |
| S → C | `telemetry.server_stats` | `{ "goroutines": 24, "mem_alloc_mb": 14.2, "turn_active_allocs": 1, "turn_rx_bps": 128000, "turn_tx_bps": 128000, "ws_rtt_ms": 22, "connected_devices": 2, "uptime_sec": 3640 }` | `ws_telemetry_server_stats.json` |
