-- 0002_v110_albums_locket.sql: Memory albums, message album_id, and Locket photo history (v1.1.0)

CREATE TABLE IF NOT EXISTS memory_albums (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    cover_media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL,
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

ALTER TABLE messages ADD COLUMN album_id INTEGER REFERENCES memory_albums(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_messages_album_id ON messages(album_id, id DESC) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS locket_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    media_id TEXT NOT NULL REFERENCES media_files(id) ON DELETE CASCADE,
    caption TEXT NOT NULL DEFAULT '',
    sender_id INTEGER NOT NULL REFERENCES users(id),
    created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_locket_history_id ON locket_history(id DESC);

-- Backfill existing active Locket photo into history if present
INSERT INTO locket_history (media_id, caption, sender_id, created_at)
SELECT locket_media_id, locket_caption, COALESCE(locket_sender_id, 1), COALESCE(locket_sent_at, updated_at)
FROM couple_meta
WHERE id = 1
  AND locket_media_id IS NOT NULL
  AND locket_media_id != ''
  AND NOT EXISTS (SELECT 1 FROM locket_history);
