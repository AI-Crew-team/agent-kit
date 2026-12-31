// The baseline file behind load, compare and write: violations (debt to remove) and Go exceptions (lasting decisions).
// Only write changes the file.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { BASELINE_RULES, finding, key, LIMIT, Rule, SIZE_RULES } from "./report.mjs";
import { Broken, isText } from "./settings.mjs";
import { shown, TOP } from "./tree.mjs";
import { ENCODING, HERE } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const VERSION = 1;
const VIOLATION_KEYS = new Set(["rule", "path", "count"]);
const EXCEPTION_KEYS = new Set(["path", "reason", "production", "tests"]);
export const SIDES = Object.freeze([["production", Rule.SIZE], ["tests", Rule.SIZE_TESTS]]);
const Message = Object.freeze({
  UPDATE: "Run check-structure with --update-baseline.",
  NOT_OBJECT: "{file}: an entry is not an object.",
  UNKNOWN_KEY: "{file}: unknown key {name}.",
  NO_PATH: "{file}: an entry has no path.",
  NOT_JSON: "{file} cannot be read as JSON: {error}",
  WRONG_VERSION: "{file} is not a baseline of version {version}.",
  NO_LISTS: "{file} needs the lists exceptions and violations.",
  NEEDS_RULE: "{file}: the entry {path} needs a rule and a count.",
  NEEDS_REASON: "{file}: the exception {path} needs a reason.",
  NEEDS_CEILING: "{file}: the exception {path} needs a ceiling for {side}.",
  NOT_GO: "{file}: an exception is only for a package under a Go profile, not {path}.",
  BOTH: "{file}: {path} is both an exception and a violation.",
  EXCEPTION_ALLOWS: "the exception allows {ceiling}",
  MOVE_OUT: "Move the new files out of the package.",
  FEWER: "the package holds fewer files than the exception allows",
  CEILING: "a ceiling is the count, or {limit} for a side within the limit",
  BASELINE_ALLOWS: "the baseline allows {count}",
  NOW_COUNTS: "{rule} now counts {count}",
  BASELINE_SAYS: "the baseline says {count}",
  NO_CASE: "no {rule} case here",
  ENTRY_ALLOWED: "every entry matches a case",
});
// the text of the baseline file, one entry a line
const Layout = Object.freeze({
  ENTRY_INDENT: "    ",
  ENTRY_JOIN: ",\n",
  EMPTY: "[]",
  LIST: "[\n{entries}\n  ]",
  FILE: '{\n  "version": {version},\n  "exceptions": {exceptions},\n  "violations": {violations}\n}\n',
});

const require_ = (condition, message) => {
  if (!condition) throw new Broken(message);
};
const fromFile = (path) => (path === HERE ? TOP : path);

function checkKeys(file, entry, keys) {
  require_(entry && !Array.isArray(entry), fill(Message.NOT_OBJECT, { file }));
  for (const name of Object.keys(entry)) require_(keys.has(name), fill(Message.UNKNOWN_KEY, { file, name }));
  require_(isText(entry.path), fill(Message.NO_PATH, { file }));
}

export function load(file) {
  if (!existsSync(file)) return { file, exists: false, exceptions: [], violations: [] };
  let data;
  try {
    data = JSON.parse(readFileSync(file, ENCODING));
  } catch (error) {
    throw new Broken(fill(Message.NOT_JSON, { file, error: error.message }));
  }
  require_(data?.version === VERSION, fill(Message.WRONG_VERSION, { file, version: VERSION }));
  require_(Array.isArray(data.exceptions) && Array.isArray(data.violations), fill(Message.NO_LISTS, { file }));
  const violations = data.violations.map((entry) => {
    checkKeys(file, entry, VIOLATION_KEYS);
    require_(isText(entry.rule) && Number.isInteger(entry.count) && entry.count > 0, fill(Message.NEEDS_RULE, { file, path: entry.path }));
    return { ...entry, path: fromFile(entry.path) };
  });
  const exceptions = data.exceptions.map((entry) => {
    checkKeys(file, entry, EXCEPTION_KEYS);
    require_(isText(entry.reason), fill(Message.NEEDS_REASON, { file, path: entry.path }));
    for (const [side] of SIDES) require_(Number.isInteger(entry[side]), fill(Message.NEEDS_CEILING, { file, path: entry.path, side }));
    return { ...entry, path: fromFile(entry.path) };
  });
  return { file, exists: true, exceptions, violations };
}

