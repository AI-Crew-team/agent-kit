// The baseline of a check: the cases a project had when it adopted the check. A case is known by its identity fields;
// its path only says where to look, so a moved case stays known. `fields` names them: { identity: [..], path: ".." }.
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { CannotRun, fill, isObject, isString } from "./settings.mjs";

const VERSION = 1;
const ENCODING = "utf8";
const NEWLINE = "\n";
const ID_JOIN = "\u0000";
const HEAD = "HEAD";
const MAIN = "main";
const ORIGIN = "origin";
const GIT = "git";
const LIST_JOIN = ", ";
const PATH_JOIN = "/";
const HERE = "./";
const AT_JOIN = ":";
const EMPTY = "";
const ENTRY_JOIN = [",", NEWLINE].join(EMPTY);
const GitArgs = Object.freeze({
  IN: "-C",
  ORIGIN_URL: ["remote", "get-url", "origin"],
  MERGE_BASE: "merge-base",
  LIST: "ls-tree",
  SHOW: "show",
  PATHS: "--",
});
const QUIET = Object.freeze({ encoding: ENCODING, stdio: ["ignore", "pipe", "pipe"], maxBuffer: 1024 * 1024 * 1024 });
const NOT_CI = Object.freeze(new Set(["", "false", "0"]));
const TRAILING_COMMA = /,$/;
const HEADER = '{"version":1,"violations":[';
const FOOTER = "]}";
const MESSAGES = Object.freeze({
  BAD: "{file}: not a baseline: {reason}",
  SHAPE: "it needs \"version\": 1 and a \"violations\" list",
  ENTRY: "entry {number} needs {fields} and a count of 1 or more",
  NO_BASE: "there is no history to compare {file} with (no common commit with {base})",
  FETCH: "{problem}. Fetch the full history: GIT_DEPTH: 0 on GitLab, fetch-depth: 0 on GitHub, or git fetch --unshallow.",
  NOTE: "{problem}; the growth of the baseline was not checked",
});

export const identityOf = (item, fields) => fields.identity.map((field) => item[field]).join(ID_JOIN);
const placeOf = (item, fields) => [identityOf(item, fields), item[fields.path]].join(ID_JOIN);
const order = (a, b) => (a < b ? -1 : Number(a > b));

function tally(items, keyOf, amount = () => 1) {
  const totals = new Map();
  for (const item of items) totals.set(keyOf(item), (totals.get(keyOf(item)) ?? 0) + amount(item));
  return totals;
}
const countOf = (entry) => entry.count;

export function parseBaseline(text, file, fields) {
  const bad = (reason) => new CannotRun(fill(MESSAGES.BAD, { file, reason }));
  let data;
  try {
    data = JSON.parse(text);
  } catch (error) {
    throw bad(error.message);
  }
  if (!isObject(data) || data.version !== VERSION || !Array.isArray(data.violations)) throw bad(MESSAGES.SHAPE);
  const names = [...fields.identity, fields.path];
  data.violations.forEach((entry, at) => {
    const whole = isObject(entry) && names.every((name) => isString(entry[name])) && Number.isInteger(entry.count) && entry.count > 0;
    if (!whole) throw bad(fill(MESSAGES.ENTRY, { number: at + 1, fields: names.join(LIST_JOIN) }));
  });
  return data.violations;
}

/** The entries of ROOT/name and the line of each identity, or null without a file. */
export function readBaseline(root, name, fields) {
  const file = join(root, name);
  if (!existsSync(file)) return null;
  const text = readFileSync(file, ENCODING);
  const entries = parseBaseline(text, name, fields);
  const lines = new Map();
  text.split(NEWLINE).forEach((line, at) => {
    try {
      lines.set(identityOf(JSON.parse(line.trim().replace(TRAILING_COMMA, EMPTY)), fields), at + 1);
    } catch {
      // a line that is not one entry (the header, or a file written by hand)
    }
  });
  return { entries, lineOf: (entry) => lines.get(identityOf(entry, fields)) ?? 1 };
}

export function writeBaseline(root, name, cases, fields) {
  const names = [fields.identity[0], fields.path, ...fields.identity.slice(1)];
  const places = new Map();
  for (const item of cases) {
    const place = placeOf(item, fields);
    const entry = places.get(place) ?? { ...Object.fromEntries(names.map((field) => [field, item[field]])), count: 0 };
    entry.count += 1;
    places.set(place, entry);
  }
  const sortKey = (entry) => [entry[fields.path], identityOf(entry, fields)].join(ID_JOIN);
  const entries = [...places.values()].sort((a, b) => order(sortKey(a), sortKey(b)));
  const body = entries.map((entry) => JSON.stringify(entry)).join(ENTRY_JOIN);
  const text = [HEADER, body, FOOTER].filter((part) => part !== EMPTY).join(NEWLINE) + NEWLINE;
  const file = join(root, name);
  if (!existsSync(file) || readFileSync(file, ENCODING) !== text) writeFileSync(file, text);
  return entries.length;
}

