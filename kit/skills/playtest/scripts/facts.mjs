// Facts a script can prove from the diff, and the order in which to read the files.

import { Change, Kind, Origin, SPACE, Severity, Side, Status, addedLines, baseName, linesOf, removedLines } from "./lib.mjs";
import { comparePaths, pairTests } from "./classify.mjs";
import { matcher } from "./config.mjs";

const Fact = Object.freeze({
  SKIP: "skip-added", FOCUS: "focus-added", TEST_DELETED: "test-deleted", SQL: "destructive-sql", ASSERTIONS: "assertions-removed",
  NEW_DEPENDENCY: "dependency-added", DEPENDENCY: "dependency-changed", UNTESTED: "untested-change", AREA: "area",
});

const MAX_QUOTED_CHARS = 100;
const BACKTICKS = /`/g;
const SPACES = /\s+/g;
const PLAIN_QUOTE = "'";

// Outside text inside a fact: one line, short, and without the backticks that would end its code span.
export function excerpt(text) {
  const flat = text.trim().replace(SPACES, SPACE).replace(BACKTICKS, PLAIN_QUOTE);
  return flat.length > MAX_QUOTED_CHARS ? `${flat.slice(0, MAX_QUOTED_CHARS)} ...` : flat;
}

export const fact = (kind, severity, file, text, line = null, side = undefined) =>
  ({ source: Origin.FACT, kind, severity, file: file.path, line, ...(side && { side }), text });

// ---------- tests ----------

const COMMENTED_OUT = /^\s*(?:\/\/|\/?\*|#(?!\[)|--)/;
const SKIPS = Object.freeze([
  /\b(?:it|test|describe|context|suite|bench)(?:\.\w+)*\.(?:skip|todo|fixme)\b/, /\bx(?:it|test|describe|context)\s*\(/,
  /@(?:Disabled|Ignore)\b/, /@(?:pytest\.mark|unittest)\.(?:skip|xfail)/, /\bpytest\.skip\s*\(/, /\.skipTest\s*\(/,
  /\b[tb]\.Skip(?:f|Now)?\s*\(/, /\[(?:Fact|Theory|Test)\b[^\]]*\bSkip\s*=/, /\[Ignore\b/, /#\[ignore\b/,
]);
const FOCUSES = Object.freeze([/\b(?:it|test|describe|context|suite)(?:\.\w+)*\.only\b/, /\bf(?:it|describe|context)\s*\(/]);
const ASSERTION = /\bexpect\w*\s*[(.]|\bassert\w*[\s(.!]|\bAssert\.|\bshould\b|\brequire\.\w+\(\s*t\b|\bt\.(?:Error|Fatal|Fail)/;

function testFacts(file) {
  if (file.status === Status.DELETED) return [fact(Fact.TEST_DELETED, Severity.HIGH, file, "This test file is deleted.")];
  const found = [];
  for (const line of addedLines(file)) {
    if (COMMENTED_OUT.test(line.s)) continue;
    if (SKIPS.some((form) => form.test(line.s))) found.push(fact(Fact.SKIP, Severity.HIGH, file, `This line skips a test: \`${excerpt(line.s)}\``, line.n, Side.NEW));
    if (FOCUSES.some((form) => form.test(line.s))) found.push(fact(Fact.FOCUS, Severity.HIGH, file, `This line makes only one test run: \`${excerpt(line.s)}\``, line.n, Side.NEW));
  }
  const asserts = (line) => ASSERTION.test(line.s) && !COMMENTED_OUT.test(line.s);
  const lost = removedLines(file).filter(asserts), gained = addedLines(file).filter(asserts);
  if (lost.length > gained.length) {
    found.push(fact(Fact.ASSERTIONS, Severity.MEDIUM, file,
      `This test lost ${lost.length} lines that check something and gained ${gained.length}. The first one removed: \`${excerpt(lost[0].s)}\``, lost[0].o, Side.OLD));
  }
  return found;
}

// ---------- SQL ----------

