#!/usr/bin/env node
// Bash commands that repeat across sessions, normalized so the same command with other paths, numbers or strings
// counts as one. Candidates for bin/ scripts.
import { createHash } from 'node:crypto';
import {
  ARGV_START, Align, ArgKind, BlockType, EXIT_USAGE, RecordType, Tool,
  blocks, foldHeredocs, listFiles, maskSecrets, parse, parseArgs, scanFile, table,
} from './transcripts.mjs';

const NAME = 'repeats';
const MIN_SESSIONS = 'min-sessions';
const DEFAULT_MIN_SESSIONS = 3;
const HASH_ALGORITHM = 'sha1';
const HASH_ENCODING = 'hex';
const HASH_LENGTH = 10;
const SCRIPT_MARK = '@@SCRIPT';
const SCRIPT_MARK_END = '@@';
const GLOBAL = 'g';
const STRING_TOKEN = '"S"';
const URL_PATTERN = /\b[a-z][a-z0-9+.-]*:\/\/[^\s"';|&)<>]+/gi;
const URL_TOKEN = 'U';
const PATH_PATTERN = /(?<![\w.\-:])(?:~(?:\/[^\s"';|&)<>]*)?|\/[^\s"';|&)<>]+)/g;
const PATH_TOKEN = 'P';
const NUMBER_PATTERN = /(?<![\w.>&])\d+(?:\.\d+)*(?![\w.>])/g;
const NUMBER_TOKEN = 'N';
const WHITESPACE_RUN = /\s+/g;
const SPACE = ' ';
const SCRIPT_HOLDER = /@@SCRIPT(\d+)@@/g;
const SCRIPT_TOKEN_START = '<script:';
const SCRIPT_TOKEN_END = '>';
const BASH_NEEDLE = '"name":"Bash"';
const TOP = 40;
const HEADER = Object.freeze(['sessions', 'total', 'command']);
const ALIGN = Object.freeze([Align.RIGHT, Align.RIGHT, Align.LEFT]);
const usage = `Usage: repeats [--profile DIR] [--since YYYY-MM-DD] [--min-sessions N] [--ignore REGEX]
  Bash commands seen in N or more distinct sessions, most sessions first (top 40). Normalized: a leading
  "cd X &&" is dropped, quoted strings become "S", URLs U, absolute and home paths P, standalone numbers N, runs of
  24 or more token characters <masked>; heredoc bodies and python3 -c / node -e arguments become <script:hash>.
  --min-sessions N  sessions needed (default 3)
  --ignore REGEX    drop normalized commands that match
  --profile DIR     profile folder; default $CLAUDE_CONFIG_DIR, else ~/.claude
  --since DATE      skip transcript files not modified since DATE (YYYY-MM-DD)
  -h, --help        this text
Read-only; prints to stdout only.`;
const opts = parseArgs({ name: NAME, usage, flags: { [MIN_SESSIONS]: { kind: ArgKind.INT, def: DEFAULT_MIN_SESSIONS }, ignore: { kind: ArgKind.STRING } } }, process.argv.slice(ARGV_START));
let ignore = null;
if (opts.ignore !== undefined) {
  try { ignore = new RegExp(opts.ignore); } catch (e) { console.error(`${NAME}: bad --ignore regex: ${e.message}`); process.exit(EXIT_USAGE); }
}

const hash = (s) => createHash(HASH_ALGORITHM).update(s.trim()).digest(HASH_ENCODING).slice(0, HASH_LENGTH);
const QUOTED = String.raw`"(?:[^"\\]|\\.)*"|'[^']*'`;
const CD = new RegExp(String.raw`^\s*cd\s+(?:${QUOTED}|[^\s;&|]+)\s*(?:&&|;)\s*`);
const INLINE = new RegExp(String.raw`(\b(?:python3?|node|perl|ruby|bash|sh|zsh)\s+(?:-\w+\s+)*?-\w*[ce]\s+)(${QUOTED})`, 'g');

function normalize(raw) {
  let cmd = raw;
  for (let m; (m = CD.exec(cmd));) cmd = cmd.slice(m[0].length);
  const scripts = [];
  const hold = (body) => { scripts.push(hash(body)); return `${SCRIPT_MARK}${scripts.length - 1}${SCRIPT_MARK_END}`; };
  cmd = foldHeredocs(cmd, hold);
  cmd = cmd.replace(INLINE, (_, pre, q) => pre + hold(q.slice(1, -1)));
  cmd = cmd.replace(new RegExp(QUOTED, GLOBAL), STRING_TOKEN);
  cmd = cmd.replace(URL_PATTERN, URL_TOKEN);
  cmd = cmd.replace(PATH_PATTERN, PATH_TOKEN);
  cmd = maskSecrets(cmd);
  cmd = cmd.replace(NUMBER_PATTERN, NUMBER_TOKEN);
  cmd = cmd.replace(WHITESPACE_RUN, SPACE).trim();
  return cmd.replace(SCRIPT_HOLDER, (_, i) => `${SCRIPT_TOKEN_START}${scripts[Number(i)]}${SCRIPT_TOKEN_END}`);
}

const forms = new Map();   // normalized -> { total, sessions }
const seen = new Set();
for (const f of listFiles(opts.profile, opts.sinceMs, NAME)) {
  scanFile(f.path, [BASH_NEEDLE], (line) => {
    const rec = parse(line);
    if (!rec || rec.type !== RecordType.ASSISTANT) return;
    for (const b of blocks(rec)) {
      if (b?.type !== BlockType.TOOL_USE || b.name !== Tool.BASH || typeof b.input?.command !== 'string') continue;
      if (b.id) { if (seen.has(b.id)) continue; seen.add(b.id); }
      const form = normalize(b.input.command);
      if (!form || (ignore && ignore.test(form))) continue;
      let e = forms.get(form);
      if (!e) forms.set(form, e = { total: 0, sessions: new Set() });
      e.total++;
      e.sessions.add(f.session);
    }
  });
}

const rows = [...forms].filter(([, e]) => e.sessions.size >= opts[MIN_SESSIONS])
  .sort((a, b) => b[1].sessions.size - a[1].sessions.size || b[1].total - a[1].total || a[0].localeCompare(b[0]))
  .slice(0, TOP).map(([form, e]) => [e.sessions.size, e.total, form]);
console.log(table(HEADER, rows, ALIGN));
