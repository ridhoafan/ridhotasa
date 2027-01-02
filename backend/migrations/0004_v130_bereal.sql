-- 0004_v130_bereal.sql: BeReal dual-camera secondary media support (v1.3.0)

ALTER TABLE messages ADD COLUMN secondary_media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL;
ALTER TABLE locket_history ADD COLUMN secondary_media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL;
ALTER TABLE couple_meta ADD COLUMN locket_secondary_media_id TEXT REFERENCES media_files(id) ON DELETE SET NULL;