const SQL_FILES = Object.freeze(["*.sql"]);
const isSql = matcher(SQL_FILES);
const MIGRATIONS_AREA = "migrations";
const DESTRUCTIVE = /\bdrop\s+\w|\btruncate\b|\brename\s+(?:to|column|table|constraint|index)\b|\bdelete\s+from\b|\b(?:drop|rename|remove|truncate|delete)_?(?:table|column|index|constraint|schema|view|field)\w*\s*\(/i;

function sqlFacts(file) {
  if (!isSql(file.path) && !file.areas.includes(MIGRATIONS_AREA)) return [];
  return addedLines(file).filter((line) => DESTRUCTIVE.test(line.s) && !COMMENTED_OUT.test(line.s))
    .map((line) => fact(Fact.SQL, Severity.HIGH, file, `This line drops, renames or deletes stored data or its structure: \`${excerpt(line.s)}\``, line.n, Side.NEW));
}

// ---------- package.json ----------

const MANIFEST = "package.json";
const ENTRY = /^\s*"([^"]+)"\s*:\s*"([^"]*)"\s*,?\s*$/;
const DEPENDENCY_SECTIONS = Object.freeze(["dependencies", "devDependencies", "peerDependencies", "optionalDependencies"]);
const SECTION_OPEN = /^\s*"([^"]+)"\s*:\s*\{\s*$/;
const NOT_PACKAGES = new Set(["version", "node", "npm", "yarn", "pnpm", "packageManager"]);
const VERSION_LIKE = /^(?:[~^<>=v\s]*\d|\*$|latest$|next$|(?:workspace|npm|file|link|portal|patch|git|github|https?|catalog)[:+])/;

// The whole file at the head says which names are dependencies. Without it (a saved diff), the section line shown in the
// diff decides, and where none is shown, the look of the value.
function dependencyTest(file, headText) {
  try {
    const manifest = JSON.parse(headText);
    const names = new Set(DEPENDENCY_SECTIONS.flatMap((section) => Object.keys(manifest[section] ?? {})));
    return (line, [, name, version]) => names.has(name) && VERSION_LIKE.test(version);
  } catch { /* no head text, or not JSON: read the diff alone */ }
  const sectionOf = new Map();
  for (const hunk of file.hunks) {
    let section = null;
    for (const line of hunk.lines) { section = SECTION_OPEN.exec(line.s)?.[1] ?? section; sectionOf.set(line, section); }
  }
  return (line, [, name, version]) => {
    const section = sectionOf.get(line);
    return (section === null || DEPENDENCY_SECTIONS.includes(section)) && !NOT_PACKAGES.has(name) && VERSION_LIKE.test(version);
  };
}

function dependencyFacts(file, headText) {
  if (baseName(file.path) !== MANIFEST) return [];
  const isDependency = dependencyTest(file, headText);
  const before = new Map(removedLines(file).map((line) => ENTRY.exec(line.s)).filter(Boolean).map(([, name, version]) => [name, version]));
  return addedLines(file).flatMap((line) => {
    const entry = ENTRY.exec(line.s);
    if (!entry || !isDependency(line, entry)) return [];
    const [, name, version] = entry;
    if (!before.has(name)) return [fact(Fact.NEW_DEPENDENCY, Severity.MEDIUM, file, `New dependency: \`${excerpt([name, version].join(SPACE))}\``, line.n, Side.NEW)];
    if (before.get(name) === version) return [];
    return [fact(Fact.DEPENDENCY, Severity.LOW, file, `Version of \`${excerpt(name)}\` changed from \`${excerpt(before.get(name))}\` to \`${excerpt(version)}\`.`, line.n, Side.NEW)];
  });
}

// ---------- all facts ----------

const NO_TEST_FILES = Object.freeze(["*.config.*", "*.d.ts"]);
const needsNoTest = matcher(NO_TEST_FILES);

