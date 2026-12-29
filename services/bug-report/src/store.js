// All SQL of the service. Every value is bound, never built into the statement.
// Only prepare().bind().first()/run()/all() is used, so a small shim can stand in for D1.

export const MailStatus = Object.freeze({
  RECEIVED: "received",
  SENDING: "sending",
  ACCEPTED: "accepted",
  FAILED: "failed",
});
export const DiscordStatus = Object.freeze({
  NONE: "none",
  PENDING: "pending",
  SENDING: "sending",
  SENT: "sent",
  FAILED: "failed",
});

const GET = "SELECT * FROM reports WHERE id = ?";

// The limits are checked inside the insert, so parallel requests cannot slip past them.
const INSERT_REPORT = `
  INSERT INTO reports (id, digest, summary, mail_status, discord_status, ip_hash, created)
  SELECT ?, ?, ?, ?, ?, ?, ?
  WHERE (SELECT COUNT(*) FROM reports WHERE ip_hash = ? AND created > ?) < ?
    AND (SELECT COUNT(*) FROM reports WHERE ip_hash IS NOT NULL AND created > ?) < ?
  ON CONFLICT (id) DO NOTHING`;

const INSERT_BY_MAIL = `
  INSERT INTO reports (id, digest, summary, mail_status, discord_status, discord_next, created)
  SELECT ?, ?, ?, ?, ?, ?, ?
  WHERE (SELECT COUNT(*) FROM reports WHERE ip_hash IS NULL AND created > ?) < ?
  ON CONFLICT (id) DO NOTHING`;

const WINDOW_OF_IP = "SELECT COUNT(*) AS total, MIN(created) AS oldest FROM reports WHERE ip_hash = ? AND created > ?";
const WINDOW_OF_ALL = "SELECT COUNT(*) AS total, MIN(created) AS oldest FROM reports WHERE ip_hash IS NOT NULL AND created > ?";

const CLAIM_MAIL = `
  UPDATE reports SET mail_status = ?, mail_lease = ?
  WHERE id = ? AND digest = ?
    AND (mail_status IN (?, ?) OR (mail_status = ? AND mail_lease <= ?))`;

const MAIL_ACCEPTED = `
  UPDATE reports SET mail_status = ?, discord_status = ?, discord_next = ?
  WHERE id = ? AND mail_status <> ?`;

// Only the holder of the lease may mark a failure: a later claim must not be overwritten.
const MAIL_FAILED = "UPDATE reports SET mail_status = ? WHERE id = ? AND mail_status = ? AND mail_lease = ?";

const STUCK_MAIL = "SELECT id FROM reports WHERE mail_status = ? AND mail_lease <= ? AND mail_alerted = 0 LIMIT ?";
const SET_MAIL_ALERTED = "UPDATE reports SET mail_alerted = ? WHERE id = ? AND mail_alerted = ?";

const DUE_DISCORD = `
  SELECT id FROM reports
  WHERE mail_status = ? AND discord_status IN (?, ?, ?) AND discord_next <= ?
  ORDER BY discord_next LIMIT ?`;

// While a row is 'sending', discord_next is the end of the lease.
const CLAIM_DISCORD = `
  UPDATE reports SET discord_status = ?, discord_next = ?
  WHERE id = ? AND mail_status = ? AND discord_status IN (?, ?, ?) AND discord_next <= ?`;

const DISCORD_SENT = "UPDATE reports SET discord_status = ? WHERE id = ?";
const DISCORD_FAILED = `
  UPDATE reports SET discord_status = ?, discord_attempts = ?, discord_next = ?
  WHERE id = ? AND discord_status = ?`;
const SET_DISCORD_ALERTED = "UPDATE reports SET alerted = ? WHERE id = ? AND alerted = ?";

const ON = 1;
const OFF = 0;

const run = async (db, sql, ...values) => (await db.prepare(sql).bind(...values).run()).meta.changes > 0;
const first = (db, sql, ...values) => db.prepare(sql).bind(...values).first();
const all = async (db, sql, ...values) => (await db.prepare(sql).bind(...values).all()).results;

export const getReport = (db, id) => first(db, GET, id);

export const insertReport = (db, r) =>
  run(db, INSERT_REPORT,
    r.id, r.digest, r.summary, MailStatus.RECEIVED, DiscordStatus.NONE, r.ipHash, r.now,
    r.ipHash, r.ipSince, r.ipMax, r.allSince, r.allMax);

export const insertByMail = (db, r) =>
  run(db, INSERT_BY_MAIL,
    r.id, r.digest, r.summary, MailStatus.ACCEPTED, DiscordStatus.PENDING, r.now, r.now, r.since, r.max);

export const windowOfIp = (db, ipHash, since) => first(db, WINDOW_OF_IP, ipHash, since);
export const windowOfAll = (db, since) => first(db, WINDOW_OF_ALL, since);

export const claimMail = (db, id, digest, now, lease) =>
  run(db, CLAIM_MAIL,
    MailStatus.SENDING, lease, id, digest, MailStatus.RECEIVED, MailStatus.FAILED, MailStatus.SENDING, now);

export const markMailAccepted = (db, id, now) =>
  run(db, MAIL_ACCEPTED, MailStatus.ACCEPTED, DiscordStatus.PENDING, now, id, MailStatus.ACCEPTED);

export const markMailFailed = (db, id, lease) =>
  run(db, MAIL_FAILED, MailStatus.FAILED, id, MailStatus.SENDING, lease);

export const stuckMail = (db, before, limit) => all(db, STUCK_MAIL, MailStatus.SENDING, before, limit);
export const claimMailAlert = (db, id) => run(db, SET_MAIL_ALERTED, ON, id, OFF);
export const releaseMailAlert = (db, id) => run(db, SET_MAIL_ALERTED, OFF, id, ON);

export const dueDiscord = (db, now, limit) =>
  all(db, DUE_DISCORD,
    MailStatus.ACCEPTED, DiscordStatus.PENDING, DiscordStatus.FAILED, DiscordStatus.SENDING, now, limit);

export const claimDiscord = (db, id, now, lease) =>
  run(db, CLAIM_DISCORD,
    DiscordStatus.SENDING, lease, id, MailStatus.ACCEPTED,
    DiscordStatus.PENDING, DiscordStatus.FAILED, DiscordStatus.SENDING, now);

export const markDiscordSent = (db, id) => run(db, DISCORD_SENT, DiscordStatus.SENT, id);
export const markDiscordFailed = (db, id, attempts, next) =>
  run(db, DISCORD_FAILED, DiscordStatus.FAILED, attempts, next, id, DiscordStatus.SENDING);
export const claimDiscordAlert = (db, id) => run(db, SET_DISCORD_ALERTED, ON, id, OFF);
export const releaseDiscordAlert = (db, id) => run(db, SET_DISCORD_ALERTED, OFF, id, ON);
