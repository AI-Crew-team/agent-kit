// Nobody raises the numbers by hand: the tree at the merge base, analysed with today's settings, says how far each case
// is allowed. A moved or split pile is no growth; a new file in a growing pile is, and so is a rise of the total.
import { analyse } from "./analyse.mjs";
import { exceptedIds } from "./baseline.mjs";
import { finding, key, LIMIT, Rule, SIZE_RULES, some } from "./report.mjs";
import { Broken } from "./settings.mjs";
import { parentOf, shown } from "./tree.mjs";

const NOT_CI = new Set(["", "false", "0"]);
const ORIGIN = "origin/";
const SIDE_RULES = Object.freeze([["production", Rule.SIZE], ["tests", Rule.SIZE_TESTS]]);
const HOW_TO_FETCH = 'Fetch the history: GitLab GIT_DEPTH: "0", GitHub checkout fetch-depth: 0, or git fetch --unshallow.';

const inCi = () => process.env.CI !== undefined && !NOT_CI.has(process.env.CI);
const floor = (rule) => (SIZE_RULES.has(rule) ? LIMIT : 0);

function mergeBase(repository, options, settings) {
  const branch = settings.devBranch ?? settings.defaultBranch;
  const ref = options.base ?? settings.base ?? (repository.hasOrigin() ? ORIGIN + branch : branch);
  const commit = repository.commit(ref);
  if (!commit) return { reason: `the base ${ref} cannot be resolved.` };
  const merge = repository.mergeBase(commit);
  return merge ? { merge } : { reason: `the base ${ref} has no common commit with HEAD (a shallow clone?).` };
}

// which of a case's files were not there before, in this case or another of its rule
function fresh(found, past, renames) {
  const members = new Set([...past.cases.values()].filter((old) => old.rule === found.rule).flatMap((old) => old.files));
  return found.files.filter((path) => {
    const was = renames.get(path) ?? (past.sources.has(path) ? path : null);
    if (was === null) return true;
    return parentOf(was) !== parentOf(path) && !members.has(was);
  });
}

function growth(current, past, renames, excepted) {
  const findings = [];
  const rules = new Map();
  const excess = (found) => Math.max(0, found.count - floor(found.rule));
  const tally = (rule) => {
    if (!rules.has(rule)) rules.set(rule, { now: 0, before: 0, grown: [], reported: false });
    return rules.get(rule);
  };
  for (const [id, old] of past.cases) if (!excepted.has(id)) tally(old.rule).before += excess(old);
  for (const [id, found] of current.cases) {
    if (excepted.has(id)) continue;
    const rule = tally(found.rule);
    rule.now += excess(found);
    const old = past.cases.get(id)?.count ?? floor(found.rule);
    if (found.count <= old) continue;
    rule.grown.push(found);
    const added = fresh(found, past, renames);
    if (!added.length) continue;
    rule.reported = true;
    findings.push(finding(Rule.GROWTH, found.path, `${found.rule} grew to ${found.count} with new files: ${some(added)}`,
      `at the base it was ${old}`, "A baselined case may only shrink: put new files in a folder of their own."));
  }
  for (const [name, rule] of rules) {
    if (rule.now <= rule.before || rule.reported || !rule.grown.length) continue;
    findings.push(finding(Rule.GROWTH, rule.grown[0].path,
      `the ${name} total above the limit rose; grown: ${rule.grown.map((found) => shown(found.path)).join(", ")}`,
      `${rule.now} now, ${rule.before} at the base`, "Moving files may not add to the total: split the piles that grew."));
  }
  return findings;
}

// a side that was already over the limit keeps at most that ceiling
function ceilings(stored, past) {
  return stored.exceptions.flatMap((exception) => SIDE_RULES.flatMap(([side, rule]) => {
    const old = past.cases.get(key(rule, exception.path))?.count;
    if (old === undefined || exception[side] <= old) return [];
    return [finding(Rule.GROWTH, exception.path, `the exception raises ${side} to ${exception[side]}`, `at the base it was ${old}`,
      "An exception may not allow more than the package already held.")];
  }));
}

export function history(repository, options, settings, profiles, current, stored) {
  const { merge, reason } = mergeBase(repository, options, settings);
  if (!merge) {
    if (inCi()) throw new Broken(`the history check cannot run: ${reason} ${HOW_TO_FETCH}`);
    return { findings: [], unavailable: reason };
  }
  if (!current.cases.size && !stored.exceptions.length) return { findings: [], unavailable: null };
  const past = analyse(repository.tree(merge), settings, profiles);
  return {
    findings: [...growth(current, past, repository.renames(merge), exceptedIds(stored)), ...ceilings(stored, past)],
    unavailable: null,
  };
}
