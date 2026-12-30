// Nobody raises the numbers by hand: the tree at the merge base, analysed with today's settings, says how far each case
// is allowed. A moved or split pile is no growth; a new file in a growing pile is, and so is a rise of the total.
import { analyse } from "./analyse.mjs";
import { exceptedIds, SIDES } from "./baseline.mjs";
import { finding, key, LIMIT, Rule, SIZE_RULES, some } from "./report.mjs";
import { Broken } from "./settings.mjs";
import { join, parentOf, relativeTo, segmentsOf, SEP, shown, TOP, within } from "./tree.mjs";
import { LIST_JOIN } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const MAJORITY = 0.5;
const NOT_CI = new Set(["", "false", "0"]);
const ORIGIN = "origin/";
const HOW_TO_FETCH = 'Fetch the history: GitLab GIT_DEPTH: "0", GitHub checkout fetch-depth: 0, or git fetch --unshallow.';
const Message = Object.freeze({
  UNRESOLVED: "the base {ref} cannot be resolved.",
  UNRELATED: "the base {ref} has no common commit with HEAD (a shallow clone?).",
  GREW: "{rule} grew to {count} with new files: {names}",
  WAS: "at the base it was {count}",
  ONLY_SHRINK: "A baselined case may only shrink: put new files in a folder of their own.",
  TOTAL_ROSE: "the {rule} total above the limit rose; grown: {paths}",
  TOTALS: "{now} now, {before} at the base",
  SPLIT: "Moving files may not add to the total: split the piles that grew.",
  RAISED: "the exception raises {side} to {count}",
  NO_MORE: "An exception may not allow more than the package already held.",
  CANNOT_RUN: "the history check cannot run: {reason} {howToFetch}",
});

const inCi = () => process.env.CI !== undefined && !NOT_CI.has(process.env.CI);
const floor = (rule) => (SIZE_RULES.has(rule) ? LIMIT : 0);

function mergeBase(repository, options, settings) {
  const branch = settings.devBranch ?? settings.defaultBranch;
  const ref = options.base ?? settings.base ?? (repository.hasOrigin() ? ORIGIN + branch : branch);
  const commit = repository.commit(ref);
  if (!commit) return { reason: fill(Message.UNRESOLVED, { ref }) };
  const merge = repository.mergeBase(commit);
  return merge ? { merge } : { reason: fill(Message.UNRELATED, { ref }) };
}

// the folder a moved file was renamed from, taken to be its root: the same path below it, or else the same depth
function placeBefore(was, rest) {
  if (was.endsWith(SEP + rest)) return was.slice(0, -(SEP + rest).length);
  return segmentsOf(was).slice(0, -segmentsOf(rest).length).join(SEP);
}

// A part or root renamed together with its path in the settings has no file at the base: its place there is the folder
// most of its files were renamed from. Returns [today's place, the place at the base] pairs.
function movedRoots(settings, before, now, renames) {
  const registered = new Set([...settings.parts, ...settings.roots].map((root) => root.path));
  return [...registered].flatMap((path) => {
    if (path === TOP || before.some((entry) => within(entry.path, path))) return [];
    const files = now.filter((entry) => within(entry.path, path));
    const votes = new Map();
    for (const file of files) {
      const was = renames.get(file.path);
      if (!was) continue;
      const old = placeBefore(was, relativeTo(file.path, path));
      if (old !== TOP && !registered.has(old)) votes.set(old, (votes.get(old) ?? 0) + 1);
    }
    const [best] = [...votes].sort((a, b) => b[1] - a[1]);
    return best && best[1] > files.length * MAJORITY ? [[path, best[0]]] : [];
  });
}

// the base tree and the renames with each moved root already at today's place, so both sides name a case alike
function atTodaysPlaces(settings, snapshot, now, renames) {
  const moved = movedRoots(settings, snapshot.entries, now, renames).sort((a, b) => b[1].length - a[1].length);
  const today = (path) => {
    const pair = moved.find(([, old]) => within(path, old));
    return pair ? join(pair[0], relativeTo(path, pair[1])) : path;
  };
  return {
    snapshot: { ...snapshot, entries: snapshot.entries.map((entry) => ({ ...entry, path: today(entry.path) })) },
    renames: new Map([...renames].map(([path, was]) => [path, today(was)])),
  };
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
    const grew = fill(Message.GREW, { rule: found.rule, count: found.count, names: some(added) });
    findings.push(finding(Rule.GROWTH, found.path, grew, fill(Message.WAS, { count: old }), Message.ONLY_SHRINK));
  }
  for (const [name, rule] of rules) {
    if (rule.now <= rule.before || rule.reported || !rule.grown.length) continue;
    const paths = rule.grown.map((found) => shown(found.path)).join(LIST_JOIN);
    findings.push(finding(Rule.GROWTH, rule.grown[0].path, fill(Message.TOTAL_ROSE, { rule: name, paths }),
      fill(Message.TOTALS, { now: rule.now, before: rule.before }), Message.SPLIT));
  }
  return findings;
}

// a side that was already over the limit keeps at most that ceiling
function ceilings(stored, past) {
  return stored.exceptions.flatMap((exception) => SIDES.flatMap(([side, rule]) => {
    const old = past.cases.get(key(rule, exception.path))?.count;
    if (old === undefined || exception[side] <= old) return [];
    const raised = fill(Message.RAISED, { side, count: exception[side] });
    return [finding(Rule.GROWTH, exception.path, raised, fill(Message.WAS, { count: old }), Message.NO_MORE)];
  }));
}

export function history(repository, options, settings, profiles, current, stored) {
  const { merge, reason } = mergeBase(repository, options, settings);
  if (!merge) {
    if (inCi()) throw new Broken(fill(Message.CANNOT_RUN, { reason, howToFetch: HOW_TO_FETCH }));
    return { findings: [], unavailable: reason };
  }
  if (!current.cases.size && !stored.exceptions.length) return { findings: [], unavailable: null };
  const base = atTodaysPlaces(settings, repository.tree(merge), repository.index().entries, repository.renames(merge));
  const past = analyse(base.snapshot, settings, profiles);
  return {
    findings: [...growth(current, past, base.renames, exceptedIds(stored)), ...ceilings(stored, past)],
    unavailable: null,
  };
}
