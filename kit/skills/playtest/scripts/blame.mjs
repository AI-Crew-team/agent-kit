// Names the commit that last changed the lines a hunk takes away. Only for a range: there the diff and the history come
// from the same two commits, so the old line numbers are right.

import { GIT, Kind, NEWLINE, Severity, Side, Status, run } from "./lib.mjs";
import { excerpt, fact, removedRuns } from "./facts.mjs";

const KIND = "blame";
const MAX_HUNKS = 10;
const Commits = Object.freeze({ ONE: "commit", MANY: "commits" });
const SHORT_SHA = 7;
const BLAME = Object.freeze(["-c", "blame.ignoreRevsFile=", "blame", "-w", "-M", "--porcelain"]);
const RANGE = "-L";
const PATHS_FOLLOW = "--";
const COMMIT_LINE = /^([0-9a-f]{40,64}) \d+ \d+/;
const Field = Object.freeze({ TIME: "committer-time ", SUBJECT: "summary ", CONTENT: "\t" });

function readPorcelain(text) {
  const commits = new Map(), lines = [];
  let commit = null;
  for (const row of text.split(NEWLINE)) {
    const sha = COMMIT_LINE.exec(row)?.[1];
    if (row.startsWith(Field.CONTENT)) { lines.push(row.slice(1)); commit.lines++; }
    else if (sha) { commit = commits.get(sha) ?? { sha, lines: 0, time: 0, subject: "" }; commits.set(sha, commit); }
    else if (row.startsWith(Field.TIME)) commit.time = Number(row.slice(Field.TIME.length));
    else if (row.startsWith(Field.SUBJECT)) commit.subject = row.slice(Field.SUBJECT.length);
  }
  return { commits: [...commits.values()], lines };
}

function blameHunk(file, hunk, rev) {
  const runs = removedRuns(hunk);
  const ranges = runs.flatMap((lines) => [RANGE, [lines.first, lines.last].join()]);
  const { commits, lines } = readPorcelain(run(GIT, [...BLAME, ...ranges, rev, PATHS_FOLLOW, file.oldPath]));
  if (lines.join(NEWLINE) !== runs.flatMap((each) => each.texts).join(NEWLINE)) return null;
  const [main, ...others] = commits.sort((a, b) => b.lines - a.lines || b.time - a.time);
  const also = others.length ? ` and ${others.length} other ${others.length === 1 ? Commits.ONE : Commits.MANY}` : "";
  return fact(KIND, Severity.LOW, file, `The lines removed here were last changed in ${main.sha.slice(0, SHORT_SHA)} "${excerpt(main.subject)}"${also}.`, runs[0].first, Side.OLD);
}

export function blameFacts(files, order, rev) {
  const byPath = new Map(files.map((file) => [file.path, file]));
  return order.map((entry) => byPath.get(entry.path))
    .filter((file) => file.kind !== Kind.NOISE && file.status !== Status.ADDED && !file.binary)
    .flatMap((file) => file.hunks.filter((hunk) => removedRuns(hunk).length).map((hunk) => ({ file, hunk })))
    .slice(0, MAX_HUNKS)
    .flatMap(({ file, hunk }) => { try { return blameHunk(file, hunk, rev) ?? []; } catch { return []; } });
}