// the size cases an exception speaks for are not violations
export const exceptedIds = (stored) => new Set(stored.exceptions.flatMap(({ path }) => SIDES.map(([, rule]) => key(rule, path))));

function compareExceptions(stored, current, findings) {
  for (const exception of stored.exceptions) {
    const { path } = exception;
    require_(current.isGoFolder(path), fill(Message.NOT_GO, { file: stored.file, path: shown(path) }));
    require_(!stored.violations.some((entry) => entry.path === path && SIZE_RULES.has(entry.rule)),
      fill(Message.BOTH, { file: stored.file, path: shown(path) }));
    let loose = false;
    let over = false;
    for (const [side, rule] of SIDES) {
      const found = current.cases.get(key(rule, path));
      const ceiling = exception[side];
      if (found && found.count > ceiling) {
        over = true;
        findings.push(finding(rule, path, found.observed, fill(Message.EXCEPTION_ALLOWS, { ceiling }), Message.MOVE_OUT));
      } else if (ceiling !== (found?.count ?? LIMIT)) loose = true;
    }
    const needed = SIDES.some(([, rule]) => current.cases.has(key(rule, path)));
    if ((loose || !needed) && !over) {
      findings.push(finding(Rule.STALE_EXCEPTION, path, Message.FEWER, fill(Message.CEILING, { limit: LIMIT }), Message.UPDATE));
    }
  }
}

export function compare(stored, current) {
  const findings = [];
  const baselined = new Set();
  const entries = new Map(stored.violations.map((entry) => [key(entry.rule, entry.path), entry]));
  const excepted = exceptedIds(stored);
  compareExceptions(stored, current, findings);
  for (const [id, found] of current.cases) {
    if (excepted.has(id)) continue;
    const entry = entries.get(id);
    if (!entry) findings.push(found);
    else if (found.count > entry.count) findings.push({ ...found, allowed: fill(Message.BASELINE_ALLOWS, { count: entry.count }) });
    else if (found.count < entry.count) {
      const observed = fill(Message.NOW_COUNTS, { rule: found.rule, count: found.count });
      findings.push(finding(Rule.STALE_BASELINE, found.path, observed, fill(Message.BASELINE_SAYS, { count: entry.count }), Message.UPDATE));
    } else baselined.add(id);
  }
  for (const [id, entry] of entries) {
    if (current.cases.has(id) && BASELINE_RULES.has(entry.rule)) continue;
    findings.push(finding(Rule.STALE_BASELINE, entry.path, fill(Message.NO_CASE, { rule: entry.rule }), Message.ENTRY_ALLOWED, Message.UPDATE));
  }
  return { findings, baselined };
}

const bytes = (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b));

function render(exceptions, violations) {
  const lines = (list) => list.map((entry) => Layout.ENTRY_INDENT + JSON.stringify(entry)).join(Layout.ENTRY_JOIN);
  const block = (list) => (list.length ? fill(Layout.LIST, { entries: lines(list) }) : Layout.EMPTY);
  return fill(Layout.FILE, { version: VERSION, exceptions: block(exceptions), violations: block(violations) });
}

// today's counts; ceilings only go down; an exception is never created
export function write(stored, current) {
  const excepted = exceptedIds(stored);
  const violations = [...current.cases]
    .filter(([id]) => !excepted.has(id))
    .map(([, { rule, path, count }]) => ({ rule, path, count }))
    .sort((a, b) => bytes(a.rule, b.rule) || bytes(a.path, b.path));
  const exceptions = stored.exceptions
    .filter(({ path }) => SIDES.some(([, rule]) => current.cases.has(key(rule, path))))
    .map((exception) => {
      const lowered = { ...exception };
      for (const [side, rule] of SIDES) {
        lowered[side] = Math.min(exception[side], current.cases.get(key(rule, exception.path))?.count ?? LIMIT);
      }
      return lowered;
    })
    .sort((a, b) => bytes(a.path, b.path));
  const file = (list) => list.map((entry) => ({ ...entry, path: shown(entry.path) }));
  writeFileSync(stored.file, render(file(exceptions), file(violations)));
  return { file: stored.file, exists: true, exceptions, violations };
}
