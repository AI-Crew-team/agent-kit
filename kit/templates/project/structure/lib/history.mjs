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
const HOW_TO_FETCH = 'Fetch the history: GIT_DEPTH: "0", fetch-depth: 0 or your CI\'s own setting, or git fetch --unshallow.';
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

// the place most moved files among these were renamed from, or undefined; placeOf names the old place of one rename. Only
// the moved files vote, so many new files in the same change cannot hide where a folder came from
function renamedFrom(files, renames, placeOf) {
  const moved = files.filter((path) => renames.has(path));
  const votes = new Map();
  for (const path of moved) {
    const old = placeOf(renames.get(path), path);
    votes.set(old, (votes.get(old) ?? 0) + 1);
  }
  const [best] = [...votes].sort((a, b) => b[1] - a[1]);
  return best && best[1] > moved.length * MAJORITY ? best[0] : undefined;
}

// Whether a path of the base left the top folder for the root at this path: it starts with a first folder name that stands
// in the new place, or that a moved file there really came from (a folder may be renamed on the way). A file renamed to
// somewhere else, and another registered part or root, stay where they were
function leftTop(path, files, renames, registered) {
  const origins = files.filter((file) => renames.has(file)).map((file) => renames.get(file));
  const names = new Set([...files.map((file) => relativeTo(file, path)), ...origins].map((place) => segmentsOf(place)[0]));
  const elsewhere = new Set([...renames].filter(([file]) => !within(file, path)).map(([, was]) => was));
  const others = [...registered].filter((other) => other !== TOP && other !== path);
  return (was) => names.has(segmentsOf(was)[0]) && !elsewhere.has(was) && !others.some((other) => within(was, other));
}

// A part or root renamed together with its path in the settings has no file at the base: its place there is the folder
// most of its moved files came from. The top folder holds every path, so from there only some of them left it.
function movedRoots(settings, before, now, renames) {
  const registered = new Set([...settings.parts, ...settings.roots].map((root) => root.path));
  return [...registered].flatMap((path) => {
    if (path === TOP || before.some((entry) => within(entry.path, path))) return [];
    const files = now.map((entry) => entry.path).filter((file) => within(file, path));
    const old = renamedFrom(files, renames, (was, file) => placeBefore(was, relativeTo(file, path)));
    if (old === undefined || registered.has(old)) return [];
    const left = old === TOP ? leftTop(path, files, renames, registered) : (was) => within(was, old);
    return [{ path, old, left }];
  });
}

// the base tree and the renames with each moved root already at today's place, so both sides name a case alike
function atTodaysPlaces(settings, snapshot, now, renames) {
  const moved = movedRoots(settings, snapshot.entries, now, renames).sort((a, b) => b.old.length - a.old.length);
  const tracked = new Set(now.map((entry) => entry.path));
  const today = (path) => {
    const root = !tracked.has(path) && moved.find(({ left }) => left(path));
    return root ? join(root.path, relativeTo(path, root.old)) : path;
  };
  return {
    snapshot: { ...snapshot, entries: snapshot.entries.map((entry) => ({ ...entry, path: today(entry.path) })) },
    renames: new Map([...renames].map(([path, was]) => [path, today(was)])),
  };
}

// where a file was at the base, or null when it is new
const placeAtBase = (path, past, renames) => renames.get(path) ?? (past.sources.has(path) ? path : null);

// the files in any case of a rule at the base
const casedAtBase = (past, rule) => new Set([...past.cases.values()].filter((old) => old.rule === rule).flatMap((old) => old.files));

// which of a case's files were not there before, in this case or another of its rule
function fresh(found, past, renames) {
  const members = casedAtBase(past, found.rule);
  return found.files.filter((path) => {
    const was = placeAtBase(path, past, renames);
    if (was === null) return true;
    return parentOf(was) !== parentOf(path) && !members.has(was);
  });
}

function growth(current, past, renames, excepted) {
  const findings = [];
  const rules = new Map();
  const excess = (rule, count) => Math.max(0, count - floor(rule));
  const tally = (rule) => {
    if (!rules.has(rule)) rules.set(rule, { now: 0, before: 0, grown: [], reported: false });
    return rules.get(rule);
  };
  for (const old of past.cases.values()) tally(old.rule).before += excess(old.rule, old.count);
  for (const [id, found] of current.cases) {
    const rule = tally(found.rule);
    const old = past.cases.get(id)?.count ?? floor(found.rule);
    // an excepted package adds only what it took from the cases of the base: its own growth is the ceiling's business
    if (excepted.has(id)) {
      const members = casedAtBase(past, found.rule);
      const held = found.files.filter((path) => members.has(placeAtBase(path, past, renames)));
      rule.now += excess(found.rule, held.length);
      if (held.length > old) rule.grown.push(found);
      continue;
    }
    rule.now += excess(found.rule, found.count);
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

const filesIn = (tree, folder) => [...tree.sources].filter((path) => parentOf(path) === folder);

// the folder a package had at the base: its own, or when that held no file, the one it was renamed from
function packageBefore(path, current, past, renames) {
  if (filesIn(past, path).length) return path;
  return renamedFrom(filesIn(current, path), renames, parentOf) ?? path;
}

// A side that was already over the limit keeps at most that ceiling. A ceiling above today's count is stale and comes down to
// it, so the count is what is judged: files the program stopped counting must not turn an old ceiling into a raised one
function ceilings(stored, current, past, renames) {
  return stored.exceptions.flatMap((exception) => {
    const before = packageBefore(exception.path, current, past, renames);
    return SIDES.flatMap(([side, rule]) => {
      const old = past.cases.get(key(rule, before))?.count;
      const count = Math.min(exception[side], current.cases.get(key(rule, exception.path))?.count ?? LIMIT);
      if (old === undefined || count <= old) return [];
      const raised = fill(Message.RAISED, { side, count });
      return [finding(Rule.GROWTH, exception.path, raised, fill(Message.WAS, { count: old }), Message.NO_MORE)];
    });
  });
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
    findings: [...growth(current, past, base.renames, exceptedIds(stored)), ...ceilings(stored, current, past, base.renames)],
    unavailable: null,
  };
}