export function collectFacts(files, headText) {
  const tested = new Set(pairTests(files).values());
  const textOf = (path) => (headText && Object.hasOwn(headText, path) ? headText[path] : "");
  return files.filter((file) => file.kind !== Kind.NOISE).flatMap((file) => {
    const found = [...(file.kind === Kind.TEST ? testFacts(file) : []), ...sqlFacts(file), ...dependencyFacts(file, textOf(file.path))];
    if (file.kind === Kind.SOURCE && file.status !== Status.DELETED && !tested.has(file.path) && !needsNoTest(file.path)) {
      found.push(fact(Fact.UNTESTED, file.areas.length ? Severity.MEDIUM : Severity.LOW, file,
        "No test file with a matching name changed. A test under another name may still cover this file."));
    }
    for (const area of file.areas) found.push(fact(Fact.AREA, Severity.LOW, file, `This file is in the project's "${excerpt(area)}" area.`));
    return found;
  });
}

// ---------- reading order ----------

const Role = Object.freeze({ CODE: "code", TEST: "test", NOISE: "noise" });
const LAST_LAYER = "Other";
export const ORDER_RULE = "Files with a high pointer first, then by layer, then by path. A test follows its source, tests without one come later, noise is last.";

export function layerOf(path, layers) {
  const at = layers.findIndex((layer) => matcher(layer.paths)(path));
  return at < 0 ? { rank: layers.length, name: LAST_LAYER } : { rank: at, name: layers[at].name };
}

export function readingOrder(files, items, layers) {
  const pairs = pairTests(files);
  const high = new Set(items.filter((item) => item.severity === Severity.HIGH).map((item) => item.file));
  const testsOf = groupTests(pairs);
  const lifted = (path) => high.has(path) || (testsOf.get(path) ?? []).some((test) => high.has(test));
  const byPlace = (a, b) => lifted(b.path) - lifted(a.path) || a.layer.rank - b.layer.rank || comparePaths(a.path, b.path);

  const code = [], loneTests = [], noise = [];
  for (const { path, kind, noise: reason } of files) {
    if (kind === Kind.NOISE) noise.push({ path, role: Role.NOISE, why: `collapsed: ${reason}` });
    else if (kind === Kind.TEST) { if (!pairs.has(path)) loneTests.push({ path, layer: layerOf(path, layers) }); }
    else code.push({ path, layer: layerOf(path, layers) });
  }
  const entry = (role, reason) => ({ path, layer }) => ({ path, role, why: [lifted(path) ? "has a high pointer; " : "", reason, layer.name].join("") });
  const withTests = (each) => [entry(Role.CODE, "layer: ")(each), ...(testsOf.get(each.path) ?? []).sort(comparePaths)
    .map((path) => ({ path, role: Role.TEST, pairedWith: each.path, why: `test of ${each.path}` }))];
  code.sort(byPlace); loneTests.sort(byPlace); noise.sort((a, b) => comparePaths(a.path, b.path));
  const first = (list) => list.filter((each) => lifted(each.path)), rest = (list) => list.filter((each) => !lifted(each.path));
  const loneEntry = entry(Role.TEST, "test with no changed source, layer: ");
  return [...first(code).flatMap(withTests), ...first(loneTests).map(loneEntry), ...rest(code).flatMap(withTests), ...rest(loneTests).map(loneEntry), ...noise];
}

// Source path to the paths of its tests.
function groupTests(pairs) {
  const groups = new Map();
  for (const [test, source] of pairs) groups.set(source, [...(groups.get(source) ?? []), test]);
  return groups;
}

// ---------- lines a hunk takes away ----------

// Runs of removed lines per hunk: [{ first, last, texts }], in old line numbers.
export function removedRuns(hunk) {
  const runs = [];
  for (const line of hunk.lines) {
    if (line.t !== Change.DEL) continue;
    const run = runs.at(-1);
    if (run && line.o === run.last + 1) { run.last = line.o; run.texts.push(line.s); }
    else runs.push({ first: line.o, last: line.o, texts: [line.s] });
  }
  return runs;
}
export const shownText = (file) => linesOf(file).filter((line) => line.t !== Change.DEL).map((line) => line.s);
