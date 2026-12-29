-- D1 schema of the bug report intake. No mail body and no attachment is ever stored.
-- Times are milliseconds since 1970. ip_hash is null for a report that came by mail.
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY,
  digest TEXT NOT NULL,
  summary TEXT NOT NULL,
  mail_status TEXT NOT NULL CHECK (mail_status IN ('received', 'sending', 'accepted', 'failed')),
  mail_lease INTEGER NOT NULL DEFAULT 0,
  mail_alerted INTEGER NOT NULL DEFAULT 0,
  discord_status TEXT NOT NULL CHECK (discord_status IN ('none', 'pending', 'sending', 'sent', 'failed')),
  discord_attempts INTEGER NOT NULL DEFAULT 0,
  discord_next INTEGER NOT NULL DEFAULT 0,
  alerted INTEGER NOT NULL DEFAULT 0,
  ip_hash TEXT,
  created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS reports_ip_created ON reports (ip_hash, created);
CREATE INDEX IF NOT EXISTS reports_created ON reports (created);
CREATE INDEX IF NOT EXISTS reports_discord_due ON reports (discord_status, discord_next);
CREATE INDEX IF NOT EXISTS reports_mail_stuck ON reports (mail_status, mail_lease);
