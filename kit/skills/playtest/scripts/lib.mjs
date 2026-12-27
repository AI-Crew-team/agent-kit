// What every overview script shares: the words used in a report, command-line options, errors meant for a person,
// running a program, and the parser for git's diff text.

import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

export const REPORT_KIND = "tour";
export const Status = Object.freeze({ ADDED: "added", DELETED: "deleted", RENAMED: "renamed", MODIFIED: "modified" });
export const Kind = Object.freeze({ SOURCE: "source", TEST: "test", NOISE: "noise", OTHER: "other" });
export const Change = Object.freeze({ ADD: "add", DEL: "del", CTX: "ctx" });
export const Side = Object.freeze({ OLD: "old", NEW: "new" });
export const Severity = Object.freeze({ HIGH: "high", MEDIUM: "medium", LOW: "low" });
export const Origin = Object.freeze({ FACT: "fact", MODEL: "model", MAP: "map" });
export const Intent = Object.freeze({ SPEC: "spec", DESCRIBED: "described", TITLE: "title only", UNKNOWN: "UNKNOWN" });
export const MAX_SOURCE_CHARS = 20_000;

export const ENCODING = "utf8";
export const NEWLINE = "\n";
export const SLASH = "/";
export const DOT = ".";
export const SPACE = " ";
export const GIT = "git";
export const GH = "gh";
const ARGV_START = 2;
const MAX_OUTPUT_BYTES = 268_435_456;
const PIPE = "pipe";
const IGNORE = "ignore";
const STDIO = Object.freeze([IGNORE, PIPE, PIPE]);
const NOT_FOUND = "ENOENT";
const NAMED_WORDS = 3;
const NO_PROMPT = Object.freeze({ GIT_TERMINAL_PROMPT: "0", GH_PROMPT_DISABLED: "1" });

// A problem the person at the terminal can fix. Commands print its message alone, without a stack trace.
export class UserError extends Error {}

// ---------- command line ----------

const OPTION_MARK = "--";
const POSITIONAL = "_";

// "--key value" gives a string; "--key" at the end or before another option gives true. Knows no names, so it refuses none.
export function parseArgs(words) {
  const args = Object.create(null);
  args[POSITIONAL] = [];
  for (let at = 0; at < words.length; at++) {
    const word = words[at];
    if (!word.startsWith(OPTION_MARK)) { args[POSITIONAL].push(word); continue; }
    const next = words[at + 1];
    const alone = next === undefined || next.startsWith(OPTION_MARK);
    args[word.slice(OPTION_MARK.length)] = alone ? true : next;
    if (!alone) at++;
  }
  return args;
}

// The options of a command that knows its names: an unknown one, or one without its value, stops the run.
export function readOptions(names, argv = process.argv.slice(ARGV_START)) {
  const args = parseArgs(argv);
  for (const [name, value] of Object.entries(args)) {
    if (name === POSITIONAL) continue;
    if (!names.includes(name)) throw new UserError(`unknown option --${name}`);
    if (value === true) throw new UserError(`option --${name} needs a value`);
  }
  return args;
}

export function runCommand(main) {
  try { main(); } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}

// ---------- files and programs ----------

export function readText(path, what) {
  try { return readFileSync(path, ENCODING); } catch (error) {
    throw new UserError(`cannot read ${what} ${path}: ${error.code ?? error.message}`);
  }
}

export function readJson(path, what) {
  const text = readText(path, what);
  try { return JSON.parse(text); } catch (error) { throw new UserError(`${what} ${path} is not valid JSON: ${error.message}`); }
}

// Runs a program without a shell, so no value from a diff or a branch name can become a command.
export function run(program, args) {
  try {
    return execFileSync(program, args, {
      encoding: ENCODING, maxBuffer: MAX_OUTPUT_BYTES, stdio: [...STDIO], env: { ...process.env, ...NO_PROMPT },
    });
  } catch (error) {
    if (error.code === NOT_FOUND) throw new UserError(`${program} is not installed or not on the PATH`);
    const call = args.slice(0, NAMED_WORDS).join(SPACE);
    throw new UserError(`${program} ${call} failed: ${String(error.stderr || error.message).trim()}`);
  }
}

export const baseName = (path) => path.slice(path.lastIndexOf(SLASH) + 1);
export const folderOf = (path) => path.slice(0, Math.max(0, path.lastIndexOf(SLASH)));
export const linesOf = (file) => file.hunks.flatMap((hunk) => hunk.lines);
export const isChanged = (line) => line.t !== Change.CTX;
export const changedLines = (file) => linesOf(file).filter(isChanged);
export const addedLines = (file) => linesOf(file).filter((line) => line.t === Change.ADD);
export const removedLines = (file) => linesOf(file).filter((line) => line.t === Change.DEL);

// ---------- diff parser ----------

