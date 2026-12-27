-- 0001_init.sql: Initial schema for ridhotasa (strictly 2-person private LDR app)

CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY CHECK (id IN (1, 2)),
    username TEXT UNIQUE NOT NULL,
    display_name TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('admin', 'partner')),
    avatar_media_id TEXT,
    status_preset TEXT NOT NULL DEFAULT 'online' CHECK (status_preset IN ('online', 'busy', 'nobar', 'sleep', 'offline')),
    status_text TEXT NOT NULL DEFAULT '',
    status_updated_at INTEGER NOT NULL DEFAULT 0,
    last_seen_at INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
    id TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_name TEXT NOT NULL,
    platform TEXT NOT NULL CHECK (platform IN ('android', 'windows', 'other')),
    app_version TEXT NOT NULL DEFAULT '',
    refresh_token_hash TEXT UNIQUE NOT NULL,
    prev_refresh_token_hash TEXT,
    prev_refresh_grace_until INTEGER NOT NULL DEFAULT 0,
    fcm_token TEXT,
    fcm_updated_at INTEGER NOT NULL DEFAULT 0,
    last_active_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    revoked_at INTEGER,
    created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_devices_user_active ON devices(user_id, revoked_at);
CREATE INDEX IF NOT EXISTS idx_devices_prev_refresh ON devices(prev_refresh_token_hash) WHERE prev_refresh_token_hash IS NOT NULL;

CREATE TABLE IF NOT EXISTS pairing_codes (
    code_hash TEXT PRIMARY KEY,
    target_user_id INTEGER NOT NULL CHECK (target_user_id IN (1, 2)),
    created_by INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at INTEGER NOT NULL,
    used_at INTEGER,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS channels (
    id TEXT PRIMARY KEY,
    slug TEXT UNIQUE NOT NULL,
    name TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('chat', 'watchlist', 'memories')),
    icon TEXT NOT NULL DEFAULT 'chat_bubble',
    is_system INTEGER NOT NULL DEFAULT 0 CHECK (is_system IN (0, 1)),
    position INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS media_files (
    id TEXT PRIMARY KEY,
    uploader_id INTEGER NOT NULL REFERENCES users(id),
    storage_path TEXT NOT NULL,
    thumb_path TEXT,
    original_name TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    size_bytes INTEGER NOT NULL,
    sha256 TEXT NOT NULL,
    width INTEGER,
    height INTEGER,
    duration_ms INTEGER,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
    sender_id INTEGER NOT NULL REFERENCES users(id),
    reply_to_id INTEGER REFERENCES messages(id) ON DELETE SET NULL,
    kind TEXT NOT NULL DEFAULT 'text' CHECK (kind IN ('text', 'image', 'voice', 'video', 'system', 'moment')),
    body TEXT NOT NULL DEFAULT '',
    media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL,
    is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),
    created_at INTEGER NOT NULL,
    edited_at INTEGER,
    deleted_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_messages_channel_id ON messages(channel_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_messages_channel_pinned ON messages(channel_id, is_pinned) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS channel_reads (
    channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    last_read_message_id INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY (channel_id, user_id)
);

CREATE TABLE IF NOT EXISTS message_reactions (
    message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    emoji TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (message_id, user_id, emoji)
);

CREATE TABLE IF NOT EXISTS watchlist_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    source_kind TEXT NOT NULL DEFAULT 'other' CHECK (source_kind IN ('youtube', 'local', 'stream', 'other')),
    source_url TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'to_watch' CHECK (status IN ('to_watch', 'watching', 'watched')),
    added_by INTEGER NOT NULL REFERENCES users(id),
    rating INTEGER CHECK (rating IS NULL OR (rating BETWEEN 1 AND 5)),
    note TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_watchlist_status_updated ON watchlist_items(status, updated_at DESC);

CREATE TABLE IF NOT EXISTS couple_meta (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    anniversary_date TEXT,
    next_meetup_at INTEGER,
    next_meetup_label TEXT NOT NULL DEFAULT '',
    pinned_note TEXT NOT NULL DEFAULT '',
    pinned_note_by INTEGER REFERENCES users(id),
    pinned_note_at INTEGER,
    locket_media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL,
    locket_caption TEXT NOT NULL DEFAULT '',
    locket_sender_id INTEGER REFERENCES users(id),
    locket_sent_at INTEGER,
    updated_at INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS checklist_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    is_done INTEGER NOT NULL DEFAULT 0 CHECK (is_done IN (0, 1)),
    created_by INTEGER NOT NULL REFERENCES users(id),
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS nudges (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sender_id INTEGER NOT NULL REFERENCES users(id),
    kind TEXT NOT NULL DEFAULT 'kangen',
    message TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_nudges_sender_created ON nudges(sender_id, created_at DESC);

CREATE TABLE IF NOT EXISTS releases (
    id TEXT PRIMARY KEY,
    platform TEXT NOT NULL CHECK (platform IN ('android', 'windows')),
    version TEXT NOT NULL,
    version_code INTEGER NOT NULL,
    mandatory INTEGER NOT NULL DEFAULT 0 CHECK (mandatory IN (0, 1)),
    release_notes TEXT NOT NULL DEFAULT '',
    file_path TEXT NOT NULL,
    file_name TEXT NOT NULL,
    size_bytes INTEGER NOT NULL,
    sha256 TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    UNIQUE (platform, version_code)
);

CREATE INDEX IF NOT EXISTS idx_releases_platform_code ON releases(platform, version_code DESC);

-- Seed starter system channels and singleton couple_meta row
INSERT OR IGNORE INTO channels (id, slug, name, kind, icon, is_system, position, created_at) VALUES
    ('obrolan', 'obrolan', 'obrolan', 'chat', 'chat_bubble', 1, 0, CAST(strftime('%s','now') AS INTEGER) * 1000),
    ('watchlist', 'watchlist', 'watchlist', 'watchlist', 'movie', 1, 1, CAST(strftime('%s','now') AS INTEGER) * 1000),
    ('memori', 'memori', 'memori', 'memories', 'photo_heart', 1, 2, CAST(strftime('%s','now') AS INTEGER) * 1000);

INSERT OR IGNORE INTO couple_meta (id, updated_at) VALUES (1, CAST(strftime('%s','now') AS INTEGER) * 1000);
