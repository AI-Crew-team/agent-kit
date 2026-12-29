// One throwaway service: a D1 database, a clock, a mail box and a Discord that can be told to fail.
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { handleReport } from '../../src/intake.js';
import { deliverPending } from '../../src/notify.js';
import { makeEnv } from './d1.mjs';

const SHA256 = 'sha256';
const HEX_TEXT = 'hex';
const BASE64 = 'base64';
const PLAIN = 'text/plain';
const VERSION = 'v9.9.9';
const PROVIDER = 'claude';
const IMPACT = 'major';
const MESSAGE_ID = 'message';
const POST = 'POST';
const JSON_TYPE = 'application/json';
const ID_PREFIX = 'AK-20261228-';

export const SCHEMA = fileURLToPath(new URL('../../schema.sql', import.meta.url));
export const SECOND = 1000;
export const MINUTE = 60 * SECOND;
export const HOUR = 60 * MINUTE;
export const DAY = 24 * HOUR;
export const URL_REPORTS = 'https://reports.example.test/v1/reports';
export const IP = '203.0.113.7';
const START = Date.UTC(2026, 11, 28, 10);
const ID_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const ID_CHARS = 10;

export const sha256 = (data) => createHash(SHA256).update(data).digest(HEX_TEXT);

let serial = 0;
export function makeId() {
  serial += 1;
  let n = serial;
  let tail = '';
  for (let i = 0; i < ID_CHARS; i += 1) {
    tail = ID_ALPHABET[n % ID_ALPHABET.length] + tail;
    n = Math.floor(n / ID_ALPHABET.length);
  }
  return ID_PREFIX + tail;
}

export function attachment(name, data, type = PLAIN) {
  const bytes = Buffer.from(data);
  return { name, type, sha256: sha256(bytes), content_base64: bytes.toString(BASE64) };
}

export function report(over = {}) {
  const id = over.id ?? makeId();
  return {
    schema: 1,
    id,
    subject: `[agent-kit] Guard blocks a commit (${id})`,
    body: 'Steps: BODY-MARK run a commit\nContact: someone@private.example\nActual: exit 1\n',
    summary: { title: 'Guard blocks a commit', impact: IMPACT, version: VERSION, platform: 'Linux 7.0', provider: PROVIDER },
    attachments: [],
    ...over,
  };
}

export function world() {
  const env = makeEnv(SCHEMA);
  const w = {
    env,
    clock: START,
    mails: [],
    alerts: [],
    posts: [],
    waiting: [],
    mail: async () => {},
    discord: async () => Response.json({ id: MESSAGE_ID }),
  };
  w.deps = {
    now: () => w.clock,
    sendEmail: async (message) => {
      await w.mail(message);
      const raw = Buffer.from(await new Response(message.raw).arrayBuffer());
      (message.to === env.ALERT_TO ? w.alerts : w.mails).push({ from: message.from, to: message.to, raw });
    },
    fetch: async (url, init) => {
      w.posts.push({ url: String(url), method: init?.method, body: String(init?.body) });
      return w.discord(url, init);
    },
  };
  w.ctx = { waitUntil: (promise) => w.waiting.push(promise) };
  w.settle = async () => {
    while (w.waiting.length) await Promise.all(w.waiting.splice(0));
  };
  w.request = (body, headers = {}) => {
    const text = typeof body === 'string' ? body : JSON.stringify(body);
    const id = typeof body === 'string' ? undefined : body.id;
    return new Request(URL_REPORTS, {
      method: POST,
      headers: {
        'content-type': JSON_TYPE,
        'idempotency-key': String(id),
        'x-payload-digest': sha256(text),
        'cf-connecting-ip': IP,
        ...headers,
      },
      body: text,
    });
  };
  w.handle = (request) => handleReport(request, env, w.ctx, w.deps);
  // send one payload and let the background work finish
  w.send = async (body, headers) => {
    const response = await w.handle(w.request(body, headers));
    const json = await response.clone().json().catch(() => null);
    await w.settle();
    return { status: response.status, headers: response.headers, json };
  };
  w.tick = async (ms) => {
    w.clock += ms;
    await deliverPending(env, w.deps);
    await w.settle();
  };
  return w;
}

// every string inside a Discord message, so a test does not depend on content against embeds
export function strings(value) {
  if (typeof value === 'string') return [value];
  if (value && typeof value === 'object') return Object.values(value).flatMap(strings);
  return [];
}
