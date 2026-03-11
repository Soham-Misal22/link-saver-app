-- ============================================================
-- INITIAL SCHEMA MIGRATION
-- Project: Link Saver App (I_Like_It)
-- File: 00000000000000_initial_schema.sql
--
-- Run this FIRST before any other migration files.
-- This creates the three core tables the application depends on.
--
-- After running this file, run the remaining migrations in order:
--   1. 20260110223500_create_debug_events.sql  (optional — debug table)
--   2. 20260118_add_is_admin_to_user_mapping.sql
-- ============================================================


-- ─────────────────────────────────────────────────────────────
-- TABLE: user_mapping
-- Maps Clerk authentication user IDs to app user records.
-- Created automatically when a user signs in for the first time.
-- ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS user_mapping (
  clerk_user_id   TEXT        PRIMARY KEY,
  supabase_user_id TEXT,
  email           TEXT,
  is_admin        BOOLEAN     NOT NULL DEFAULT false,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indexes for user_mapping
CREATE INDEX IF NOT EXISTS idx_user_mapping_email
  ON user_mapping (email);

-- Enable Row Level Security
ALTER TABLE user_mapping ENABLE ROW LEVEL SECURITY;

-- RLS Policies for user_mapping:
-- Users can read their own mapping row only
CREATE POLICY "Users can read own mapping"
  ON user_mapping FOR SELECT
  USING (clerk_user_id = auth.uid()::TEXT);

-- The app inserts user mapping on first login using the anon key
CREATE POLICY "Users can insert own mapping"
  ON user_mapping FOR INSERT
  WITH CHECK (clerk_user_id = auth.uid()::TEXT);

-- Users can update their own email
CREATE POLICY "Users can update own mapping"
  ON user_mapping FOR UPDATE
  USING (clerk_user_id = auth.uid()::TEXT);

-- Admins can read all user mappings (required for AdminDashboard)
-- NOTE: Use the service role key for admin queries, or apply a
-- permissive policy for admin users if doing client-side admin checks.
-- The safest option for the admin dashboard is to use service role:
--   supabase.from('user_mapping').select('clerk_user_id, created_at')
-- called from an Edge Function, not the Flutter client.

COMMENT ON TABLE user_mapping IS
  'Maps Clerk user IDs to app user records. Populated automatically on first login.';
COMMENT ON COLUMN user_mapping.clerk_user_id IS
  'Primary key — the user ID from Clerk (starts with user_).';
COMMENT ON COLUMN user_mapping.supabase_user_id IS
  'Set to the Clerk user ID by convention. Reserved for future native Supabase Auth migration.';
COMMENT ON COLUMN user_mapping.email IS
  'User email from Clerk, stored for admin identification in Supabase Dashboard.';
COMMENT ON COLUMN user_mapping.is_admin IS
  'Set to true to grant admin privileges. Manage via Supabase SQL Editor — never set by the app itself.';


-- ─────────────────────────────────────────────────────────────
-- TABLE: folders
-- User-created folders that links are organized into.
-- ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS folders (
  id              BIGINT      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name            TEXT        NOT NULL,
  user_id         TEXT        NOT NULL,
  system_category TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT fk_folders_user
    FOREIGN KEY (user_id) REFERENCES user_mapping (clerk_user_id)
    ON DELETE CASCADE
);

-- Indexes for folders
CREATE INDEX IF NOT EXISTS idx_folders_user_id
  ON folders (user_id);

CREATE INDEX IF NOT EXISTS idx_folders_created_at
  ON folders (created_at DESC);

-- Enable Row Level Security
ALTER TABLE folders ENABLE ROW LEVEL SECURITY;

-- RLS Policies for folders:
-- Users can only see their own folders
CREATE POLICY "Users can read own folders"
  ON folders FOR SELECT
  USING (user_id = auth.uid()::TEXT);

-- Users can create folders for themselves
CREATE POLICY "Users can insert own folders"
  ON folders FOR INSERT
  WITH CHECK (user_id = auth.uid()::TEXT);

-- Users can update their own folders
CREATE POLICY "Users can update own folders"
  ON folders FOR UPDATE
  USING (user_id = auth.uid()::TEXT);

-- Users can delete their own folders
CREATE POLICY "Users can delete own folders"
  ON folders FOR DELETE
  USING (user_id = auth.uid()::TEXT);

COMMENT ON TABLE folders IS
  'User-created folders for organizing saved links.';
COMMENT ON COLUMN folders.name IS
  'Display name of the folder, e.g. "Tech", "Recipes".';
COMMENT ON COLUMN folders.user_id IS
  'References clerk_user_id in user_mapping. Set to the signed-in user Clerk ID.';
COMMENT ON COLUMN folders.system_category IS
  'Optional classification category assigned by the classify-folder Edge Function (e.g. "Technology", "Food").';


-- ─────────────────────────────────────────────────────────────
-- TABLE: saved_links
-- Links saved by users, optionally placed into a folder.
-- ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS saved_links (
  id              BIGINT      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  url             TEXT        NOT NULL,
  title           TEXT,
  thumbnail_url   TEXT,
  folder_id       BIGINT,
  user_id         TEXT        NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT fk_saved_links_folder
    FOREIGN KEY (folder_id) REFERENCES folders (id)
    ON DELETE SET NULL,

  CONSTRAINT fk_saved_links_user
    FOREIGN KEY (user_id) REFERENCES user_mapping (clerk_user_id)
    ON DELETE CASCADE
);

-- Indexes for saved_links
CREATE INDEX IF NOT EXISTS idx_saved_links_user_id
  ON saved_links (user_id);

CREATE INDEX IF NOT EXISTS idx_saved_links_folder_id
  ON saved_links (folder_id);

CREATE INDEX IF NOT EXISTS idx_saved_links_created_at
  ON saved_links (created_at DESC);

-- Enable Row Level Security
ALTER TABLE saved_links ENABLE ROW LEVEL SECURITY;

-- RLS Policies for saved_links:
-- Users can only see their own saved links
CREATE POLICY "Users can read own links"
  ON saved_links FOR SELECT
  USING (user_id = auth.uid()::TEXT);

-- Users can save links as themselves
CREATE POLICY "Users can insert own links"
  ON saved_links FOR INSERT
  WITH CHECK (user_id = auth.uid()::TEXT);

-- Users can update their own links (e.g. change folder)
CREATE POLICY "Users can update own links"
  ON saved_links FOR UPDATE
  USING (user_id = auth.uid()::TEXT);

-- Users can delete their own links
CREATE POLICY "Users can delete own links"
  ON saved_links FOR DELETE
  USING (user_id = auth.uid()::TEXT);

COMMENT ON TABLE saved_links IS
  'Links saved by users. Belongs to a folder (folder_id) and a user (user_id).';
COMMENT ON COLUMN saved_links.url IS
  'The full URL of the saved link. Always stored with http/https scheme.';
COMMENT ON COLUMN saved_links.title IS
  'Page title fetched from the URL metadata at time of saving.';
COMMENT ON COLUMN saved_links.thumbnail_url IS
  'Favicon or og:image URL fetched at time of saving, used as the link icon.';
COMMENT ON COLUMN saved_links.folder_id IS
  'The folder this link belongs to. NULL if the link has no folder (folder was deleted).';
COMMENT ON COLUMN saved_links.user_id IS
  'References clerk_user_id in user_mapping.';


-- ─────────────────────────────────────────────────────────────
-- ADMIN SETUP (run manually after first login)
-- ─────────────────────────────────────────────────────────────
-- After deploying the app and signing in for the first time,
-- promote your admin user by running this in the Supabase SQL Editor:
--
--   UPDATE user_mapping
--   SET is_admin = true
--   WHERE email = 'admin@yourorganization.com';
--
-- The admin user will then see the Admin Dashboard instead of the
-- regular HomePage on next app launch.
-- ─────────────────────────────────────────────────────────────
