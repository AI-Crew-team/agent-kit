// Every call of git. Listings use -z, contents come from one cat-file process, and paths are relative to the checked folder.
import { spawnSync } from "node:child_process";
import { Broken } from "./settings.mjs";
import { ENCODING, LINE_END, WORD_GAP } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const GIT = "git";
const IN_FOLDER = "-C";
const Git = Object.freeze({
  BLOBS: ["cat-file", "--batch"],
  TOP: ["rev-parse", "--show-toplevel"],
  INDEX: ["ls-files", "-s", "-z"],
  TREE: ["ls-tree", "-r", "-z"],
  ORIGIN: ["config", "--get", "remote.origin.url"],
  COMMIT: ["rev-parse", "--verify", "--quiet", "--end-of-options"],
  MERGE_BASE: ["merge-base"],
  RENAMES: ["diff-index", "--cached", "--name-status", "-z", "-M", "-l0", "--relative"],
});
const HEAD = "HEAD";
const COMMIT_SUFFIX = "^{commit}";
const MAX_OUTPUT = 1024 ** 3;
const NUL = "\0";
const TAB = "\t";
const Mode = Object.freeze({ SYMLINK: "120000", SUBMODULE: "160000", EXECUTABLE: "100755" });
const SKIPPED_MODES = new Set([Mode.SYMLINK, Mode.SUBMODULE]);
const RENAME_STATUS = "R";
const COPY_STATUS = "C";
const SHA_FIELD = Object.freeze({ INDEX: 1, TREE: 2 });
const MISSING_OBJECT = "missing";
const Message = Object.freeze({
  NOT_STARTED: "git could not be started ({error}).",
  FAILED: "git {command} failed: {error}",
  NO_OBJECT: "git has no object {sha}; fetch it, or check the clone with git fsck.",
  NO_TREE: "{folder} is not inside a git work tree ({error}).",
});

function run(directory, args, input) {
  const result = spawnSync(GIT, [IN_FOLDER, directory, ...args], { input, maxBuffer: MAX_OUTPUT });
  if (result.error) throw new Broken(fill(Message.NOT_STARTED, { error: result.error.message }));
  return { ok: result.status === 0, out: result.stdout, err: result.stderr.toString(ENCODING).trim() };
}

function output(directory, args, input) {
  const result = run(directory, args, input);
  if (!result.ok) throw new Broken(fill(Message.FAILED, { command: args[0], error: result.err }));
  return result.out;
}

const records = (buffer) => buffer.toString(ENCODING).split(NUL).filter(Boolean);

// "<fields> TAB <path>" records of ls-files and ls-tree; a path in conflict has one per stage and counts once
function entries(buffer, shaField) {
  const byPath = new Map();
  for (const record of records(buffer)) {
    const tab = record.indexOf(TAB);
    const fields = record.slice(0, tab).split(WORD_GAP);
    const path = record.slice(tab + 1);
    const mode = fields[0];
    if (SKIPPED_MODES.has(mode) || byPath.has(path)) continue;
    byPath.set(path, { path, sha: fields[shaField], executable: mode === Mode.EXECUTABLE });
  }
  return [...byPath.values()];
}

// sha -> contents, for every sha asked for
function readBlobs(directory, shas) {
  const found = new Map();
  const wanted = [...new Set(shas)];
  if (!wanted.length) return found;
  const out = output(directory, Git.BLOBS, wanted.join(LINE_END) + LINE_END);
  let at = 0;
  for (const sha of wanted) {
    const end = out.indexOf(LINE_END, at);
    const [, type, size] = out.toString(ENCODING, at, end).split(WORD_GAP);
    if (type === MISSING_OBJECT) throw new Broken(fill(Message.NO_OBJECT, { sha }));
    at = end + 1;
    found.set(sha, out.subarray(at, at + Number(size)));
    at += Number(size) + 1;
  }
  return found;
}

export function openRepository(given) {
  const start = given ?? process.cwd();
  const top = run(start, Git.TOP);
  if (!top.ok) throw new Broken(fill(Message.NO_TREE, { folder: start, error: top.err }));
  const directory = given ?? top.out.toString(ENCODING).trim();
  const snapshot = (list) => ({ entries: list, read: (shas) => readBlobs(directory, shas) });
  const resolve = (args) => {
    const result = run(directory, args);
    return result.ok ? result.out.toString(ENCODING).trim() : null;
  };
  return {
    directory,
    index: () => snapshot(entries(output(directory, Git.INDEX), SHA_FIELD.INDEX)),
    tree: (commit) => snapshot(entries(output(directory, [...Git.TREE, commit]), SHA_FIELD.TREE)),
    hasOrigin: () => resolve(Git.ORIGIN) !== null,
    commit: (ref) => resolve([...Git.COMMIT, ref + COMMIT_SUFFIX]),
    mergeBase: (commit) => resolve([...Git.MERGE_BASE, commit, HEAD]),
    // path in the index -> path in the commit, for the files git sees as renamed
    renames(commit) {
      const fields = records(output(directory, [...Git.RENAMES, commit]));
      const renamed = new Map();
      for (let at = 0; at < fields.length;) {
        const status = fields[at++];
        const paths = status.startsWith(RENAME_STATUS) || status.startsWith(COPY_STATUS) ? [fields[at++], fields[at++]] : [fields[at++]];
        if (status.startsWith(RENAME_STATUS)) renamed.set(paths[1], paths[0]);
      }
      return renamed;
    },
  };
}
