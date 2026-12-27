#!/usr/bin/env node
// Lines added by `git diff -U0 BASE...HEAD` that match a raise pattern, checked against an lcov file.
// Usage: untested-exits.mjs --base REF --lcov FILE --pattern RE [--strip PREFIX]
// Prints `path:line  never-ran|not-measured  <line>` for each uncovered line, then a summary. Exit 0; 2 on bad input.
// Reads no adapter (the bash wrapper untested-exits fills the flags from agent-kit.json). Node built-ins only.
import { execFileSync } from 'node:child_process';
import { readFileSync, realpathSync } from 'node:fs';

const EXIT_USAGE = 2;
const ARGV_START = 2;
const FLAG_PREFIX = '--';
const LEADING_FLAG_PREFIX = /^--/;
const GIT = 'git';
const ENCODING = 'utf8';
const MAX_BUFFER = 1 << 28;
const Stdio = Object.freeze({ IGNORE: 'ignore', PIPE: 'pipe' });
const COMMIT_SUFFIX = '^{commit}';
const LEADING_SLASHES = /^\/+/;
const DOT_SLASH = /^\.\//;
const PATH_SEPARATOR = '/';
const Lcov = Object.freeze({ SOURCE_FILE: 'SF:', LINE_DATA: 'DA:', END: 'end_of_record' });
const LCOV_FIELD_SEP = ',';
const NEWLINE = '\n';
const NEW_FILE_PATH_START = '+++ b/'.length;
const HUNK_MARK = '@@';
const HUNK_HEADER = /^@@ -\S+ \+(\d+)/;
const ADDED_LINE = '+';
const HEAD_RANGE = '...HEAD';
const GitArg = Object.freeze({
  CONFIG: '-c',
  NO_QUOTE_PATH: 'core.quotepath=off',
  DIFF: 'diff',
  NO_CONTEXT: '-U0',
  NO_COLOR: '--no-color',
  NO_EXT_DIFF: '--no-ext-diff',
  REV_PARSE: 'rev-parse',
  SHOW_TOPLEVEL: '--show-toplevel',
  VERIFY: '--verify',
  QUIET: '--quiet',
});

const die = (msg) => { console.error(`untested-exits: ${msg}`); process.exit(EXIT_USAGE); };

const opts = { base: '', lcov: '', pattern: '', strip: '' };
const args = process.argv.slice(ARGV_START);
for (let i = 0; i < args.length; i++) {
  const k = args[i].replace(LEADING_FLAG_PREFIX, '');
  if (!args[i].startsWith(FLAG_PREFIX) || !(k in opts)) die(`unknown argument: ${args[i]}`);
  if (i + 1 >= args.length) die(`${args[i]} needs a value`);
  opts[k] = args[++i];
}
if (!opts.base) die('no --base');
if (!opts.pattern) die('no --pattern (the regex for a line that raises an error)');
if (!opts.lcov) die('no --lcov');
let re;
try { re = new RegExp(opts.pattern); } catch (e) { die(`bad pattern: ${e.message}`); }

const git = (...a) => execFileSync(GIT, a, { encoding: ENCODING, maxBuffer: MAX_BUFFER, stdio: [Stdio.IGNORE, Stdio.PIPE, Stdio.PIPE] });
let top;
try { top = git(GitArg.REV_PARSE, GitArg.SHOW_TOPLEVEL).trim(); } catch { die('not in a git worktree'); }
try { git(GitArg.REV_PARSE, GitArg.VERIFY, GitArg.QUIET, `${opts.base}${COMMIT_SUFFIX}`); } catch { die(`unknown base: ${opts.base}`); }
let lcovText;
try { lcovText = readFileSync(opts.lcov, ENCODING); } catch { die(`cannot read lcov file: ${opts.lcov}`); }

// Repo-relative form of an lcov SF path: the given prefix, else the repo root when absolute.
const roots = [top];
try { roots.push(realpathSync(top)); } catch { /* keep top only */ }
const rel = (p) => {
  if (opts.strip && p.startsWith(opts.strip)) return p.slice(opts.strip.length).replace(LEADING_SLASHES, '');
  for (const r of roots) if (p.startsWith(`${r}${PATH_SEPARATOR}`)) return p.slice(r.length + 1);
  return p.replace(DOT_SLASH, '');
};

// file -> Map(line -> hits)
const cov = new Map();
let cur = null;
for (const line of lcovText.split(NEWLINE)) {
  if (line.startsWith(Lcov.SOURCE_FILE)) {
    const f = rel(line.slice(Lcov.SOURCE_FILE.length).trim());
    if (!cov.has(f)) cov.set(f, new Map());
    cur = cov.get(f);
  } else if (line.startsWith(Lcov.LINE_DATA) && cur) {
    const [n, hits] = line.slice(Lcov.LINE_DATA.length).split(LCOV_FIELD_SEP);
    cur.set(Number(n), (cur.get(Number(n)) ?? 0) + Number(hits));
  } else if (line === Lcov.END) cur = null;
}

const diff = git(GitArg.CONFIG, GitArg.NO_QUOTE_PATH, GitArg.DIFF, GitArg.NO_CONTEXT, GitArg.NO_COLOR, GitArg.NO_EXT_DIFF, `${opts.base}${HEAD_RANGE}`);
let file = null, n = 0, header = false;
let never = 0, notMeasured = 0, covered = 0;
for (const line of diff.split(NEWLINE)) {
  if (line.startsWith('diff --git ')) { header = true; file = null; continue; }
  if (header) {   // file header lines, up to the first hunk
    if (line.startsWith('+++ ')) file = line === '+++ /dev/null' ? null : line.slice(NEW_FILE_PATH_START);
    else if (line.startsWith(HUNK_MARK)) header = false;
    if (header) continue;
  }
  const h = HUNK_HEADER.exec(line);
  if (h) { n = Number(h[1]); continue; }
  if (!line.startsWith(ADDED_LINE) || file === null) continue;
  const text = line.slice(1);
  if (re.test(text)) {
    const hits = cov.get(file)?.get(n);
    if (hits === undefined) { notMeasured++; console.log(`${file}:${n}  not-measured  ${text.trim()}`); }
    else if (hits === 0) { never++; console.log(`${file}:${n}  never-ran  ${text.trim()}`); }
    else covered++;
  }
  n++;
}
console.log(`untested-exits: ${never} never ran, ${notMeasured} not measured, ${covered} covered`);
