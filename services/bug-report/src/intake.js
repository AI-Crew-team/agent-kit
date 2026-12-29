// The two ways a report comes in: POST /v1/reports from the client, and a mail written by hand.
// Every inbound byte is hostile. Answers carry fixed words only and never echo the input.

import { buildMime, domainOf, isAddress, sha256Hex } from "./mail.js";
import { deliverOne, log } from "./notify.js";
import * as store from "./store.js";

const PATH = "/v1/reports";
const POST = "POST";
const JSON_TYPE = "application/json";
const PARAMETERS = ";";
const AT = "@";
const NEWLINE = "\n";
const Header = Object.freeze({
  TYPE: "Content-Type",
  LENGTH: "Content-Length",
  KEY: "Idempotency-Key",
  DIGEST: "X-Payload-Digest",
  IP: "CF-Connecting-IP",
  REPORT: "X-Agent-Kit-Report",
  MESSAGE_ID: "Message-ID",
  DATE: "Date",
  SUBJECT: "Subject",
  RETRY_AFTER: "Retry-After",
  ALLOW: "Allow",
});
const Status = Object.freeze({
  OK: 200,
  ACCEPTED: 202,
  BAD_REQUEST: 400,
  NOT_FOUND: 404,
  METHOD: 405,
  CONFLICT: 409,
  TOO_LARGE: 413,
  TYPE: 415,
  LIMITED: 429,
  INTERNAL: 500,
  BAD_GATEWAY: 502,
});
const Answer = Object.freeze({ ACCEPTED: "accepted", PENDING: "pending" });

const SECOND = 1000;
const HOUR = 60 * 60 * SECOND;
const DAY = 24 * HOUR;
// Longer than a slow send takes: a retry inside it is told to wait, not mailed a second time.
const MAIL_LEASE = 15 * 60 * SECOND;
const PER_IP_PER_HOUR = 5;
const PER_DAY = 100;
const MARK_TRIES = 3;

const MIB = 1024 * 1024;
const BODY_LIMIT = 12 * MIB;
const MAX_FILES = 5;
const MAX_TOTAL_BYTES = 8 * MIB;

const SCHEMA = 1;
const ID = /^AK-\d{8}-[A-Z2-7]{10}$/;
const FILE_NAME = /^[A-Za-z0-9._-]{1,200}$/;
const DOTS_ONLY = /^\.+$/;
const MEDIA_TYPE = /^[A-Za-z0-9.+-]{1,100}\/[A-Za-z0-9.+-]{1,100}$/;
const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/;
const BASE64_GROUP = 4;
const CONTROL = /[\p{Cc}\p{Zl}\p{Zp}]/u;
const TITLE_MAX = 1000;
const SUBJECT_MAX = 1200;
const FIELD_MAX = 200;
const IMPACTS = Object.freeze(new Set(["blocks", "major", "minor"]));
const REPORT_KEYS = Object.freeze(["schema", "id", "subject", "body", "summary", "attachments"]);
const SUMMARY_KEYS = Object.freeze(["title", "impact", "version", "platform", "provider"]);
const ATTACHMENT_KEYS = Object.freeze(["name", "type", "sha256", "content_base64"]);

const MAIL_PREFIX = "EM-";
const MAIL_ID_LENGTH = 16;
const BY_MAIL_TITLE = "Report by email";

const Fail = Object.freeze({
  NOT_FOUND: "not found",
  METHOD: "method not allowed",
  TYPE: "content type must be application/json",
  TOO_LARGE: "payload too large",
  INVALID: "invalid report",
  DIGEST: "digest does not match the body",
  KEY: "idempotency key does not match the id",
  CONFLICT: "id already used for another report",
  LIMITED: "too many reports",
  MAIL: "mail could not be sent",
  INTERNAL: "internal error",
});

const reply = (status, body, headers = {}) =>
  new Response(JSON.stringify(body), { status, headers: { [Header.TYPE]: JSON_TYPE, ...headers } });
const fail = (status, error, headers) => reply(status, { error }, headers);

