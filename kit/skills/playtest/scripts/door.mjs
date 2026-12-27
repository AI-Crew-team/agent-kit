#!/usr/bin/env node
// Reads the one-way or two-way door of an item and of each of its slices from a handoff folder (the files
// /build, the reviewer and /playtest write). Deterministic: no model involved. The overview shows the result and
// never judges it (kit-docs/blast-radius.md, section 9).
//
//   node door.mjs <handoff folder>        prints { item, slices, problems } as JSON
//
// item.md: the last `Door: <door> (<reason>) (playtest, <date>)` line, else the last `Door: <door> (guess: ...)` line.
// Slices: the highest review-N.md per slice folder named by playtest-handoff.md (backticked paths, absolute or
// relative to the main worktree), else <handoff folder>/*/review-N.md. A review's last `Door:` and
// `Door candidates:` lines, each maybe a list bullet; text after a `Door:` line's parentheses is dropped.
// The same forms as kit-bin/gates/playtest-verdict.

import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { basename, dirname, join, resolve, isAbsolute } from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const ENCODING = "utf8";
const ITEM_FILE = "item.md";
const PLAYTEST_HANDOFF_FILE = "playtest-handoff.md";

const Door = Object.freeze({ ONE_WAY: "one-way", TWO_WAY: "two-way" });
const DOOR_ALT = Object.values(Door).join("|");
const Source = Object.freeze({ PLAYTEST: "playtest", GUESS: "guess" });
const NO_CANDIDATES = "none";
const CANDIDATE_SEPARATOR = ",";

