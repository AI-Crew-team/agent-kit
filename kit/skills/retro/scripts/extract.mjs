#!/usr/bin/env node
// extract.mjs: cut transcripts down to what a retro reads, one text file per transcript. Read-only on the transcripts.
// Usage: scripts/extract.mjs --out <dir> [--cap <KB per file, default 80>] <transcript.jsonl>...   (or paths on stdin)
// Keeps: owner messages, agent launches (Agent tool descriptions), RESULT / Verdict / FRICTION lines, a subagent's
// final report, and failed tool calls (tool name and the first 300 characters of the error). Drops everything else,
// including tool output and fetched pages, so the reader sees as little outside text as possible.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';

const EXIT_USAGE = 2;
const ARGS_START = 2;
const HELP_LINES_START = 1;
const HELP_LINES_END = 6;
const DEFAULT_CAP_KB = 80;
const BYTES_PER_KB = 1024;
const OWNER_TEXT_MAX = 2000;
const MARK_TEXT_MAX = 300;
const ERROR_TEXT_MAX = 300;
const REPORT_TEXT_MAX = 3000;
const TIMESTAMP_MINUTE_LEN = 16;
const STDIN_FD = 0;
const ENCODING = 'utf8';
const NEWLINE = '\n';
const TAB = '\t';
const SESSION_SEP = '-';
const OPTION_PREFIX = '--';
const DATE_TIME_SEP = 'T';
const TRANSCRIPT_EXT = '.jsonl';
const OUTPUT_EXT = '.txt';
const SUBAGENTS_DIR = '/subagents/';
const API_REQUEST_LINE = '{"type":"api-request';
const WHOLE_NUMBER = /^\d+$/;
const WHITESPACE_RUN = /\s+/g;
const SPACE = ' ';
const Opt = Object.freeze({ HELP_SHORT: '-h', HELP: '--help', OUT: '--out', CAP: '--cap' });
const Role = Object.freeze({ USER: 'user', ASSISTANT: 'assistant' });
const Block = Object.freeze({ TEXT: 'text', TOOL_USE: 'tool_use', TOOL_RESULT: 'tool_result' });
const Tool = Object.freeze({ AGENT: 'Agent', HANDBACK: 'SubagentHandback' });
const Fallback = Object.freeze({ AGENT: 'agent', TOOL: 'tool' });
const Kind = Object.freeze({ SUBAGENT: 'subagent', MAIN: 'main' });

const die = (m) => { console.error(`extract.mjs: ${m}`); process.exit(EXIT_USAGE); };
const args = process.argv.slice(ARGS_START);
let out = '', capKb = DEFAULT_CAP_KB;
const files = [];
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === Opt.HELP_SHORT || a === Opt.HELP) { console.log(readFileSync(new URL(import.meta.url), ENCODING).split(NEWLINE).slice(HELP_LINES_START, HELP_LINES_END).join(NEWLINE)); process.exit(0); }
  else if (a === Opt.OUT) { out = args[++i] ?? die('--out needs a folder'); }
  else if (a === Opt.CAP) { const v = args[++i] ?? ''; if (!WHOLE_NUMBER.test(v)) die(`--cap needs a whole number, got: ${v}`); capKb = Number(v); }
  else if (a.startsWith(OPTION_PREFIX)) die(`unknown argument: ${a}`);
  else files.push(a);
}
if (!out) die('--out <dir> is required');
if (files.length === 0 && !process.stdin.isTTY) {
  // Accept sessions.sh rows (time, kind, path) or bare paths.
  for (const line of readFileSync(STDIN_FD, ENCODING).split(NEWLINE)) { const p = line.split(TAB).pop().trim(); if (p.endsWith(TRANSCRIPT_EXT)) files.push(p); }
}
if (files.length === 0) die('no transcripts given');
mkdirSync(out, { recursive: true });

const cut = (s, n) => (s.length > n ? `${s.slice(0, n)} [cut]` : s);
const oneLine = (s) => s.replace(WHITESPACE_RUN, SPACE).trim();
const SYSTEM_TEXT = /^\s*<(task-notification|local-command|command-name|command-message|command-args|system-reminder|bash-|user-memory)/;
const MARKS = /^(RESULT:|Result:|Verdict:|FRICTION:).*/gm;

for (const path of files) {
  let text;
  try { text = readFileSync(path, ENCODING); } catch { console.error(`skip (unreadable): ${path}`); continue; }
  const isSub = path.includes(SUBAGENTS_DIR);
  const lines = [], toolNames = new Map();
  let lastText = '', handback = '';
  for (const raw of text.split(NEWLINE)) {
    if (!raw || raw.startsWith(API_REQUEST_LINE)) continue;
    let r; try { r = JSON.parse(raw); } catch { continue; }
    const t = (r.timestamp ?? '').slice(0, TIMESTAMP_MINUTE_LEN).replace(DATE_TIME_SEP, SPACE);
    const c = r.message?.content;
    if (r.type === Role.USER && typeof c === 'string' && !r.isMeta && !isSub && !SYSTEM_TEXT.test(c)) {
      lines.push(`[${t}] OWNER: ${cut(c.trim(), OWNER_TEXT_MAX)}`);
    }
    if (!Array.isArray(c)) continue;
    for (const b of c) {
      if (r.type === Role.USER && b.type === Block.TEXT && !r.isMeta && !isSub && !SYSTEM_TEXT.test(b.text ?? '')) {
        lines.push(`[${t}] OWNER: ${cut((b.text ?? '').trim(), OWNER_TEXT_MAX)}`);
      } else if (b.type === Block.TOOL_USE) {
        toolNames.set(b.id, b.name);
        if (b.name === Tool.AGENT) lines.push(`[${t}] LAUNCH ${b.input?.subagent_type ?? Fallback.AGENT}: ${oneLine(b.input?.description ?? '')}`);
        if (b.name === Tool.HANDBACK) handback = String(b.input?.message ?? '');
      } else if (b.type === Block.TEXT && r.type === Role.ASSISTANT) {
        lastText = b.text ?? '';
        for (const m of lastText.match(MARKS) ?? []) lines.push(`[${t}] MARK: ${cut(m, MARK_TEXT_MAX)}`);
      } else if (b.type === Block.TOOL_RESULT && b.is_error === true) {
        const body = typeof b.content === 'string' ? b.content : (Array.isArray(b.content) ? b.content.map((p) => p?.text ?? '').join(SPACE) : '');
        lines.push(`[${t}] ERROR ${toolNames.get(b.tool_use_id) ?? Fallback.TOOL}: ${cut(oneLine(body), ERROR_TEXT_MAX)}`);
      }
    }
  }
  if (isSub) lines.push(`FINAL REPORT: ${cut((handback || lastText).trim(), REPORT_TEXT_MAX)}`);
  const session = isSub ? [basename(dirname(dirname(path))), basename(path, TRANSCRIPT_EXT)].join(SESSION_SEP) : basename(path, TRANSCRIPT_EXT);
  let body = `# ${isSub ? Kind.SUBAGENT : Kind.MAIN} ${path}\n${lines.join(NEWLINE)}\n`;
  const cap = capKb * BYTES_PER_KB;
  if (Buffer.byteLength(body) > cap) body = `${Buffer.from(body).subarray(0, cap).toString(ENCODING)}\n[cut at ${capKb} KB; raise --cap to read more]\n`;
  const dest = join(out, `${session}${OUTPUT_EXT}`);
  writeFileSync(dest, body);
  console.log([Buffer.byteLength(body), dest].join(TAB));
}