// Null when the body is over the limit. The declared length is not trusted, the bytes are counted.
async function readLimited(request) {
  if (Number(request.headers.get(Header.LENGTH)) > BODY_LIMIT) return null;
  const chunks = [];
  let size = 0;
  if (request.body) {
    for await (const chunk of request.body) {
      size += chunk.byteLength;
      if (size > BODY_LIMIT) return null;
      chunks.push(chunk);
    }
  }
  const bytes = new Uint8Array(size);
  let at = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, at);
    at += chunk.byteLength;
  }
  return bytes;
}

const hasExactKeys = (value, keys) =>
  value !== null && typeof value === "object" && !Array.isArray(value) &&
  Object.keys(value).length === keys.length && keys.every((k) => Object.hasOwn(value, k));

const isLine = (value, max) => typeof value === "string" && value.length <= max && !CONTROL.test(value);

async function attachmentBytes(a) {
  if (!hasExactKeys(a, ATTACHMENT_KEYS)) return -1;
  if (typeof a.name !== "string" || !FILE_NAME.test(a.name) || DOTS_ONLY.test(a.name)) return -1;
  if (typeof a.type !== "string" || !MEDIA_TYPE.test(a.type)) return -1;
  const data = a.content_base64;
  if (typeof data !== "string" || data.length % BASE64_GROUP !== 0 || !BASE64.test(data)) return -1;
  const bytes = Uint8Array.from(atob(data), (c) => c.charCodeAt(0));
  return (await sha256Hex(bytes)) === a.sha256 ? bytes.length : -1;
}

async function isReport(report) {
  if (!hasExactKeys(report, REPORT_KEYS) || report.schema !== SCHEMA) return false;
  const { id, subject, body, summary, attachments } = report;
  if (typeof id !== "string" || !ID.test(id)) return false;
  if (!isLine(subject, SUBJECT_MAX) || !subject || typeof body !== "string") return false;
  if (!hasExactKeys(summary, SUMMARY_KEYS)) return false;
  if (!isLine(summary.title, TITLE_MAX) || !summary.title.trim() || !IMPACTS.has(summary.impact)) return false;
  if (![summary.version, summary.platform, summary.provider].every((v) => isLine(v, FIELD_MAX))) return false;
  if (!Array.isArray(attachments) || attachments.length > MAX_FILES) return false;
  const names = new Set();
  let total = 0;
  for (const a of attachments) {
    const size = await attachmentBytes(a);
    if (size < 0 || names.has(a.name)) return false;
    names.add(a.name);
    total += size;
  }
  return total <= MAX_TOTAL_BYTES;
}

async function limited(env, ipHash, now) {
  const ip = await store.windowOfIp(env.DB, ipHash, now - HOUR);
  let until = 0;
  if (ip.total >= PER_IP_PER_HOUR) until = ip.oldest + HOUR;
  const everyone = await store.windowOfAll(env.DB, now - DAY);
  if (everyone.total >= PER_DAY) until = Math.max(until, everyone.oldest + DAY);
  const seconds = Math.max(1, Math.ceil((until - now) / SECOND));
  return fail(Status.LIMITED, Fail.LIMITED, { [Header.RETRY_AFTER]: String(seconds) });
}

// The mail is gone at this point, so a database hiccup is retried and never turns into a failure answer.
async function recordSent(env, deps, id) {
  for (let tries = 0; tries < MARK_TRIES; tries += 1) {
    try {
      await store.markMailAccepted(env.DB, id, deps.now());
      return true;
    } catch {
      log("could not record the sent mail", id);
    }
  }
  return false;
}

async function sendReport(env, deps, report) {
  const { id } = report;
  const from = env.REPORTS_FROM;
  const to = env.REPORTS_TO;
  const raw = buildMime({
    from,
    to,
    subject: report.subject,
    body: report.body,
    messageId: [id, domainOf(from)].join(AT),
    reportId: id,
    date: deps.now(),
    attachments: report.attachments,
  });
  await deps.sendEmail({ from, to, raw });
}

