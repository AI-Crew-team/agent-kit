// Delivery of Discord notices and alert mails. Nothing here ever changes the mail status, and
// nothing is logged but fixed text and a report ID: an error may carry the webhook URL.

import { buildMessage } from "./discord.js";
import { buildMime, domainOf } from "./mail.js";
import * as store from "./store.js";

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const HOUR = 60 * MINUTE;
const LEASE = 2 * MINUTE;
const BACKOFF_FIRST = 5 * MINUTE;
const BACKOFF_MAX = 6 * HOUR;
const DAILY = 24 * HOUR;
const ALERT_AFTER_ATTEMPTS = 6;
const BACKOFF_GROWTH = 2;
const AT = "@";
const ALERT_ID_PREFIX = "alert.";
// A send that is still unrecorded after this long will not be retried by itself any more.
const MAIL_STUCK_AFTER = HOUR;
const BATCH = 20;
const MARK_TRIES = 3;
const TIMEOUT = 10 * SECOND;
const WAIT_QUERY = "?wait=true";
const POST = "POST";
const JSON_TYPE = "application/json";
const RETRY_AFTER = "Retry-After";
// The Workers runtime does not follow this to another host; a redirect counts as a failure.
const REDIRECT = "manual";

const ALERT_DISCORD = "Discord notice keeps failing";
const ALERT_MAIL = "Report mail not confirmed";

export const log = (event, id = "") => console.log(`bug-report: ${event} ${id}`.trim());

async function sendAlert(env, deps, subject, id, body) {
  const from = env.REPORTS_FROM;
  const raw = buildMime({
    from,
    to: env.ALERT_TO,
    subject: `[agent-kit] ${subject} (${id})`,
    body,
    messageId: [ALERT_ID_PREFIX + crypto.randomUUID(), domainOf(from)].join(AT),
    date: deps.now(),
  });
  await deps.sendEmail({ from, to: env.ALERT_TO, raw });
}

// Returns 0 when Discord took the message, else the wait it asked for (at least 1 ms).
async function post(env, deps, message) {
  try {
    const answer = await deps.fetch(env.DISCORD_WEBHOOK_URL + WAIT_QUERY, {
      method: POST,
      headers: { "Content-Type": JSON_TYPE },
      body: JSON.stringify(message),
      redirect: REDIRECT,
      signal: AbortSignal.timeout(TIMEOUT),
    });
    if (answer.ok) return 0;
    const seconds = Number(answer.headers?.get(RETRY_AFTER));
    return seconds > 0 ? Math.min(Math.ceil(seconds * SECOND), DAILY) : 1;
  } catch {
    return 1;
  }
}

// Discord has the message at this point, so a database hiccup is retried: an unrecorded notice is posted again.
async function recordPosted(env, id) {
  for (let tries = 0; tries < MARK_TRIES; tries += 1) {
    try {
      await store.markDiscordSent(env.DB, id);
      return;
    } catch {
      log("could not record the posted notice", id);
    }
  }
}

async function attempt(env, deps, id) {
  const now = deps.now();
  if (!(await store.claimDiscord(env.DB, id, now, now + LEASE))) return;
  const row = await store.getReport(env.DB, id);
  const wait = await post(env, deps, buildMessage(JSON.parse(row.summary), id, env));
  if (!wait) {
    await recordPosted(env, id);
    return;
  }
  const attempts = row.discord_attempts + 1;
  const backoff = attempts >= ALERT_AFTER_ATTEMPTS ? DAILY : Math.min(BACKOFF_FIRST * BACKOFF_GROWTH ** (attempts - 1), BACKOFF_MAX);
  await store.markDiscordFailed(env.DB, id, attempts, deps.now() + Math.max(backoff, wait));
  log("discord notice failed", id);
  if (attempts >= ALERT_AFTER_ATTEMPTS && (await store.claimDiscordAlert(env.DB, id))) {
    try {
      await sendAlert(env, deps, ALERT_DISCORD, id,
        `The Discord notice for report ${id} failed ${attempts} times. It is retried once a day.\n`);
    } catch {
      await store.releaseDiscordAlert(env.DB, id);
      log("alert mail failed", id);
    }
  }
}

// Never rejects: it runs after the answer has gone out, and the cron picks up what is left.
export async function deliverOne(env, deps, id) {
  try {
    await attempt(env, deps, id);
  } catch {
    log("delivery error", id);
  }
}

async function alertStuckMail(env, deps) {
  for (const { id } of await store.stuckMail(env.DB, deps.now() - MAIL_STUCK_AFTER, BATCH)) {
    if (!(await store.claimMailAlert(env.DB, id))) continue;
    try {
      await sendAlert(env, deps, ALERT_MAIL, id,
        `Report ${id} started to send and was never recorded as sent. Look for it in the mailbox.\n` +
        "If it is not there, ask the reporter to send it again with the same ID.\n");
    } catch {
      await store.releaseMailAlert(env.DB, id);
      log("alert mail failed", id);
    }
  }
}

export async function deliverPending(env, deps) {
  for (const { id } of await store.dueDiscord(env.DB, deps.now(), BATCH)) await deliverOne(env, deps, id);
  await alertStuckMail(env, deps);
}
