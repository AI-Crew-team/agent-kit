// The baseline file behind load, compare and write: violations (debt to remove) and Go exceptions (lasting decisions).
// Only write changes the file.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { BASELINE_RULES, finding, key, LIMIT, Rule, SIZE_RULES } from "./report.mjs";
import { Broken } from "./settings.mjs";
import { shown, TOP } from "./tree.mjs";

const VERSION = 1;
const ENCODING = "utf8";
const TEXT = "string";
const TOP_SHOWN = ".";
const VIOLATION_KEYS = new Set(["rule", "path", "count"]);
const EXCEPTION_KEYS = new Set(["path", "reason", "production", "tests"]);
const SIDES = Object.freeze([["production", Rule.SIZE], ["tests", Rule.SIZE_TESTS]]);
const UPDATE = "Run check-structure with --update-baseline.";
const INDENT = "    ";
const NO_ENTRIES = "[]";

const require_ = (condition, message) => {
  if (!condition) throw new Broken(message);
};
const isText = (value) => typeof value === TEXT && value.trim() !== "";
const fromFile = (path) => (path === TOP_SHOWN ? TOP : path);

function checkKeys(file, entry, keys) {
  require_(entry && !Array.isArray(entry), `${file}: an entry is not an object.`);
  for (const name of Object.keys(entry)) require_(keys.has(name), `${file}: unknown key ${name}.`);
  require_(isText(entry.path), `${file}: an entry has no path.`);
}

export function load(file) {
  if (!existsSync(file)) return { file, exists: false, exceptions: [], violations: [] };
  let data;
  try {
    data = JSON.parse(readFileSync(file, ENCODING));
  } catch (error) {
    throw new Broken(`${file} cannot be read as JSON: ${error.message}`);
  }
  require_(data?.version === VERSION, `${file} is not a baseline of version ${VERSION}.`);
  require_(Array.isArray(data.exceptions) && Array.isArray(data.violations), `${file} needs the lists exceptions and violations.`);
  const violations = data.violations.map((entry) => {
    checkKeys(file, entry, VIOLATION_KEYS);
    require_(isText(entry.rule) && Number.isInteger(entry.count) && entry.count > 0, `${file}: the entry ${entry.path} needs a rule and a count.`);
    return { ...entry, path: fromFile(entry.path) };
  });
  const exceptions = data.exceptions.map((entry) => {
    checkKeys(file, entry, EXCEPTION_KEYS);
    require_(isText(entry.reason), `${file}: the exception ${entry.path} needs a reason.`);
    for (const [side] of SIDES) require_(Number.isInteger(entry[side]), `${file}: the exception ${entry.path} needs a ceiling for ${side}.`);
    return { ...entry, path: fromFile(entry.path) };
  });
  return { file, exists: true, exceptions, violations };
}

// the size cases an exception speaks for are not violations
export const exceptedIds = (stored) => new Set(stored.exceptions.flatMap(({ path }) => SIDES.map(([, rule]) => key(rule, path))));

function compareExceptions(stored, current, findings) {
  for (const exception of stored.exceptions) {
    const { path } = exception;
    require_(current.isGoFolder(path), `${stored.file}: an exception is only for a package under a Go profile, not ${shown(path)}.`);
    require_(!stored.violations.some((entry) => entry.path === path && SIZE_RULES.has(entry.rule)),
      `${stored.file}: ${shown(path)} is both an exception and a violation.`);
    let loose = false;
    let over = false;
    for (const [side, rule] of SIDES) {
      const found = current.cases.get(key(rule, path));
      const ceiling = exception[side];
      if (found && found.count > ceiling) {
        over = true;
        findings.push(finding(rule, path, found.observed, `the exception allows ${ceiling}`, "Move the new files out of the package."));
      } else if (ceiling !== (found?.count ?? LIMIT)) loose = true;
    }
    const needed = SIDES.some(([, rule]) => current.cases.has(key(rule, path)));
    if ((loose || !needed) && !over) {
      findings.push(finding(Rule.STALE_EXCEPTION, path, "the package holds fewer files than the exception allows",
        `a ceiling is the count, or ${LIMIT} for a side within the limit`, UPDATE));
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
    else if (found.count > entry.count) findings.push({ ...found, allowed: `the baseline allows ${entry.count}` });
    else if (found.count < entry.count) {
      findings.push(finding(Rule.STALE_BASELINE, found.path, `${found.rule} now counts ${found.count}`, `the baseline says ${entry.count}`, UPDATE));
    } else baselined.add(id);
  }
  for (const [id, entry] of entries) {
    if (current.cases.has(id) && BASELINE_RULES.has(entry.rule)) continue;
    findings.push(finding(Rule.STALE_BASELINE, entry.path, `no ${entry.rule} case here`, "every entry matches a case", UPDATE));
  }
  return { findings, baselined };
}

const bytes = (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b));

function render(exceptions, violations) {
  const block = (list) => (list.length ? `[\n${list.map((entry) => INDENT + JSON.stringify(entry)).join(",\n")}\n  ]` : NO_ENTRIES);
  return `{\n  "version": ${VERSION},\n  "exceptions": ${block(exceptions)},\n  "violations": ${block(violations)}\n}\n`;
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
