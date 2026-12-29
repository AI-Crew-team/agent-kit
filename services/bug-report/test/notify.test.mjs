import test from 'node:test';
import assert from 'node:assert/strict';
import { buildMessage } from '../src/discord.js';
import worker from '../src/worker.js';
import { parseMail } from './helpers/mime.mjs';
import { Status } from './helpers/status.mjs';
import { DAY, HOUR, MINUTE, SECOND, URL_REPORTS, report, sha256, strings, world } from './helpers/world.mjs';

const DOWN = 'down';
const MESSAGE_ID = 'message';
const HERE = '@here';
const BODY_MARK = 'BODY-MARK';
const ACCEPTED_WORD = 'accepted';
const GET = 'GET';
const PUT = 'PUT';
const POST = 'POST';
const SLOW = 'slow';
const RETRY_AFTER = 'retry-after';
const SENDER = 'SENDER-MARK@private.example';
const SUBJECT_MARK = 'SUBJECT-MARK';
const SENDER_MARK = 'SENDER-MARK';
const PRIVATE_DOMAIN = 'private.example';
const MESSAGE_ID_HEADER = 'message-id';
const REPORT_HEADER = 'x-agent-kit-report';
const FIRST_MAIL_ID = '<abc123@mail.private.example>';
const OTHER_MAIL_ID = '<x@private.example>';
const BACKSLASH = /\\/g;
const INBOX = 'reports@example.test';
const MARGIN_SECONDS = 30;
const PAST_SECONDS = 31;
const POST_DELAY = 100;
const TWICE = 2;
const THRICE = 3;
const ROOT_URL = 'https://reports.example.test/';
const DEEP_URL = 'https://reports.example.test/v1/reports/x';
const SOME_ID = 'AK-20261228-AAAAAAAAAA';
const EMAIL_PREFIX = 'EM-';
const CRLF = '\r\n';
const LINE_FEED = '\n';
const HOUR_IN_SECONDS = '3600';

const FIRST_BACKOFF = 5 * MINUTE;
const RECORD_POSTED = 'UPDATE reports SET discord_status = ? WHERE id = ?';
const ATTEMPTS_BEFORE_ALERT = 6;
const EMAIL_ID_HEX = 16;
const down = async () => new Response(DOWN, { status: Status.SERVER });
const up = async () => Response.json({ id: MESSAGE_ID });

test('a Discord outage never touches the client answer or the mail, retries with backoff and alerts once', async () => {
  const w = world();
  w.discord = down;
  const payload = report();
  const res = await w.send(payload);
  assert.equal(res.status, Status.ACCEPTED);
  assert.equal(res.json.status, ACCEPTED_WORD);
  assert.equal(w.posts.length, 1);
  assert.deepEqual((await w.send(payload)).json, { id: payload.id, status: ACCEPTED_WORD, duplicate: true });
  await w.tick(0);
  assert.equal(w.posts.length, 1, 'retried at once');

  let attempts = 1;
  for (let wait = FIRST_BACKOFF; attempts < ATTEMPTS_BEFORE_ALERT; wait *= TWICE) {
    assert.equal(w.alerts.length, 0, `alert after ${attempts} attempts`);
    await w.tick(wait - MARGIN_SECONDS * SECOND);
    assert.equal(w.posts.length, attempts, `attempt ${attempts + 1} came before ${wait / MINUTE} minutes`);
    await w.tick(PAST_SECONDS * SECOND);
    attempts += 1;
    assert.equal(w.posts.length, attempts, `attempt ${attempts} did not come after ${wait / MINUTE} minutes`);
  }
  assert.equal(w.alerts.length, 1, 'one alert after six attempts');
  assert.equal(w.alerts[0].to, w.env.ALERT_TO);
  assert.ok(!w.alerts[0].raw.toString().includes(BODY_MARK));

  await w.tick(DAY - HOUR);
  assert.equal(w.posts.length, attempts, 'retries daily, not sooner');
  await w.tick(HOUR + MINUTE);
  assert.equal(w.posts.length, attempts + 1);
  await w.tick(DAY + MINUTE);
  assert.equal(w.posts.length, attempts + TWICE);
  assert.equal(w.alerts.length, 1, 'alerted again');
  w.discord = up;
  await w.tick(DAY + MINUTE);
  await w.tick(DAY + MINUTE);
  assert.equal(w.posts.length, attempts + THRICE, 'posts again after success');
  assert.equal(w.mails.length, 1, 'a second mail');
});

test('a network error is a failed attempt, not a failed report', async () => {
  const w = world();
  w.discord = async () => { throw new TypeError('fetch failed'); };
  assert.equal((await w.send(report())).status, Status.ACCEPTED);
  w.discord = up;
  await w.tick(FIRST_BACKOFF + SECOND);
  assert.equal(w.posts.length, TWICE);
});

test('a notice whose record fails once is not posted again', async () => {
  const w = world();
  const prepare = w.env.DB.prepare.bind(w.env.DB);
  let failures = 0;
  w.env.DB.prepare = (sql) => {
    if (sql === RECORD_POSTED && failures === 0) {
      failures += 1;
      throw new Error('database is busy');
    }
    return prepare(sql);
  };
  await w.send(report());
  assert.equal(failures, 1, 'the record was never tried');
  await w.tick(HOUR);
  assert.equal(w.posts.length, 1);
});

