-- 0003_v120_ldr_custom.sql: Daily mood, expiring status, channel topic, and couple milestones (v1.2.0)

ALTER TABLE users ADD COLUMN mood_emoji TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN mood_label TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN mood_note TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN mood_updated_at INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN status_expires_at INTEGER;

ALTER TABLE channels ADD COLUMN topic TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS couple_milestones (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    target_date TEXT NOT NULL,
    icon TEXT NOT NULL DEFAULT 'heart',
    kind TEXT NOT NULL DEFAULT 'countdown' CHECK (kind IN ('countdown', 'anniversary')),
    is_pinned_widget INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned_widget IN (0, 1)),
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_milestones_pinned_date ON couple_milestones(is_pinned_widget DESC, target_date ASC);
