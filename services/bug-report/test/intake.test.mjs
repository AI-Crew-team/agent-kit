import test from 'node:test';
import assert from 'node:assert/strict';
import { parseMail } from './helpers/mime.mjs';
import { Status } from './helpers/status.mjs';
import { HOUR, DAY, IP, MINUTE, URL_REPORTS, attachment, makeId, report, sha256, strings, world } from './helpers/world.mjs';

const ATTACHMENT_MARK = 'ATTACHMENT-MARK';
const BODY_MARK = 'BODY-MARK';
const PRIVATE_DOMAIN = 'private.example';
const LOG_NAME = 'run.log';
const SHOT_NAME = 'shot.png';
const PNG_TYPE = 'image/png';
const POST = 'POST';
const WAIT = 'wait';
const YES = 'true';
const MESSAGE_ID_HEADER = 'message-id';
const REPORT_HEADER = 'x-agent-kit-report';
const RETRY_AFTER = 'retry-after';
const PENDING = 'pending';
const ACCEPTED_WORD = 'accepted';
const FILE_NAME = 'a.txt';
const ONE_CHAR = 'x';
const OTHER_TEXT = 'other';
const JSON_TYPE = 'application/json';
const OTHER_ADDRESS = 'other@example.test';
const PLAIN = 'text/plain';
const BIG_NAME = 'big.bin';
const HALF = 'half';
const LATIN1 = 'latin1';
const IMPACT = 'major';
const PROVIDER = 'claude';
const VERSION = 'v9.9.9';
const SECOND_IP = '198.51.100.2';
const THIRD_IP = '192.0.2.200';
const EVERYONE = '@everyone';
const USER_MENTION = '<@123456>';
const CHANNEL_MENTION = '<#1>';
const BOLD = '**bold**';
const LINK = '[link](https://evil.example)';
const BACKSLASH = /\\/g;
const CARRIAGE = /\r/g;
const FROM_BREAK = /[\r\n]+.*/s;
const FORBIDDEN_HEADER = /^(bcc|x-evil):/im;
const INJECTED = /^bcc: evil/im;
const Z_RUN = /z+/g;
const LONG_TITLE = 300;
const TITLE_CUT = 120;
const MAIL_DELAY = 100;
const SETTLE_DELAY = 50;
const NOT_TEXT = 7;
const TWO = 2;
const SLOW_SEND_MINUTES = 10;
const ANGLE = '<';
const LINE_FEED = '\n';
const HEADER_END = '\r\n\r\n';
const Z = 'z';
const PNG_BYTES = Object.freeze([137, 80, 78, 71, 0, 1, 2, 255]);
const MAIL_DOMAIN = '@mail.example.test>';
const IP_BLOCK = '198.51.100.';
const BAD_IDS = Object.freeze(['AK-20261228-short', 'XX-20261228-ABCDEFGHIJ', 'AK-20261228-ABCDEFGHI1']);
const PARENT = '/..';
const NOT_AN_OBJECT = '[1]';
const BAD_NAMES = Object.freeze(['../a', 'a/b', 'a b', 'a"b', 'a\r\nBcc: x@example.test', '']);
const FILE_STEM = 'f';
const FILL_BYTE = 120;

const PER_IP_PER_HOUR = 5;
const PER_DAY = MAIL_DELAY;
const MAX_FILES = 5;
const MEGABYTE = 1024 * 1024;
const OVER_TOTAL_BYTES = 8.5 * MEGABYTE;
const OVER_BODY_BYTES = 14 * MEGABYTE;
const STREAM_CHUNKS = MAIL_DELAY;
const STREAM_STOPS_BY = 20;