test('Retry-After is honoured', async () => {
  const w = world();
  w.discord = async () => new Response(SLOW, { status: Status.LIMITED, headers: { [RETRY_AFTER]: HOUR_IN_SECONDS } });
  await w.send(report());
  w.discord = up;
  await w.tick(HOUR - MINUTE);
  assert.equal(w.posts.length, 1);
  await w.tick(MINUTE + SECOND);
  assert.equal(w.posts.length, TWICE);
});

test('two delivery runs at once post once', async () => {
  const w = world();
  w.discord = down;
  await w.send(report());
  w.discord = () => new Promise((resolve) => setTimeout(() => resolve(Response.json({})), POST_DELAY));
  w.clock += FIRST_BACKOFF + SECOND;
  await Promise.all([w.tick(0), w.tick(0)]);
  assert.equal(w.posts.length, TWICE);
});

test('buildMessage allows no mentions', () => {
  const w = world();
  const message = buildMessage({ ...report().summary, title: HERE }, SOME_ID, w.env);
  assert.deepEqual(message.allowed_mentions, { parse: [] });
  assert.ok(!strings(message).join(LINE_FEED).includes(HERE));
});

// the worker builds its own deps: these tests put a fake Discord in place of the global fetch
async function withFetch(w, run) {
  const real = globalThis.fetch;
  globalThis.fetch = w.deps.fetch;
  try { await run(); } finally { globalThis.fetch = real; }
}

test('the worker takes POST /v1/reports only', async () => {
  const w = world();
  const status = async (method, url) => (await worker.fetch(new Request(url, { method }), w.env, w.ctx)).status;
  assert.equal(await status(GET, URL_REPORTS), Status.METHOD);
  assert.equal(await status(PUT, URL_REPORTS), Status.METHOD);
  assert.equal(await status(POST, ROOT_URL), Status.NOT_FOUND);
  assert.equal(await status(GET, DEEP_URL), Status.NOT_FOUND);
});

test('the scheduled run delivers what failed', async () => {
  const w = world();
  w.clock = Date.now() - DAY;
  w.discord = down;
  await w.send(report());
  w.discord = up;
  await withFetch(w, async () => {
    await worker.scheduled({ cron: '*/5 * * * *', scheduledTime: Date.now() }, w.env, w.ctx);
    await w.settle();
  });
  assert.equal(w.posts.length, TWICE);
});

function inbound(headers) {
  const forwarded = [];
  const all = { from: SENDER, subject: SUBJECT_MARK, ...headers };
  const raw = `${Object.entries(all).map(([k, v]) => `${k}: ${v}`).join(CRLF)}${CRLF}${CRLF}${BODY_MARK}${CRLF}`;
  return {
    forwarded,
    from: SENDER,
    to: INBOX,
    headers: new Headers(all),
    raw: new Response(raw).body,
    rawSize: raw.length,
    forward: async (to) => { forwarded.push(to); },
    setReject() {},
  };
}

test('a mail written by hand is forwarded and announced once, without subject or sender', async () => {
  const w = world();
  const messageId = FIRST_MAIL_ID;
  const first = inbound({ [MESSAGE_ID_HEADER]: messageId });
  const second = inbound({ [MESSAGE_ID_HEADER]: messageId });
  await withFetch(w, async () => {
    for (const message of [first, second]) {
      await worker.email(message, w.env, w.ctx);
      await w.settle();
    }
  });
  assert.deepEqual(first.forwarded, [w.env.REPORTS_TO]);
  assert.equal(w.posts.length, 1, 'one notice for one Message-ID');
  const shown = strings(JSON.parse(w.posts[0].body)).join(LINE_FEED).replace(BACKSLASH, '');
  assert.ok(shown.includes('Report by email'), shown);
  assert.ok(shown.includes(EMAIL_PREFIX + sha256(messageId).slice(0, EMAIL_ID_HEX)), shown);
  for (const secret of [SENDER_MARK, SUBJECT_MARK, BODY_MARK, PRIVATE_DOMAIN]) assert.ok(!w.posts[0].body.includes(secret), `Discord has ${secret}`);
});

test('a Discord outage does not stop the forward', async () => {
  const w = world();
  w.discord = down;
  const message = inbound({ [MESSAGE_ID_HEADER]: OTHER_MAIL_ID });
  await withFetch(w, async () => {
    await worker.email(message, w.env, w.ctx);
    await w.settle();
  });
  assert.deepEqual(message.forwarded, [w.env.REPORTS_TO]);
});

test('the mail of a known report is forwarded with no second notice', async () => {
  const w = world();
  const payload = report();
  await w.send(payload);
  const sent = parseMail(w.mails[0].raw);
  const message = inbound({ [MESSAGE_ID_HEADER]: sent.headers[MESSAGE_ID_HEADER], [REPORT_HEADER]: payload.id });
  await withFetch(w, async () => {
    await worker.email(message, w.env, w.ctx);
    await w.settle();
  });
  assert.deepEqual(message.forwarded, [w.env.REPORTS_TO]);
  assert.equal(w.posts.length, 1);
});
