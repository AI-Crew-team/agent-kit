// Shared reader for the transcript reports (skill-usage, tool-errors, repeats, check-history). Read-only; Node built-ins only.
// Finds <profile>/projects/*/*.jsonl (main) and <profile>/projects/*/*/subagents/*.jsonl (subagent), scans them in
// chunks, and parses only the lines that hold one of the substrings the caller asks for.
import { closeSync, existsSync, openSync, readdirSync, readSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

export const EXIT_USAGE = 2;
export const ARGV_START = 2;
export const ArgKind = Object.freeze({ INT: 'int', STRING: 'string' });
const DEFAULT_KEY = 'def';
const HELP_FLAGS = Object.freeze(new Set(['-h', '--help']));
const FLAG_PREFIX = '--';
const FLAG_VALUE_SEP = '=';
const WHOLE_NUMBER = /^\d+$/;
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;
const DEFAULT_PROFILE_DIR = '.claude';
const PROJECTS_DIR = 'projects';
const SUBAGENTS_DIR = 'subagents';
const JSONL_EXT = '.jsonl';
const READ_MODE = 'r';
const NEWLINE_BYTE = 10;
const NEWLINE = '\n';
const SPACE = ' ';
const COLUMN_GAP = '  ';
const ENCODING = 'utf8';
const GROWTH_FACTOR = 2;
const MAX_SHARED_BUFFER = 1 << 28;
const API_REQUEST_TYPE = 'api-request';
const SECRET_RUN = /[A-Za-z0-9_\-+/=]{24,}/g;
const MASK = '<masked>';
const HEREDOC = /(?<!<)<<-?\s*(["']?)([A-Za-z_]\w*)\1/g;
const HEREDOC_TAG_GROUP = 2;
export const Align = Object.freeze({ LEFT: 'l', RIGHT: 'r' });
export const RecordType = Object.freeze({ ASSISTANT: 'assistant', USER: 'user' });
export const BlockType = Object.freeze({ TOOL_USE: 'tool_use', TOOL_RESULT: 'tool_result' });
export const Tool = Object.freeze({ BASH: 'Bash', SKILL: 'Skill' });
export const MIDNIGHT_UTC = 'T00:00:00Z';
const DAYS_PER_WEEK = 7;
const SUNDAY_TO_MONDAY_SHIFT = 6;
const MONDAY_TO_THURSDAY = 3;
export const MS_PER_DAY = 864e5;
const WEEK_SEP = '-W';
const WEEK_DIGITS = 2;
const ZERO_PAD = '0';
const ISO_DATE_LENGTH = 10;

export const die = (name, msg) => { console.error(`${name}: ${msg}`); process.exit(EXIT_USAGE); };

// --- arguments ----------------------------------------------------------------------------------------------------
// spec: { name, usage (help text), flags: { 'top': { kind: 'int', def: 20 }, 'ignore': { kind: 'string' } } }
// Common flags --profile, --since and -h/--help are added here. Returns the parsed values by flag name.
export function parseArgs(spec, argv) {
  const flags = {
    profile: { kind: ArgKind.STRING },
    since: { kind: ArgKind.STRING },
    ...spec.flags,
  };
  const out = {};
  for (const [k, f] of Object.entries(flags)) if (DEFAULT_KEY in f) out[k] = f.def;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (HELP_FLAGS.has(a)) { console.log(spec.usage); process.exit(0); }
    if (!a.startsWith(FLAG_PREFIX)) die(spec.name, `unknown argument: ${a} (try --help)`);
    const eq = a.indexOf(FLAG_VALUE_SEP);
    const k = eq < 0 ? a.slice(FLAG_PREFIX.length) : a.slice(FLAG_PREFIX.length, eq);
    const f = flags[k];
    if (!f) die(spec.name, `unknown argument: ${a} (try --help)`);
    let v;
    if (eq >= 0) v = a.slice(eq + 1);
    else if (i + 1 < argv.length) v = argv[++i];
    else die(spec.name, `${a} needs a value`);
    if (f.kind === ArgKind.INT) {
      if (!WHOLE_NUMBER.test(v)) die(spec.name, `${a} needs a whole number, got: ${v}`);
      v = Number(v);
    }
    out[k] = v;
  }
  if (out.since !== undefined) {
    const t = ISO_DATE.test(out.since) ? Date.parse(`${out.since}${MIDNIGHT_UTC}`) : NaN;
    if (Number.isNaN(t)) die(spec.name, `--since needs a date as YYYY-MM-DD, got: ${out.since}`);
    out.sinceMs = t;
  }
  out.profile = out.profile ?? process.env.CLAUDE_CONFIG_DIR ?? join(homedir(), DEFAULT_PROFILE_DIR);
  return out;
}

// --- files --------------------------------------------------------------------------------------------------------
// Main files first, then subagent files, so a line seen in both is counted for the main session. A subagent file
// belongs to its parent session.
export function listFiles(profile, sinceMs, name) {
  if (!existsSync(profile)) die(name, `no such profile folder: ${profile}`);
  const root = join(profile, PROJECTS_DIR);
  const main = [], sub = [];
  const dirs = (p) => { try { return readdirSync(p, { withFileTypes: true }); } catch { return []; } };
  for (const proj of dirs(root)) {
    if (!proj.isDirectory()) continue;
    const pdir = join(root, proj.name);
    for (const e of dirs(pdir)) {
      if (e.isFile() && e.name.endsWith(JSONL_EXT)) {
        main.push({ path: join(pdir, e.name), folder: proj.name, session: e.name.slice(0, -JSONL_EXT.length) });
      } else if (e.isDirectory()) {
        for (const s of dirs(join(pdir, e.name, SUBAGENTS_DIR))) {
          if (s.isFile() && s.name.endsWith(JSONL_EXT)) {
            sub.push({ path: join(pdir, e.name, SUBAGENTS_DIR, s.name), folder: proj.name, session: e.name });
          }
        }
      }
    }
  }
  const keep = (f) => { try { return sinceMs === undefined || statSync(f.path).mtimeMs >= sinceMs; } catch { return false; } };
  return [...main, ...sub].filter(keep);
}

// --- scanning -----------------------------------------------------------------------------------------------------
const CHUNK = 1 << 24;
let shared = null;   // one read buffer for every file: allocating a fresh one per file costs more than reading small files
const API_REQUEST = Buffer.from(`{"type":"${API_REQUEST_TYPE}`);

// Calls visit(lineText) for each line of the file that contains at least one needle, in file order. Lines of type
// api-request* are skipped without being decoded. The file is read in chunks; only matching lines are decoded.
export function scanFile(path, needles, visit) {
  const nb = needles.map((n) => Buffer.from(n));
  let fd;
  try { fd = openSync(path, READ_MODE); } catch { return; }
  const region = (whole, from, to) => {   // [from, to) holds whole lines; search only that part of the shared buffer
    const buf = whole.subarray(0, to);
    const lines = new Map();
    for (const nd of nb) {
      let p = buf.indexOf(nd, from);
      while (p !== -1 && p < to) {
        const s = p === 0 ? 0 : Math.max(from, buf.lastIndexOf(NEWLINE_BYTE, p - 1) + 1);
        let e = buf.indexOf(NEWLINE_BYTE, p);
        if (e === -1 || e > to) e = to;
        lines.set(s, e);
        p = buf.indexOf(nd, e + 1);
      }
    }
    for (const s of [...lines.keys()].sort((a, b) => a - b)) {
      const e = lines.get(s);
      if (e <= s) continue;
      if (buf.compare(API_REQUEST, 0, API_REQUEST.length, s, Math.min(e, s + API_REQUEST.length)) === 0) continue;
      visit(buf.toString(ENCODING, s, e));
    }
  };
  try {
    let buf = (shared ??= Buffer.allocUnsafe(CHUNK)), have = 0;
    for (;;) {
      if (have === buf.length) { const bigger = Buffer.allocUnsafe(buf.length * GROWTH_FACTOR); buf.copy(bigger, 0, 0, have); buf = bigger; if (buf.length <= MAX_SHARED_BUFFER) shared = buf; }
      const n = readSync(fd, buf, have, buf.length - have, null);
      if (n === 0) { if (have > 0) region(buf, 0, have); break; }
      have += n;
      const nl = buf.lastIndexOf(NEWLINE_BYTE, have - 1);
      if (nl < 0) continue;
      region(buf, 0, nl + 1);
      buf.copy(buf, 0, nl + 1, have);
      have -= nl + 1;
    }
  } finally { closeSync(fd); }
}

// JSON.parse for a scanned line: null when it is not JSON or is an api-request* record.
export function parse(line) {
  let rec;
  try { rec = JSON.parse(line); } catch { return null; }
  if (!rec || typeof rec.type !== 'string' || rec.type.startsWith(API_REQUEST_TYPE)) return null;
  return rec;
}

// The blocks of a message's content array (empty when content is a string or missing).
export const blocks = (rec) => (Array.isArray(rec?.message?.content) ? rec.message.content : []);

// Text of a tool_result block: a string, or the text parts of an array joined by spaces.
export function resultText(block) {
  const c = block?.content;
  if (typeof c === 'string') return c;
  if (Array.isArray(c)) return c.map((p) => (typeof p?.text === 'string' ? p.text : '')).join(SPACE);
  return '';
}

// --- masking ------------------------------------------------------------------------------------------------------
// Any run of 24 or more characters from [A-Za-z0-9_\-+/=] could be a pasted secret.
export const maskSecrets = (s) => s.replace(SECRET_RUN, MASK);

// Replaces each heredoc (`<<EOF` ... `EOF`) by the text onBody(body) returns, in place of the operator; the body and
// its closing line go away. Text after the operator on the same line stays.
export function foldHeredocs(command, onBody) {
  let cmd = command;
  for (let from = 0; ;) {
    const re = new RegExp(HEREDOC);
    re.lastIndex = from;
    const m = re.exec(cmd);
    if (!m) break;
    const opEnd = m.index + m[0].length;
    const nl = cmd.indexOf(NEWLINE, opEnd);
    if (nl < 0) { from = opEnd; continue; }
    const rest = cmd.slice(nl + 1).split(NEWLINE);
    const close = rest.findIndex((l) => l.trim() === m[HEREDOC_TAG_GROUP]);
    const bodyLines = close < 0 ? rest : rest.slice(0, close);
    const after = close < 0 ? '' : rest.slice(close + 1).join(NEWLINE);
    const head = cmd.slice(0, m.index) + onBody(bodyLines.join(NEWLINE)) + cmd.slice(opEnd, nl);
    from = head.length;
    cmd = head + (after ? NEWLINE + after : '');
  }
  return cmd;
}

// --- output -------------------------------------------------------------------------------------------------------
// rows of strings; align is a string of 'l'/'r' per column. The last column is never padded.
export function table(header, rows, align) {
  const all = [header, ...rows];
  const widths = header.map((_, i) => Math.max(...all.map((r) => String(r[i] ?? '').length)));
  return all.map((r) => r.map((c, i) => {
    const s = String(c ?? '');
    if (i === r.length - 1 && align[i] === Align.LEFT) return s;
    return align[i] === Align.RIGHT ? s.padStart(widths[i]) : s.padEnd(widths[i]);
  }).join(COLUMN_GAP).trimEnd()).join(NEWLINE);
}

// ISO week of a timestamp: "2026-W48 (2026-11-23)" with the Monday's date. Null for a bad timestamp.
export function isoWeek(ts) {
  const t = Date.parse(ts);
  if (Number.isNaN(t)) return null;
  const d = new Date(t);
  const day = (d.getUTCDay() + SUNDAY_TO_MONDAY_SHIFT) % DAYS_PER_WEEK;   // Monday = 0
  const monday = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - day));
  const thursday = new Date(monday.getTime() + MONDAY_TO_THURSDAY * MS_PER_DAY);
  const year = thursday.getUTCFullYear();
  const jan1 = Date.UTC(year, 0, 1);
  const week = Math.floor((thursday.getTime() - jan1) / MS_PER_DAY / DAYS_PER_WEEK) + 1;
  return { key: `${year}${WEEK_SEP}${String(week).padStart(WEEK_DIGITS, ZERO_PAD)}`, monday: monday.toISOString().slice(0, ISO_DATE_LENGTH) };
}