test('a valid report gives one mail with its attachments and one Discord message without private material', async () => {
  const w = world();
  const log = attachment(LOG_NAME, 'ATTACHMENT-MARK line\n');
  const shot = attachment(SHOT_NAME, Buffer.from(PNG_BYTES), PNG_TYPE);
  const payload = report({ attachments: [log, shot] });
  const res = await w.send(payload);
  assert.equal(res.status, Status.ACCEPTED);
  assert.deepEqual(res.json, { id: payload.id, status: ACCEPTED_WORD });

  assert.equal(w.mails.length, 1);
  const [sent] = w.mails;
  assert.equal(sent.to, w.env.REPORTS_TO);
  assert.equal(sent.from, w.env.REPORTS_FROM);
  const mail = parseMail(sent.raw);
  assert.equal(mail.headers.subject, payload.subject);
  assert.ok(mail.headers.to.includes(w.env.REPORTS_TO));
  assert.equal(mail.headers[MESSAGE_ID_HEADER], ANGLE + payload.id + MAIL_DOMAIN);
  assert.equal(mail.headers[REPORT_HEADER], payload.id);
  assert.deepEqual(mail.leaves.filter((l) => l.filename).map((l) => [l.filename, l.sha256]), [[log.name, log.sha256], [shot.name, shot.sha256]]);
  const text = mail.leaves.find((l) => !l.filename).text.replace(CARRIAGE, '');
  assert.equal(text.trimEnd(), payload.body.trimEnd());

  assert.equal(w.posts.length, 1);
  const [post] = w.posts;
  assert.equal(post.method, POST);
  assert.ok(post.url.startsWith(w.env.DISCORD_WEBHOOK_URL));
  assert.equal(new URL(post.url).searchParams.get(WAIT), YES);
  const message = JSON.parse(post.body);
  assert.deepEqual(message.allowed_mentions, { parse: [] });
  const shown = strings(message).join(LINE_FEED).replace(BACKSLASH, '');
  for (const want of ['Guard blocks a commit', IMPACT, VERSION, 'Linux 7.0', PROVIDER, payload.id, `${w.env.MAIL_LINK_BASE}${payload.id}`]) {
    assert.ok(shown.includes(want), `Discord lacks ${want}: ${shown}`);
  }
  for (const secret of [BODY_MARK, PRIVATE_DOMAIN, LOG_NAME, SHOT_NAME, ATTACHMENT_MARK, log.content_base64, w.env.REPORTS_TO]) {
    assert.ok(!post.body.includes(secret), `Discord has ${secret}`);
  }

  const stored = w.env.DB.dump();
  for (const kept of [BODY_MARK, ATTACHMENT_MARK, log.content_base64, IP]) assert.ok(!stored.includes(kept), `the database keeps ${kept}`);
});

test('a report without attachments is accepted', async () => {
  const w = world();
  assert.equal((await w.send(report())).status, Status.ACCEPTED);
  assert.equal(parseMail(w.mails[0].raw).leaves.filter((l) => l.filename).length, 0);
});

test('parallel duplicates send one mail and one notice', async () => {
  const w = world();
  w.mail = () => new Promise((resolve) => setTimeout(resolve, MAIL_DELAY));
  const payload = report();
  const both = await Promise.all([w.handle(w.request(payload)), w.handle(w.request(payload))]);
  const answers = await Promise.all(both.map((r) => r.json()));
  await w.settle();
  assert.deepEqual(both.map((r) => r.status), [Status.ACCEPTED, Status.ACCEPTED]);
  assert.deepEqual(answers.map((a) => a.status).sort(), [ACCEPTED_WORD, PENDING]);
  assert.equal(w.mails.length, 1);
  assert.equal(w.posts.length, 1);
});

test('a retry after acceptance is a duplicate, another body under the same ID a conflict', async () => {
  const w = world();
  const payload = report();
  await w.send(payload);
  const again = await w.send(payload);
  assert.equal(again.status, Status.OK);
  assert.deepEqual(again.json, { id: payload.id, status: ACCEPTED_WORD, duplicate: true });
  const other = await w.send({ ...payload, body: 'something else\n' });
  assert.equal(other.status, Status.CONFLICT);
  assert.equal(w.mails.length, 1);
  assert.equal(w.posts.length, 1);
});

test('a mail failure answers Status.GATEWAY and a retry sends', async () => {
  const w = world();
  let fail = true;
  w.mail = async () => { if (fail) throw new Error('mail is down'); };
  const payload = report();
  assert.equal((await w.send(payload)).status, Status.GATEWAY);
  await w.tick(HOUR);
  assert.equal(w.posts.length, 0, 'no notice for a mail that did not go');
  fail = false;
  const retry = await w.send(payload);
  assert.equal(retry.status, Status.ACCEPTED);
  assert.equal(retry.json.status, ACCEPTED_WORD);
  assert.equal(w.mails.length, 1);
  assert.equal(w.posts.length, 1);
});