async function accept(request, env, ctx, deps) {
  if (new URL(request.url).pathname !== PATH) return fail(Status.NOT_FOUND, Fail.NOT_FOUND);
  if (request.method !== POST) return fail(Status.METHOD, Fail.METHOD, { [Header.ALLOW]: POST });
  const type = (request.headers.get(Header.TYPE) ?? "").split(PARAMETERS)[0].trim().toLowerCase();
  if (type !== JSON_TYPE) return fail(Status.TYPE, Fail.TYPE);
  const bytes = await readLimited(request);
  if (!bytes) return fail(Status.TOO_LARGE, Fail.TOO_LARGE);
  const digest = await sha256Hex(bytes);
  if (request.headers.get(Header.DIGEST) !== digest) return fail(Status.BAD_REQUEST, Fail.DIGEST);
  let report;
  try {
    report = JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    return fail(Status.BAD_REQUEST, Fail.INVALID);
  }
  if (!(await isReport(report))) return fail(Status.BAD_REQUEST, Fail.INVALID);
  const { id } = report;
  if (request.headers.get(Header.KEY) !== id) return fail(Status.BAD_REQUEST, Fail.KEY);
  // A missing setting must not turn into unsalted hashes or a mail to nowhere.
  if (!env.IP_HASH_SALT || !isAddress(env.REPORTS_TO) || !isAddress(env.REPORTS_FROM)) {
    log("service is not configured");
    return fail(Status.INTERNAL, Fail.INTERNAL);
  }

  let row = await store.getReport(env.DB, id);
  if (!row) {
    const now = deps.now();
    const ipHash = await sha256Hex([env.IP_HASH_SALT, request.headers.get(Header.IP) ?? ""].join(NEWLINE));
    const summary = Object.fromEntries(SUMMARY_KEYS.map((k) => [k, report.summary[k]]));
    await store.insertReport(env.DB, {
      id, digest, summary: JSON.stringify(summary), ipHash, now,
      ipSince: now - HOUR, ipMax: PER_IP_PER_HOUR, allSince: now - DAY, allMax: PER_DAY,
    });
    // No row after the insert means the limits refused it; a parallel twin would have left one.
    row = await store.getReport(env.DB, id);
    if (!row) return limited(env, ipHash, now);
  }
  if (row.digest !== digest) return fail(Status.CONFLICT, Fail.CONFLICT);

  const duplicate = () => reply(Status.OK, { id, status: Answer.ACCEPTED, duplicate: true });
  if (row.mail_status === store.MailStatus.ACCEPTED) return duplicate();
  const now = deps.now();
  const lease = now + MAIL_LEASE;
  if (!(await store.claimMail(env.DB, id, digest, now, lease))) {
    row = await store.getReport(env.DB, id);
    if (row.mail_status === store.MailStatus.ACCEPTED) return duplicate();
    return reply(Status.ACCEPTED, { status: Answer.PENDING });
  }
  try {
    await sendReport(env, deps, report);
  } catch {
    log("mail failed", id);
    await store.markMailFailed(env.DB, id, lease);
    return fail(Status.BAD_GATEWAY, Fail.MAIL);
  }
  if (await recordSent(env, deps, id)) ctx.waitUntil(deliverOne(env, deps, id));
  return reply(Status.ACCEPTED, { id, status: Answer.ACCEPTED });
}

export async function handleReport(request, env, ctx, deps) {
  try {
    return await accept(request, env, ctx, deps);
  } catch {
    log("request failed");
    return fail(Status.INTERNAL, Fail.INTERNAL);
  }
}

// A throw here makes the sending server try again later, so a mail is not lost.
export async function handleEmail(message, env, ctx, deps) {
  await message.forward(env.REPORTS_TO);
  const known = message.headers.get(Header.REPORT)?.trim();
  if (known && ID.test(known) && (await store.getReport(env.DB, known))) return;
  const identity = message.headers.get(Header.MESSAGE_ID)?.trim() ||
    [message.from, message.headers.get(Header.DATE), message.headers.get(Header.SUBJECT), message.rawSize].join(NEWLINE);
  const digest = await sha256Hex(identity);
  const id = MAIL_PREFIX + digest.slice(0, MAIL_ID_LENGTH);
  const now = deps.now();
  // Anyone can write to the address, so the notices have a daily cap. The mail is forwarded either way.
  await store.insertByMail(env.DB, {
    id, digest, summary: JSON.stringify({ title: BY_MAIL_TITLE }), now, since: now - DAY, max: PER_DAY,
  });
  ctx.waitUntil(deliverOne(env, deps, id));
}
