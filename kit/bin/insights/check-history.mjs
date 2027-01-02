#!/usr/bin/env node
// check-commit calls, classified by their output, counted by result and by week.
import { basename } from 'node:path';
import {
  ARGV_START, Align, BlockType, MS_PER_DAY, RecordType, Tool,
  blocks, foldHeredocs, isoWeek, listFiles, parse, parseArgs, resultText, scanFile, table,
} from './transcripts.mjs';

const NAME = 'check-history';
const DEFAULT_SINCE_DAYS = 90;
const Label = Object.freeze({
  PASS_RECORDED: 'pass-recorded',
  PASS: 'pass',
  FAIL: 'fail',
  HEAD_MISMATCH: 'refused/head-mismatch',
  DIRTY_TREE: 'refused/dirty-tree',
  NO_CHECK_KEY: 'refused/no-check-key',
  PIPELINE: 'refused/pipeline',
  UNKNOWN: 'unknown',
});
const CHECK_COMMIT = 'check-commit';
const TIMEOUT = 'timeout';
const OPTION_PREFIX = '-';
const QUOTED = /"(?:[^"\\]|\\.)*"|'[^']*'/g;
const QUOTE_MARK = '@@Q';
const QUOTE_MARK_END = '@@';
const SEGMENT_SPLIT = /&&|\|\||[;|\n]/;
const WORD_SPLIT = /\s+/;
const ENV_ASSIGNMENT = /^\w+=/;
const TIMEOUT_VALUE_OPTION = /^(?:-[ks]|--kill-after|--signal)$/;
const DURATION = /^\d+(?:\.\d+)?[smhd]?$/;
const QUOTE_HOLDER = /@@Q(\d+)@@/g;
const MAX_ID_NEEDLES = 20;
const TOOL_RESULT_NEEDLE = '"tool_result"';
const TOOL_USE_ID_KEY = '"tool_use_id":"';
const QUOTE = '"';
const RESULT_HEADER = Object.freeze(['result', 'count']);
const RESULT_ALIGN = Object.freeze([Align.LEFT, Align.RIGHT]);
const WEEK_HEADER = Object.freeze(['week', 'monday', 'calls']);
const WEEK_ALIGN = Object.freeze([Align.LEFT, Align.LEFT, Align.RIGHT]);
const USAGE = `Usage: check-history [--profile DIR] [--since YYYY-MM-DD]
  Bash calls that run check-commit, classified by their output: pass-recorded ("passed before"), pass ("passed"),
  fail ("the check failed"), refused/head-mismatch ("HEAD is"), refused/dirty-tree ("not clean"),
  refused/no-check-key (no \`check\` key), refused/pipeline ("nothing runs here"), else unknown. Counts per result and per ISO week.
  --since DATE    skip transcript files not modified since DATE (default: the last ${DEFAULT_SINCE_DAYS} days)
  --profile DIR   profile folder; default $CLAUDE_CONFIG_DIR, else ~/.claude
  -h, --help      this text
Read-only; prints to stdout only.`;
const opts = parseArgs({ name: NAME, usage: USAGE, flags: {} }, process.argv.slice(ARGV_START));
if (opts.sinceMs === undefined) opts.sinceMs = Date.now() - DEFAULT_SINCE_DAYS * MS_PER_DAY;

const LABELS = Object.values(Label);
const PASSED = 'passed';
const NOTHING_RUNS = 'nothing runs here';
const PIPELINE_RED = 'did not pass';
const classify = (t) => (t.includes(NOTHING_RUNS) ? (t.includes(PIPELINE_RED) ? Label.FAIL : Label.PIPELINE)
  : t.includes('passed before') ? Label.PASS_RECORDED
  : t.includes(PASSED) ? Label.PASS
  : t.includes('the check failed') ? Label.FAIL
  : t.includes('HEAD is') ? Label.HEAD_MISMATCH
  : t.includes('not clean') ? Label.DIRTY_TREE
  : t.includes('no `check` key') ? Label.NO_CHECK_KEY
  : Label.UNKNOWN);

// Does a segment of a shell command start by running check-commit (past env assignments, bash/sh/exec/time/sudo and
// `timeout [-flags] DURATION`)? The program word may be quoted ("$HOME/.../check-commit"); quoted text elsewhere
// is hidden so a `;` or `&&` inside it does not split the command.
const WRAPPERS = ['bash', 'sh', 'exec', 'time', 'sudo'];
const runsCheckCommit = (command) => {
  const quoted = [];
  const bare = foldHeredocs(command, () => '').replace(QUOTED, (q) => `${QUOTE_MARK}${quoted.push(q.slice(1, -1)) - 1}${QUOTE_MARK_END}`);
  return bare.split(SEGMENT_SPLIT).some((seg) => {
    const words = seg.trim().split(WORD_SPLIT);
    for (;;) {
      const w = words[0];
      if (w === undefined) break;
      if (ENV_ASSIGNMENT.test(w) || WRAPPERS.includes(w)) { words.shift(); continue; }
      if (w !== TIMEOUT) break;
      words.shift();
      while (words[0]?.startsWith(OPTION_PREFIX)) if (TIMEOUT_VALUE_OPTION.test(words.shift())) words.shift();
      if (DURATION.test(words[0] ?? '')) words.shift();
    }
    const prog = (words[0] ?? '').replace(QUOTE_HOLDER, (_, i) => quoted[Number(i)]);
    return basename(prog) === CHECK_COMMIT;
  });
};

const seen = new Set();
const counts = new Map(), weeks = new Map();
for (const f of listFiles(opts.profile, opts.sinceMs, NAME)) {
  const calls = new Map();   // tool_use id -> timestamp
  scanFile(f.path, [CHECK_COMMIT], (line) => {
    const rec = parse(line);
    if (!rec || rec.type !== RecordType.ASSISTANT) return;
    for (const b of blocks(rec)) {
      if (b?.type !== BlockType.TOOL_USE || b.name !== Tool.BASH || typeof b.input?.command !== 'string' || !b.id) continue;
      if (seen.has(b.id) || !runsCheckCommit(b.input.command)) continue;
      seen.add(b.id);
      calls.set(b.id, rec.timestamp);
    }
  });
  if (calls.size === 0) continue;
  const ids = [...calls.keys()];
  const results = new Map();
  scanFile(f.path, ids.length > MAX_ID_NEEDLES ? [TOOL_RESULT_NEEDLE] : ids.map((id) => `${TOOL_USE_ID_KEY}${id}${QUOTE}`), (line) => {
    const rec = parse(line);
    if (!rec || rec.type !== RecordType.USER) return;
    for (const b of blocks(rec)) if (b?.type === BlockType.TOOL_RESULT && calls.has(b.tool_use_id)) results.set(b.tool_use_id, resultText(b));
  });
  for (const [id, ts] of calls) {
    const label = classify(results.get(id) ?? '');
    counts.set(label, (counts.get(label) ?? 0) + 1);
    const w = isoWeek(ts);
    if (w) { const e = weeks.get(w.key) ?? { monday: w.monday, n: 0 }; e.n++; weeks.set(w.key, e); }
  }
}

console.log(table(RESULT_HEADER, LABELS.map((l) => [l, counts.get(l) ?? 0]), RESULT_ALIGN));
console.log('\nPer week (ISO week, Monday, calls)');
const wr = [...weeks].sort((a, b) => a[0].localeCompare(b[0]));
console.log(wr.length ? table(WEEK_HEADER, wr.map(([k, e]) => [k, e.monday, e.n]), WEEK_ALIGN) : '  none');