test('a send that never ended is claimed again after the lease', async () => {
  const w = world();
  w.mail = () => new Promise(() => {});
  const payload = report();
  w.handle(w.request(payload));
  await new Promise((resolve) => setTimeout(resolve, SETTLE_DELAY));
  w.mail = async () => {};
  w.clock += SLOW_SEND_MINUTES * MINUTE;
  assert.deepEqual((await w.send(payload)).json, { status: PENDING });
  w.clock += SLOW_SEND_MINUTES * MINUTE;
  assert.equal((await w.send(payload)).json.status, ACCEPTED_WORD);
  assert.equal(w.mails.length, 1);
});

test('five new reports an hour from one address; a retry of a known one does not count', async () => {
  const w = world();
  const first = report();
  assert.equal((await w.send(first)).status, Status.ACCEPTED);
  for (let i = 1; i < PER_IP_PER_HOUR; i += 1) assert.equal((await w.send(report())).status, Status.ACCEPTED);
  const over = await w.send(report());
  assert.equal(over.status, Status.LIMITED);
  assert.ok(Number(over.headers.get(RETRY_AFTER)) > 0, 'no Retry-After');
  assert.equal((await w.send(first)).status, Status.OK);
  assert.equal((await w.send(report(), { 'cf-connecting-ip': SECOND_IP })).status, Status.ACCEPTED);
  assert.equal(w.mails.length, PER_IP_PER_HOUR + 1);
  w.clock += HOUR + MINUTE;
  assert.equal((await w.send(report())).status, Status.ACCEPTED);
  assert.ok(!w.env.DB.dump().includes(IP), 'the raw address is stored');
});

test('a hundred new reports a day in all', async () => {
  const w = world();
  for (let i = 0; i < PER_DAY; i += 1) {
    assert.equal((await w.send(report(), { 'cf-connecting-ip': IP_BLOCK + i })).status, Status.ACCEPTED, `report ${i + 1}`);
  }
  const over = await w.send(report(), { 'cf-connecting-ip': THIRD_IP });
  assert.equal(over.status, Status.LIMITED);
  assert.ok(Number(over.headers.get(RETRY_AFTER)) > 0);
  w.clock += DAY + MINUTE;
  assert.equal((await w.send(report(), { 'cf-connecting-ip': THIRD_IP })).status, Status.ACCEPTED);
});

const refused = async (name, payload, statuses = [Status.BAD], headers = {}) => {
  const w = world();
  const res = await w.send(payload, headers);
  assert.ok(statuses.includes(res.status), `${name}: status ${res.status}, want ${statuses}`);
  assert.equal(w.mails.length, 0, `${name}: a mail went out`);
  assert.equal(w.posts.length, 0, `${name}: a notice went out`);
};

test('the schema is strict', async () => {
  const file = attachment(FILE_NAME, ONE_CHAR);
  const base = report();
  await refused('a recipient in the request', { ...base, to: OTHER_ADDRESS });
  await refused('unknown top key', { ...base, extra: 1 });
  await refused('unknown summary key', { ...base, summary: { ...base.summary, extra: ONE_CHAR } });
  await refused('unknown attachment key', { ...base, attachments: [{ ...file, extra: ONE_CHAR }] });
  await refused('missing body', { ...base, body: undefined });
  await refused('wrong schema number', { ...base, schema: TWO });
  await refused('body not text', { ...base, body: NOT_TEXT });
  for (const id of [...BAD_IDS, makeId() + PARENT]) {
    await refused(`bad id ${id}`, report({ id }));
  }
  await refused('not JSON', 'not json');
  await refused('JSON that is not an object', NOT_AN_OBJECT);
});