const LINE_BREAK = /\r?\n/;
const ITEM_PLAYTEST_DOOR = new RegExp(`^Door: (${DOOR_ALT})(?: \\((.*)\\))? \\(${Source.PLAYTEST}, ([^)]+)\\)$`);
const ITEM_GUESS_DOOR = new RegExp(`^Door: (${DOOR_ALT}) \\(${Source.GUESS}: (.*?)(?:, (\\d{4}-\\d{2}-\\d{2}))?\\)$`);
const LIST_MARKER = "(?:[-*] )?";
const REVIEW_DOOR = new RegExp(`^${LIST_MARKER}Door: (${DOOR_ALT})(?: \\((.*)\\)(?:[.;,]?(?: .*)?)?)?$`);
const REVIEW_CANDIDATES = new RegExp(`^${LIST_MARKER}Door candidates:\\s*(.*?)\\s*$`);
const PAREN_OPEN = "(";
const PAREN_CLOSE = ")";
const REASON_PREFIX = /^reason:\s*/;
const REVIEW_FILE = /(?:^|\/)review-(\d+)\.md$/;
const REVIEW_REF = /review-\d+\.md$/;
const BACKTICKED = /`([^`\n]*)`/g;

// Capture groups of the door patterns above.
const Group = Object.freeze({ DOOR: 1, NOTE: 2, DATE: 3, CANDIDATES: 1, REVIEW_NUMBER: 1, REF: 1 });

const SLICE_SORT_LOCALE = "en";
const GIT_COMMON_DIR_ARGS = ["rev-parse", "--path-format=absolute", "--git-common-dir"];
const JSON_INDENT = 2;
const Exit = Object.freeze({ ERROR: 1, USAGE: 2 });
const GIT = "git";
const GIT_STDIO = Object.freeze(["ignore", "pipe", "ignore"]);
const ARG_HANDOFF = 2;

const lines = (p) => readFileSync(p, ENCODING).split(LINE_BREAK);
const last = (arr, re) => { for (let i = arr.length - 1; i >= 0; i--) { const m = re.exec(arr[i]); if (m) return m; } return null; };

function itemDoor(path, problems) {
  const none = { door: null, source: null, note: null, date: null };
  if (!existsSync(path)) { problems.push(`${ITEM_FILE} is missing, so the item has no door line`); return none; }
  const ls = lines(path);
  const play = last(ls, ITEM_PLAYTEST_DOOR);
  if (play) return { door: play[Group.DOOR], source: Source.PLAYTEST, note: play[Group.NOTE] ?? null, date: play[Group.DATE] };
  const guess = last(ls, ITEM_GUESS_DOOR);
  if (guess) return { door: guess[Group.DOOR], source: Source.GUESS, note: guess[Group.NOTE], date: guess[Group.DATE] ?? null };
  problems.push(`${ITEM_FILE} has no Door: line`);
  return none;
}

function parseCandidates(match) {
  if (!match) return null;
  const text = match[Group.CANDIDATES];
  if (text === NO_CANDIDATES) return NO_CANDIDATES;
  return text.split(CANDIDATE_SEPARATOR).map((x) => x.trim()).filter(Boolean);
}

// The captured note runs to the line's last ")", which may belong to the sentence after it: cut it where the
// first "(" closes. Unbalanced text stays whole.
function firstParenthetical(text) {
  let depth = 0;
  for (let i = 0; i < text.length; i++) {
    if (text[i] === PAREN_OPEN) depth++;
    else if (text[i] === PAREN_CLOSE) {
      if (depth === 0) return text.slice(0, i);
      depth--;
    }
  }
  return text;
}

function sliceDoor(review, slice, problems) {
  const ls = lines(review);
  const file = basename(review);
  const d = last(ls, REVIEW_DOOR);
  const candidates = parseCandidates(last(ls, REVIEW_CANDIDATES));
  if (!d) { problems.push(`slice ${slice}: ${file} has no Door: line`); return { slice, review: file, door: null, note: null, candidates }; }
  const note = d[Group.NOTE] == null ? null : firstParenthetical(d[Group.NOTE]).replace(REASON_PREFIX, "");
  return { slice, review: file, door: d[Group.DOOR], note, candidates };
}

function mainWorktree(cwd) {
  try {
    const common = execFileSync(GIT, GIT_COMMON_DIR_ARGS, { cwd, encoding: ENCODING, stdio: GIT_STDIO }).trim();
    return dirname(common);
  } catch { return cwd; }
}

export function readDoor(handoffDir, opts = {}) {
  if (!handoffDir || !existsSync(handoffDir) || !statSync(handoffDir).isDirectory()) {
    throw new Error(`handoff folder not found: ${handoffDir}`);
  }
  const root = opts.root ?? mainWorktree(process.cwd());
  const problems = [];
  const item = itemDoor(join(handoffDir, ITEM_FILE), problems);

  const best = new Map(); // slice folder -> { n, path }
  const take = (path) => {
    const m = REVIEW_FILE.exec(path);
    if (!m || !existsSync(path)) return;
    const dir = dirname(path), n = Number(m[Group.REVIEW_NUMBER]), cur = best.get(dir);
    if (!cur || n > cur.n) best.set(dir, { n, path });
  };
  const handoff = join(handoffDir, PLAYTEST_HANDOFF_FILE);
  if (existsSync(handoff)) {
    for (const match of readFileSync(handoff, ENCODING).matchAll(BACKTICKED)) {
      const ref = match[Group.REF];
      if (!REVIEW_REF.test(ref)) continue;
      const cands = isAbsolute(ref) ? [ref] : [resolve(root, ref), resolve(process.cwd(), ref), resolve(handoffDir, ref)];
      const hit = cands.find((p) => existsSync(p));
      if (hit) take(hit);
    }
  }
  if (best.size === 0) {
    for (const e of readdirSync(handoffDir, { withFileTypes: true })) {
      if (!e.isDirectory()) continue;
      for (const f of readdirSync(join(handoffDir, e.name))) take(join(handoffDir, e.name, f));
    }
  }
  const slices = [...best.entries()]
    .sort((a, b) => basename(a[0]).localeCompare(basename(b[0]), SLICE_SORT_LOCALE, { numeric: true }))
    .map(([dir, { path }]) => sliceDoor(path, basename(dir), problems));
  return { item, slices, problems };
}

if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(resolve(process.argv[1]))) {
  const dir = process.argv[ARG_HANDOFF];
  if (!dir) { console.error("usage: door.mjs <handoff folder>"); process.exit(Exit.USAGE); }
  try { console.log(JSON.stringify(readDoor(dir), null, JSON_INDENT)); }
  catch (e) { console.error(e.message); process.exit(Exit.ERROR); }
}
