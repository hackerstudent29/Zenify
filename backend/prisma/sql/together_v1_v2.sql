-- Room Together Phase 1 + Phase 2 Schema (Idempotent Postgres DDL)

CREATE TABLE IF NOT EXISTS "rooms" (
  "code" VARCHAR(12) PRIMARY KEY,
  "host_id" VARCHAR(64) NOT NULL,
  "name" VARCHAR(100) NOT NULL DEFAULT 'Listening Room',
  "description" TEXT NOT NULL DEFAULT '',
  "cover_url" TEXT,
  "mode" VARCHAR(16) NOT NULL DEFAULT 'collab',
  "is_private" BOOLEAN NOT NULL DEFAULT FALSE,
  "password_hash" TEXT,
  "max_members" INTEGER NOT NULL DEFAULT 25,
  "duration_minutes" INTEGER NOT NULL DEFAULT 240,
  "expires_at" TIMESTAMPTZ,
  "invite_mode" VARCHAR(16) NOT NULL DEFAULT 'ANYONE',
  "speak_policy" VARCHAR(24) NOT NULL DEFAULT 'ALL',
  "allow_listeners_add_queue" BOOLEAN NOT NULL DEFAULT TRUE,
  "allow_listeners_skip" BOOLEAN NOT NULL DEFAULT FALSE,
  "state" VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',
  "current_track_id" VARCHAR(128),
  "current_track" JSONB,
  "queue" JSONB NOT NULL DEFAULT '[]'::jsonb,
  "queue_revision" INTEGER NOT NULL DEFAULT 1,
  "playback_state" VARCHAR(16) NOT NULL DEFAULT 'paused',
  "playback_position_ms" BIGINT NOT NULL DEFAULT 0,
  "started_at_server_ms" BIGINT,
  "seq" BIGINT NOT NULL DEFAULT 1,
  "livekit_room_name" VARCHAR(128),
  "ended_reason" VARCHAR(32),
  "ended_at" TIMESTAMPTZ,
  "theme_preset" VARCHAR(32) NOT NULL DEFAULT 'MIDNIGHT',
  "theme_accent_hex" VARCHAR(16),
  "theme_bg_url" TEXT,
  "request_mode" VARCHAR(16) NOT NULL DEFAULT 'ANYONE',
  "request_max_per_user" INTEGER NOT NULL DEFAULT 3,
  "queue_locked" BOOLEAN NOT NULL DEFAULT FALSE,
  "announce_text" VARCHAR(240),
  "announce_until_ms" BIGINT,
  "playback_rate" DOUBLE PRECISION NOT NULL DEFAULT 1.0,
  "total_duration_played_ms" BIGINT NOT NULL DEFAULT 0,
  "skip_votes" JSONB NOT NULL DEFAULT '[]'::jsonb,
  "reaction_counts" JSONB NOT NULL DEFAULT '{}'::jsonb,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  "updated_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_rooms_state" ON "rooms"("state");
CREATE INDEX IF NOT EXISTS "idx_rooms_expires_at" ON "rooms"("expires_at");
CREATE INDEX IF NOT EXISTS "idx_rooms_host_id" ON "rooms"("host_id");

CREATE TABLE IF NOT EXISTS "room_members" (
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "display_name" VARCHAR(64) NOT NULL,
  "avatar_url" TEXT,
  "is_guest" BOOLEAN NOT NULL DEFAULT FALSE,
  "role" VARCHAR(16) NOT NULL DEFAULT 'LISTENER',
  "can_speak" BOOLEAN NOT NULL DEFAULT FALSE,
  "is_muted" BOOLEAN NOT NULL DEFAULT FALSE,
  "is_hand_raised" BOOLEAN NOT NULL DEFAULT FALSE,
  "joined_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  "left_at" TIMESTAMPTZ,
  "last_seen_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY ("room_code", "user_id")
);
CREATE INDEX IF NOT EXISTS "idx_room_members_user_left" ON "room_members"("user_id", "left_at");
CREATE INDEX IF NOT EXISTS "idx_room_members_room_left" ON "room_members"("room_code", "left_at");

CREATE TABLE IF NOT EXISTS "room_blocks" (
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "blocked_by" VARCHAR(64) NOT NULL,
  "reason" TEXT,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY ("room_code", "user_id")
);

CREATE TABLE IF NOT EXISTS "room_join_requests" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "display_name" VARCHAR(64) NOT NULL,
  "avatar_url" TEXT,
  "status" VARCHAR(16) NOT NULL DEFAULT 'PENDING',
  "resolved_by" VARCHAR(64),
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  "expires_at" TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS "idx_join_req_room_status" ON "room_join_requests"("room_code", "status");

CREATE TABLE IF NOT EXISTS "room_audit" (
  "id" BIGSERIAL PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "actor_id" VARCHAR(64) NOT NULL,
  "action" VARCHAR(40) NOT NULL,
  "target_id" VARCHAR(64),
  "metadata" JSONB,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_room_audit_room_created" ON "room_audit"("room_code", "created_at");

CREATE TABLE IF NOT EXISTS "room_events" (
  "event_id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "seq" BIGINT NOT NULL,
  "type" VARCHAR(48) NOT NULL,
  "actor_id" VARCHAR(64),
  "payload" JSONB NOT NULL,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE ("room_code", "seq")
);
CREATE INDEX IF NOT EXISTS "idx_room_events_type_seq" ON "room_events"("room_code", "type", "seq");

CREATE TABLE IF NOT EXISTS "room_user_sessions" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "is_guest" BOOLEAN NOT NULL DEFAULT FALSE,
  "joined_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  "left_at" TIMESTAMPTZ,
  "listening_seconds" INTEGER NOT NULL DEFAULT 0,
  "tracks_played" INTEGER NOT NULL DEFAULT 0,
  "songs_added" INTEGER NOT NULL DEFAULT 0,
  "reactions_sent" INTEGER NOT NULL DEFAULT 0,
  "chat_messages_sent" INTEGER NOT NULL DEFAULT 0,
  "voice_seconds" INTEGER NOT NULL DEFAULT 0,
  "skips_triggered" INTEGER NOT NULL DEFAULT 0,
  "host_minutes" INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS "idx_room_user_sessions_user" ON "room_user_sessions"("user_id", "joined_at");
CREATE INDEX IF NOT EXISTS "idx_room_user_sessions_room" ON "room_user_sessions"("room_code");

CREATE TABLE IF NOT EXISTS "room_role_time" (
  "user_id" VARCHAR(64) NOT NULL,
  "room_code" VARCHAR(12) NOT NULL,
  "role" VARCHAR(16) NOT NULL,
  "seconds" INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY ("user_id", "room_code", "role")
);

CREATE TABLE IF NOT EXISTS "room_user_tracks" (
  "id" TEXT PRIMARY KEY,
  "user_id" VARCHAR(64) NOT NULL,
  "room_code" VARCHAR(12) NOT NULL,
  "track_id" VARCHAR(128) NOT NULL,
  "title" VARCHAR(256) NOT NULL,
  "artist" VARCHAR(256) NOT NULL,
  "cover_url" TEXT,
  "played_at" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  "listen_seconds" INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS "idx_room_user_tracks_user_played" ON "room_user_tracks"("user_id", "played_at");
CREATE INDEX IF NOT EXISTS "idx_room_user_tracks_room" ON "room_user_tracks"("room_code");

CREATE TABLE IF NOT EXISTS "user_room_privacy" (
  "user_id" VARCHAR(64) PRIMARY KEY,
  "share_listening_stats" BOOLEAN NOT NULL DEFAULT TRUE,
  "show_in_room_history" BOOLEAN NOT NULL DEFAULT TRUE,
  "updated_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS "room_bookmarks" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "track_id" VARCHAR(128) NOT NULL,
  "track_title" VARCHAR(256) NOT NULL,
  "track_artist" VARCHAR(256),
  "track_cover" TEXT,
  "position_ms" INTEGER NOT NULL,
  "note" VARCHAR(200),
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_room_bookmarks_room" ON "room_bookmarks"("room_code", "created_at");
CREATE INDEX IF NOT EXISTS "idx_room_bookmarks_user" ON "room_bookmarks"("user_id", "created_at");

CREATE TABLE IF NOT EXISTS "room_reactions" (
  "id" BIGSERIAL PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "track_id" VARCHAR(128) NOT NULL,
  "position_ms" INTEGER NOT NULL,
  "emoji" VARCHAR(16) NOT NULL,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_room_reactions_lookup" ON "room_reactions"("room_code", "track_id", "position_ms");

CREATE TABLE IF NOT EXISTS "room_song_requests" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "requester_id" VARCHAR(64) NOT NULL,
  "requester_name" VARCHAR(64) NOT NULL,
  "track_id" VARCHAR(128) NOT NULL,
  "track_json" JSONB NOT NULL,
  "status" VARCHAR(16) NOT NULL DEFAULT 'PENDING',
  "reviewed_by" VARCHAR(64),
  "reviewed_at" TIMESTAMPTZ,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_song_req_room_status" ON "room_song_requests"("room_code", "status");

CREATE TABLE IF NOT EXISTS "room_invites" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "created_by" VARCHAR(64) NOT NULL,
  "token_hash" VARCHAR(64) NOT NULL UNIQUE,
  "token_encrypted" TEXT NOT NULL,
  "max_uses" INTEGER,
  "uses_count" INTEGER NOT NULL DEFAULT 0,
  "expires_at" TIMESTAMPTZ,
  "revoked_at" TIMESTAMPTZ,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_room_invites_room" ON "room_invites"("room_code");

CREATE TABLE IF NOT EXISTS "room_chat_messages" (
  "id" TEXT PRIMARY KEY,
  "room_code" VARCHAR(12) NOT NULL,
  "user_id" VARCHAR(64) NOT NULL,
  "display_name" VARCHAR(64) NOT NULL,
  "avatar_url" TEXT,
  "text" VARCHAR(500) NOT NULL,
  "reply_to_id" TEXT,
  "reply_to_text" TEXT,
  "edited_at" TIMESTAMPTZ,
  "deleted_at" TIMESTAMPTZ,
  "deleted_by" VARCHAR(64),
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_room_chat_room_created" ON "room_chat_messages"("room_code", "created_at");

CREATE TABLE IF NOT EXISTS "recommendation_feedback" (
  "id" BIGSERIAL PRIMARY KEY,
  "user_id" VARCHAR(64) NOT NULL,
  "room_code" VARCHAR(12),
  "seed_track_id" VARCHAR(128) NOT NULL,
  "rec_track_id" VARCHAR(128) NOT NULL,
  "action" VARCHAR(16) NOT NULL,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS "idx_rec_feedback_user" ON "recommendation_feedback"("user_id", "rec_track_id");

CREATE TABLE IF NOT EXISTS "achievement_defs" (
  "id" VARCHAR(64) PRIMARY KEY,
  "name" VARCHAR(80) NOT NULL,
  "description" TEXT NOT NULL,
  "icon" VARCHAR(32) NOT NULL,
  "tier" VARCHAR(16) NOT NULL,
  "threshold" INTEGER NOT NULL,
  "category" VARCHAR(32) NOT NULL
);

CREATE TABLE IF NOT EXISTS "room_user_achievements" (
  "user_id" VARCHAR(64) NOT NULL,
  "achievement_id" VARCHAR(64) NOT NULL,
  "progress" INTEGER NOT NULL DEFAULT 0,
  "unlocked_at" TIMESTAMPTZ,
  PRIMARY KEY ("user_id", "achievement_id")
);

CREATE TABLE IF NOT EXISTS "room_recaps" (
  "room_code" VARCHAR(12) PRIMARY KEY,
  "summary" JSONB NOT NULL,
  "created_at" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO "achievement_defs" ("id", "name", "description", "icon", "tier", "threshold", "category")
VALUES
  ('FIRST_ROOM', 'First Room', 'Join or host your very first listening room.', 'music_note_2', 'BRONZE', 1, 'ROOMS'),
  ('ROOM_REGULAR', 'Room Regular', 'Join 10 listening rooms.', 'person_2_fill', 'SILVER', 10, 'ROOMS'),
  ('NIGHT_OWL', 'Night Owl', 'Listen in rooms between midnight and 5 AM for 10 hours total.', 'moon_stars_fill', 'GOLD', 36000, 'LISTENING'),
  ('DJ_OF_THE_HOUR', 'DJ of the Hour', 'Host a room with 3 or more listeners for 60 minutes.', 'crown_fill', 'SILVER', 60, 'HOSTING'),
  ('CROWD_PLEASER', 'Crowd Pleaser', 'Have 25 of your queued songs receive reactions.', 'flame_fill', 'GOLD', 25, 'SOCIAL'),
  ('CENTURION', 'Centurion', 'Listen to 100 songs inside Room Together.', 'headphones', 'SILVER', 100, 'LISTENING'),
  ('BOOKMARK_KEEPER', 'Memory Keeper', 'Save 20 timestamped song bookmarks.', 'bookmark_fill', 'BRONZE', 20, 'SOCIAL'),
  ('VOICE_HOST', 'Mic Check', 'Speak in voice stage across 5 different rooms.', 'mic_fill', 'BRONZE', 5, 'VOICE'),
  ('TASTEMAKER', 'Tastemaker', 'Add 50 tracks that play through in rooms.', 'sparkles', 'GOLD', 50, 'CURATION'),
  ('MARATHONER', 'Marathoner', 'Reach 24 hours of total listening time in rooms.', 'clock_fill', 'PLATINUM', 86400, 'LISTENING')
ON CONFLICT ("id") DO NOTHING;

