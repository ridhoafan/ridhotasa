-- v1.4.0: Interactive Locket Streak ("Api Hangat Kopi & Mochi")
-- Strictly additive migration, 100% safe on existing production SQLite DBs.

ALTER TABLE couple_meta ADD COLUMN streak_best INTEGER NOT NULL DEFAULT 0;
ALTER TABLE couple_meta ADD COLUMN streak_freeze_month TEXT NOT NULL DEFAULT '';
ALTER TABLE couple_meta ADD COLUMN streak_freeze_left INTEGER NOT NULL DEFAULT 2;
