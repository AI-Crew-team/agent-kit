#!/usr/bin/env node
// Tool errors (tool_result blocks with is_error: true) grouped by tool and masked error text.
import {
  ARGV_START, Align, ArgKind, BlockType, RecordType,
  blocks, listFiles, maskSecrets, parse, parseArgs, resultText, scanFile, table,
} from './transcripts.mjs';

const NAME = 'tool-errors';
const DEFAULT_TOP = 20;
const ERROR_NEEDLE = '"is_error":true';
const TOOL_USE_NEEDLE = '"type":"tool_use"';
const TOKENS_NEEDLE = '"output_tokens"';
const PATH_SEPARATOR = '/';
const KEY_SEPARATOR = ':';
const TOOL_NAME_GROUP = 2;
const WHITESPACE_RUN = /\s+/g;
const SPACE = ' ';
const TAB = '\t';
const ERROR_TEXT_LENGTH = 60;
const UNKNOWN_TOOL = 'unknown';
const GROUP_HEADER = Object.freeze(['count', 'sessions', 'tool', 'error', 'example']);
const GROUP_ALIGN = Object.freeze([Align.RIGHT, Align.RIGHT, Align.LEFT, Align.LEFT, Align.LEFT]);
const COSTLY_HEADER = Object.freeze(['output', 'session']);
const COSTLY_ALIGN = Object.freeze([Align.RIGHT, Align.LEFT]);
const usage = `Usage: tool-errors [--profile DIR] [--since YYYY-MM-DD] [--top N] [--costly N]
  Failed tool calls grouped by tool name plus the first 60 characters of the error text (runs of 24 or more
  token characters are masked). Columns: count, sessions, tool, error, one example as project-folder/session-id.
  --top N         show the N biggest groups (default 20)
  --costly N      also list the N sessions with the most output tokens
  --profile DIR   profile folder; default $CLAUDE_CONFIG_DIR, else ~/.claude
  --since DATE    skip transcript files not modified since DATE (YYYY-MM-DD)
  -h, --help      this text
Read-only; prints to stdout only.`;
const opts = parseArgs({ name: NAME, usage, flags: { top: { kind: ArgKind.INT, def: DEFAULT_TOP }, costly: { kind: ArgKind.INT } } }, process.argv.slice(ARGV_START));

const groups = new Map();
const seenResult = new Set();
const tokens = new Map();      // message id -> { session, out }
const TOOL_USE = /"type":"tool_use","id":"([^"]+)","name":"([^"]+)"/g;
const needles = [ERROR_NEEDLE, TOOL_USE_NEEDLE];
if (opts.costly !== undefined) needles.push(TOKENS_NEEDLE);

for (const f of listFiles(opts.profile, opts.sinceMs, NAME)) {
  const names = new Map();   // tool_use id -> tool name, for this file
  const example = `${f.folder}${PATH_SEPARATOR}${f.session}`;
  scanFile(f.path, needles, (line) => {
    if (line.includes(TOOL_USE_NEEDLE)) {
      TOOL_USE.lastIndex = 0;
      for (let m; (m = TOOL_USE.exec(line));) names.set(m[1], m[TOOL_NAME_GROUP]);
    }
    const wantErr = line.includes(ERROR_NEEDLE);
    const wantTok = opts.costly !== undefined && line.includes(TOKENS_NEEDLE);
    if (!wantErr && !wantTok) return;
    const rec = parse(line);
    if (!rec) return;
    if (wantTok && rec.type === RecordType.ASSISTANT) {
      const id = rec.message?.id, out = rec.message?.usage?.output_tokens;
      if (typeof out === 'number') {
        const key = id ?? `${f.path}${KEY_SEPARATOR}${rec.uuid}`;
        const prev = tokens.get(key);
        if (!prev || out > prev.out) tokens.set(key, { session: example, out });
      }
    }
    if (wantErr && rec.type === RecordType.USER) {
      for (const b of blocks(rec)) {
        if (b?.type !== BlockType.TOOL_RESULT || b.is_error !== true) continue;
        if (b.tool_use_id) { if (seenResult.has(b.tool_use_id)) continue; seenResult.add(b.tool_use_id); }
        const text = maskSecrets(resultText(b).replace(WHITESPACE_RUN, SPACE).trim()).slice(0, ERROR_TEXT_LENGTH).trimEnd();
        const tool = names.get(b.tool_use_id) ?? UNKNOWN_TOOL;
        const key = [tool, text].join(TAB);
        let g = groups.get(key);
        if (!g) groups.set(key, g = { tool, text, count: 0, sessions: new Set(), example });
        g.count++;
        g.sessions.add(f.session);
      }
    }
  });
}

const rows = [...groups.values()].sort((a, b) => b.count - a.count || b.sessions.size - a.sessions.size || a.text.localeCompare(b.text))
  .slice(0, opts.top).map((g) => [g.count, g.sessions.size, g.tool, g.text, g.example]);
console.log(table(GROUP_HEADER, rows, GROUP_ALIGN));

if (opts.costly !== undefined) {
  const per = new Map();
  for (const t of tokens.values()) per.set(t.session, (per.get(t.session) ?? 0) + t.out);
  const top = [...per].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, opts.costly);
  console.log(`\nSessions with the most output tokens (top ${opts.costly})`);
  console.log(top.length ? table(COSTLY_HEADER, top.map(([s, n]) => [n, s]), COSTLY_ALIGN) : '  none');
}