test('headers, digests, hashes, names, count and total are checked', async () => {
  const base = report();
  const file = attachment(FILE_NAME, ONE_CHAR);
  await refused('other Idempotency-Key', base, [Status.BAD], { 'idempotency-key': makeId() });
  await refused('other digest', base, [Status.BAD], { 'x-payload-digest': sha256(OTHER_TEXT) });
  await refused('wrong content type', base, [Status.BAD, Status.TYPE], { 'content-type': PLAIN });
  await refused('wrong attachment hash', report({ attachments: [{ ...file, sha256: sha256(OTHER_TEXT) }] }));
  for (const name of BAD_NAMES) {
    await refused(`name ${JSON.stringify(name)}`, report({ attachments: [{ ...file, name }] }));
  }
  await refused('too many files', report({ attachments: Array.from({ length: MAX_FILES + 1 }, (_, i) => attachment(FILE_STEM + i, ONE_CHAR)) }));
  await refused('files too large in all', report({ attachments: [attachment(BIG_NAME, Buffer.alloc(OVER_TOTAL_BYTES, 1))] }));
});

test('the body limit is checked while reading', async () => {
  await refused('large body', report({ body: ONE_CHAR.repeat(OVER_BODY_BYTES) }), [Status.TOO_LARGE]);
  const w = world();
  let pulled = 0;
  const stream = new ReadableStream({
    pull(controller) {
      pulled += 1;
      if (pulled > STREAM_CHUNKS) controller.close();
      else controller.enqueue(new Uint8Array(MEGABYTE).fill(FILL_BYTE));
    },
  });
  const res = await w.handle(new Request(URL_REPORTS, {
    method: POST,
    headers: { 'content-type': JSON_TYPE, 'idempotency-key': makeId(), 'x-payload-digest': sha256(''), 'cf-connecting-ip': IP },
    body: stream,
    duplex: HALF,
  }));
  assert.equal(res.status, Status.TOO_LARGE);
  assert.ok(pulled < STREAM_STOPS_BY, `read ${pulled} MB of a body over the limit`);
  assert.equal(w.mails.length, 0);
});

test('CR and LF never reach a mail header', async () => {
  const id = makeId();
  const cases = [
    report({ subject: 'Hello\r\nBcc: evil@example.test' }),
    report({ subject: 'Hello\nX-Evil: 1' }),
    report({ id: `${id}\r\nBcc: evil@example.test` }),
    report({ attachments: [{ ...attachment(FILE_NAME, ONE_CHAR), type: 'text/plain\r\nBcc: evil@example.test' }] }),
    report({ summary: { ...report().summary, title: 'T\r\nBcc: evil@example.test' } }),
  ];
  for (const payload of cases) {
    const w = world();
    const res = await w.send(payload, { 'idempotency-key': payload.id.replace(FROM_BREAK, '') });
    if (res.status >= Status.BAD) {
      assert.equal(w.mails.length, 0);
      continue;
    }
    for (const { raw, to } of w.mails) {
      assert.equal(to, w.env.REPORTS_TO);
      const head = raw.toString(LATIN1).split(HEADER_END)[0];
      assert.doesNotMatch(head, FORBIDDEN_HEADER);
      assert.doesNotMatch(raw.toString(LATIN1), INJECTED);
    }
  }
});

test('mentions and markdown in the title do nothing in Discord, and a long title is cut', async () => {
  const w = world();
  const title = '@everyone <@123456> <#1> **bold** [link](https://evil.example)';
  await w.send(report({ summary: { ...report().summary, title } }));
  const message = JSON.parse(w.posts[0].body);
  const shown = strings(message).join(LINE_FEED);
  assert.deepEqual(message.allowed_mentions, { parse: [] });
  for (const raw of [EVERYONE, USER_MENTION, CHANNEL_MENTION, BOLD, LINK]) {
    assert.ok(!shown.includes(raw), `Discord gets ${raw} unchanged: ${shown}`);
  }
  const long = world();
  await long.send(report({ summary: { ...report().summary, title: Z.repeat(LONG_TITLE) } }));
  const longest = Math.max(...strings(JSON.parse(long.posts[0].body)).join(LINE_FEED).match(Z_RUN).map((s) => s.length));
  assert.ok(longest <= TITLE_CUT, `the title has ${longest} characters`);
});