const FILE_HEADER = "diff --git ";
const COMBINED_HEADER = /^diff --(?:cc|combined) /;
const HUNK_HEADER = /^(@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@) ?(.*)$/;
const HALVES = 2;
const Hunk = Object.freeze({ HEADER: 1, OLD: 2, OLD_COUNT: 3, NEW: 4, NEW_COUNT: 5, CONTEXT: 6 });
const Mark = Object.freeze({ ADD: "+", DEL: "-", NO_NEWLINE: "\\" });
const Meta = Object.freeze({
  ADDED: "new file mode ", DELETED: "deleted file mode ", FROM: "rename from ", TO: "rename to ", COPY_TO: "copy to ",
  SIMILARITY: "similarity index ", BINARY: "Binary files ", BINARY_PATCH: "GIT binary patch", OLD_NAME: "--- ", NEW_NAME: "+++ ",
});
const NO_FILE = "/dev/null";
const TAB_TAIL = /\t$/;
const QUOTE = '"';
const QUOTED_PAIR = /^("(?:[^"\\]|\\.)*") ("(?:[^"\\]|\\.)*")$/;
const QUOTED_PART = /\\([0-7]{3})|\\(.)|([^\\]+)/g;
const C_ESCAPES = Object.freeze({ a: 7, b: 8, t: 9, n: 10, v: 11, f: 12, r: 13 });
const OCTAL = 8;
const DEFAULT_PREFIX = /^[ab]\//;

// Git writes a name with quotes, backslashes, control or non-ASCII bytes as a C string. Octal escapes are bytes of UTF-8.
function realName(name) {
  if (!name.startsWith(QUOTE)) return name;
  const parts = [];
  for (const [, octal, letter, plain] of name.slice(1, -1).matchAll(QUOTED_PART)) {
    if (plain !== undefined) parts.push(Buffer.from(plain));
    else if (octal !== undefined) parts.push(Buffer.from([parseInt(octal, OCTAL)]));
    else parts.push(Object.hasOwn(C_ESCAPES, letter) ? Buffer.from([C_ESCAPES[letter]]) : Buffer.from(letter));
  }
  return Buffer.concat(parts).toString(ENCODING);
}

const afterFolder = (name) => name.slice(name.indexOf(SLASH) + 1);

// The header names one path twice, unless the file was renamed. Two halves that differ only in their first folder carry a
// prefix (a/ and b/, or the letters of diff.mnemonicPrefix); two equal halves carry none (diff.noprefix).
function nameFromHeader(rest) {
  const quoted = QUOTED_PAIR.exec(rest);
  const middle = (rest.length - 1) / HALVES;
  const [left, right] = quoted ? quoted.slice(1).map(realName) : [rest.slice(0, middle), rest.slice(middle + 1)];
  if (left === right) return left;
  const [oldName, newName] = [afterFolder(left), afterFolder(right)];
  return oldName === newName ? newName : null;
}

const nameFromMarker = (text) => {
  const name = realName(text.replace(TAB_TAIL, ""));
  return name === NO_FILE ? null : name.replace(DEFAULT_PREFIX, "");
};

function startFile(rest) {
  const path = nameFromHeader(rest);
  return { path, oldPath: path, status: Status.MODIFIED, similarity: null, binary: false, additions: 0, deletions: 0, hunks: [], named: path !== null };
}

function readMeta(file, line) {
  const after = (prefix) => (line.startsWith(prefix) ? line.slice(prefix.length) : null);
  let rest;
  if (line.startsWith(Meta.ADDED)) { file.status = Status.ADDED; file.oldPath = null; }
  else if (line.startsWith(Meta.DELETED)) file.status = Status.DELETED;
  else if ((rest = after(Meta.FROM)) !== null) { file.status = Status.RENAMED; file.oldPath = realName(rest); }
  else if ((rest = after(Meta.TO)) !== null) { file.path = realName(rest); file.named = true; }
  else if ((rest = after(Meta.COPY_TO)) !== null) { file.status = Status.ADDED; file.oldPath = null; file.path = realName(rest); file.named = true; }
  else if ((rest = after(Meta.SIMILARITY)) !== null) file.similarity = Number.parseInt(rest);
  else if (line.startsWith(Meta.BINARY) || line === Meta.BINARY_PATCH) file.binary = true;
  else if (!file.named && (rest = after(Meta.OLD_NAME)) !== null) file.oldPath = nameFromMarker(rest);
  else if (!file.named && (rest = after(Meta.NEW_NAME)) !== null) file.path = nameFromMarker(rest) ?? file.oldPath;
}

function addLine(file, hunk, left, line) {
  const [mark, text] = [line[0], line.slice(1)];
  if (mark === Mark.ADD) { hunk.lines.push({ t: Change.ADD, s: text, n: left.nextNew++ }); left.newCount--; file.additions++; }
  else if (mark === Mark.DEL) { hunk.lines.push({ t: Change.DEL, s: text, o: left.nextOld++ }); left.oldCount--; file.deletions++; }
  else { hunk.lines.push({ t: Change.CTX, s: text, o: left.nextOld++, n: left.nextNew++ }); left.oldCount--; left.newCount--; }
}

// The counts in a hunk's header say how many lines belong to it, so a removed "-- " line is never taken for a file header.
export function parseDiff(text) {
  const files = [];
  let file = null, hunk = null;
  let left = { oldCount: 0, newCount: 0 };
  for (const line of text.split(NEWLINE)) {
    if (left.oldCount > 0 || left.newCount > 0) {
      if (line[0] !== Mark.NO_NEWLINE) addLine(file, hunk, left, line);
      continue;
    }
    if (line.startsWith(FILE_HEADER)) { file = startFile(line.slice(FILE_HEADER.length)); files.push(file); continue; }
    if (COMBINED_HEADER.test(line)) throw new UserError("this is a combined diff of a merge commit: give a diff between two commits");
    if (!file) continue;
    const match = HUNK_HEADER.exec(line);
    if (!match) { readMeta(file, line); continue; }
    const count = (group) => Number(match[group] ?? 1);
    left = { nextOld: Number(match[Hunk.OLD]), nextNew: Number(match[Hunk.NEW]), oldCount: count(Hunk.OLD_COUNT), newCount: count(Hunk.NEW_COUNT) };
    hunk = { header: match[Hunk.HEADER], context: match[Hunk.CONTEXT], lines: [] };
    file.hunks.push(hunk);
  }
  for (const each of files) if (each.path === null) throw new UserError("the diff has a file header without a readable path: make it with git diff");
  return files.map(({ named, ...rest }) => rest);
}