// A file that is gone and a file that is new, with the most cases in common, are one file that was renamed.
function renames(cases, entries, fields) {
  const present = new Set(cases.map((item) => item[fields.path]));
  const known = new Set(entries.map((entry) => entry[fields.path]));
  const gone = new Map();
  for (const entry of entries) {
    if (present.has(entry[fields.path])) continue;
    const held = gone.get(identityOf(entry, fields)) ?? [];
    held.push(entry);
    gone.set(identityOf(entry, fields), held);
  }
  const shared = new Map();
  const found = tally(cases.filter((item) => !known.has(item[fields.path])), (item) => placeOf(item, fields));
  const byPlace = new Map(cases.map((item) => [placeOf(item, fields), item]));
  for (const [place, count] of found) {
    const item = byPlace.get(place);
    for (const entry of gone.get(identityOf(item, fields)) ?? []) {
      const pair = [entry[fields.path], item[fields.path]].join(ID_JOIN);
      shared.set(pair, (shared.get(pair) ?? 0) + Math.min(count, entry.count));
    }
  }
  const newPathOf = new Map();
  const taken = new Set();
  for (const [pair] of [...shared].sort((a, b) => b[1] - a[1] || order(a[0], b[0]))) {
    const [from, to] = pair.split(ID_JOIN);
    if (newPathOf.has(from) || taken.has(to)) continue;
    newPathOf.set(from, to);
    taken.add(to);
  }
  return newPathOf;
}

/**
 * `grown`: the cases of the paths that grew, for each identity with more cases than its entries allow.
 * `stale`: the identities with fewer cases than their entries allow. Totals decide; paths only choose what to show.
 */
export function compare(cases, entries, fields) {
  const now = tally(cases, (item) => identityOf(item, fields));
  const allowed = tally(entries, (entry) => identityOf(entry, fields), countOf);
  const newPathOf = renames(cases, entries, fields);
  const moved = entries.map((entry) => ({ ...entry, [fields.path]: newPathOf.get(entry[fields.path]) ?? entry[fields.path] }));
  const here = tally(cases, (item) => placeOf(item, fields));
  const before = tally(moved, (entry) => placeOf(entry, fields), countOf);
  const grown = [];
  for (const item of cases) {
    const identity = identityOf(item, fields);
    const total = now.get(identity);
    const limit = allowed.get(identity) ?? 0;
    const place = placeOf(item, fields);
    if (total > limit && here.get(place) > (before.get(place) ?? 0)) grown.push({ item, now: total, allowed: limit });
  }
  const stale = [];
  const seen = new Set();
  for (const entry of entries) {
    const identity = identityOf(entry, fields);
    const total = now.get(identity) ?? 0;
    if (seen.has(identity) || total >= allowed.get(identity)) continue;
    seen.add(identity);
    stale.push({ item: entry, now: total, allowed: allowed.get(identity) });
  }
  return { grown, stale };
}

/** The identities that the baseline allows more often than the same file did at the base. */
export function growth(entries, baseEntries, fields) {
  const allowed = tally(entries, (entry) => identityOf(entry, fields), countOf);
  const before = tally(baseEntries, (entry) => identityOf(entry, fields), countOf);
  const seen = new Set();
  return entries.flatMap((entry) => {
    const identity = identityOf(entry, fields);
    const limit = before.get(identity) ?? 0;
    if (seen.has(identity) || allowed.get(identity) <= limit) return [];
    seen.add(identity);
    return [{ item: entry, now: allowed.get(identity), allowed: limit }];
  });
}

function git(root, ...args) {
  try {
    return execFileSync(GIT, [GitArgs.IN, root, ...args], QUIET);
  } catch {
    return null;
  }
}

function baseRefs(root, { base, devBranch }) {
  if (base) return [base];
  const hasOrigin = git(root, ...GitArgs.ORIGIN_URL) !== null;
  const tracked = (branch) => [ORIGIN, branch].join(PATH_JOIN);
  if (devBranch) return [hasOrigin ? tracked(devBranch) : devBranch];
  return hasOrigin ? [tracked(MAIN), MAIN] : [MAIN];
}

/**
 * ROOT/name at merge-base(base, HEAD): { entries, commit } with entries null when the file was not there.
 * Without the history: { note }, or CannotRun in CI.
 */
export function baselineAtBase(root, name, fields, options) {
  const refs = baseRefs(root, options);
  for (const ref of refs) {
    const commit = git(root, GitArgs.MERGE_BASE, ref, HEAD)?.trim();
    if (!commit) continue;
    if (!git(root, GitArgs.LIST, commit, GitArgs.PATHS, name)) return { entries: null, commit };
    const text = git(root, GitArgs.SHOW, [commit, HERE + name].join(AT_JOIN));
    if (text === null) break;
    return { entries: parseBaseline(text, name, fields), commit };
  }
  const problem = fill(MESSAGES.NO_BASE, { file: name, base: refs.join(LIST_JOIN) });
  if (!NOT_CI.has(process.env.CI ?? EMPTY)) throw new CannotRun(fill(MESSAGES.FETCH, { problem }));
  return { note: fill(MESSAGES.NOTE, { problem }) };
}
