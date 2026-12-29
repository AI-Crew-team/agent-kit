// The words of the output: rule names, the line of one finding, and what a run prints.

export const LIMIT = 12;
export const Exit = Object.freeze({ CLEAN: 0, FINDINGS: 1, BROKEN: 2 });
export const Rule = Object.freeze({
  SIZE: "folder-size",
  SIZE_TESTS: "folder-size-tests",
  FAMILY_NAME: "family-name",
  FAMILY_DEPTH: "family-depth",
  MODULE_LAYER: "module-layer",
  MODULE_ENTRY: "module-entry",
  TEST_PLACE: "test-place",
  NO_PROFILE: "no-profile",
  UNKNOWN_PROFILE: "unknown-profile",
  UNSUPPORTED: "unsupported-source",
  UNOWNED_BUILD: "unowned-build",
  UNOWNED: "unowned",
  STALE_SETTING: "stale-setting",
  HIDES_PROGRAM: "exclusion-hides-program",
  STALE_BASELINE: "stale-baseline",
  GROWTH: "baseline-growth",
  STALE_EXCEPTION: "stale-exception",
});
export const SIZE_RULES = new Set([Rule.SIZE, Rule.SIZE_TESTS]);
// rules 1 to 6: the ones a baseline may hold
export const BASELINE_RULES = new Set([
  Rule.SIZE, Rule.SIZE_TESTS, Rule.FAMILY_NAME, Rule.FAMILY_DEPTH, Rule.MODULE_LAYER, Rule.MODULE_ENTRY, Rule.TEST_PLACE,
]);

const PREFIX = "check-structure:";
const NAMES_SHOWN = 3;
const BASELINED = " (baseline)";
const CONTROL = /[\u0000-\u001f\u007f]/g;
const JOIN = ", ";
const TOP_SHOWN = ".";
const KEY_SEPARATOR = "\0";
const NEWLINE = "\n";

export const key = (first, second) => [first, second].join(KEY_SEPARATOR);

// the first few names, then how many more
export function some(names) {
  const more = names.length - NAMES_SHOWN;
  return names.slice(0, NAMES_SHOWN).join(JOIN) + (more > 0 ? ` and ${more} more` : "");
}

export const finding = (rule, path, observed, allowed, remedy) => ({ rule, path, observed, allowed, remedy });

const printable = (text) => text.replace(CONTROL, (char) => JSON.stringify(char).slice(1, -1));
const line = ({ rule, path, observed, allowed, remedy }) => printable(`${PREFIX} ${rule} ${path || TOP_SHOWN}: ${observed}; ${allowed}. ${remedy}`);
const byBytes = (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b));

export function printReport({ current, state, past, list }) {
  const lines = [...current.findings, ...state.findings, ...past.findings].map(line);
  if (list) {
    const reported = new Set(state.findings.map((found) => key(found.rule, found.path)));
    for (const [id, found] of current.cases) {
      if (!reported.has(id)) lines.push(line(found) + (state.baselined.has(id) ? BASELINED : ""));
    }
  }
  const sorted = [...new Set(lines)].sort(byBytes);
  const out = [...sorted];
  if (list) out.push(...current.warnings.map(printable));
  else if (sorted.length) {
    out.push(`${state.baselined.size} baselined cases, ${current.warnings.length} warnings, ${current.families} one-file families (--list shows them).`);
  }
  out.push(...current.notes.map((note) => `note: ${note}`));
  if (past.unavailable) out.push(`note: the history check did not run: ${past.unavailable}`);
  if (out.length) process.stdout.write(out.join(NEWLINE) + NEWLINE);
  if (list) return Exit.CLEAN;
  return sorted.length ? Exit.FINDINGS : Exit.CLEAN;
}
