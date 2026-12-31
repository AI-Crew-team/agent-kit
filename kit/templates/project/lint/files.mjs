// The files of a project that a check reads, and those it leaves out without being asked to: the output names these.
import { spawnSync } from "node:child_process";
import { lstatSync } from "node:fs";
import { join } from "node:path";
import { CannotRun, fill, matcher } from "./settings.mjs";

const GIT = "git";
const IN_FOLDER = "-C";
const TRACKED = Object.freeze(["ls-files", "-z", "--cached"]);
const UNTRACKED = Object.freeze(["ls-files", "-z", "--others", "--exclude-standard"]);
const ENCODING = "utf8";
const BUFFER = 1024 * 1024 * 1024;
const NUL = "\0";
const SLASH = "/";
const LIST_JOIN = ", ";
const NAMED_PLACES = 5;
export const DEPENDENCY_DIR = "node_modules";
// `go mod vendor` writes this list, so the folder is a copy of modules and nobody's own code
const GO_VENDOR_LIST = /(?:^|\/)vendor\/modules\.txt$/;
// Build output, and code copied in. A person may use these names too, so they count only for what git does not track.
const OUTPUT_DIRS = Object.freeze(new Set(["dist", "build", "coverage", ".output", ".nuxt", "vendor"]));
const MINIFIED = /\.min\.js$/;
// types only, no values
const DECLARATIONS = /\.d\.[cm]?ts$/;
const Skip = Object.freeze({ DEPENDENCY: "dependency", UNTRACKED: "untracked", MINIFIED: "minified" });
const MESSAGES = Object.freeze({
  NO_GIT: "cannot list the files of {root} with git: {reason}",
  [Skip.DEPENDENCY]: "{count} dependency file(s) in {places} were not checked",
  [Skip.UNTRACKED]: "{count} file(s) that git does not track in {places} were not checked: the name says build output or copied code. git add them to have them read",
  [Skip.MINIFIED]: "{count} minified file(s) were not checked: {places}",
});

const git = (root, args) => spawnSync(GIT, [IN_FOLDER, root, ...args], { encoding: ENCODING, maxBuffer: BUFFER });
const names = (listed) => listed.stdout.split(NUL).filter(Boolean);

function list(root, args) {
  const listed = git(root, args);
  if (listed.status === 0) return names(listed);
  throw new CannotRun(fill(MESSAGES.NO_GIT, { root, reason: listed.error?.message ?? listed.stderr.trim() }));
}

/** What git tracks under a folder, relative to it; nothing outside a repository. */
export function trackedIn(folder) {
  const listed = git(folder, TRACKED);
  return listed.status === 0 ? names(listed) : [];
}

// The path up to and with its first folder that passes; undefined without one.
function folderOf(file, passes) {
  const folders = file.split(SLASH).slice(0, -1);
  const at = folders.findIndex((name, index) => passes(name, folders.slice(0, index + 1).join(SLASH)));
  return at < 0 ? undefined : folders.slice(0, at + 1).join(SLASH);
}

/**
 * Tracked and untracked files under root that git does not ignore, without the excluded ones.
 * `skipped` holds the files left out by their place or name: { file, kind, place }.
 */
export function projectFiles(root, exclude) {
  const tracked = new Set(list(root, TRACKED));
  const vendors = new Set([...tracked].filter((file) => GO_VENDOR_LIST.test(file)).map((file) => file.slice(0, file.lastIndexOf(SLASH))));
  const isDependency = (name, path) => name === DEPENDENCY_DIR || vendors.has(path);
  const isOutput = (name) => OUTPUT_DIRS.has(name);
  const skipOf = (file) => {
    const dependency = folderOf(file, isDependency);
    if (dependency) return { file, kind: Skip.DEPENDENCY, place: dependency };
    const output = tracked.has(file) ? undefined : folderOf(file, isOutput);
    if (output) return { file, kind: Skip.UNTRACKED, place: output };
    return MINIFIED.test(file) ? { file, kind: Skip.MINIFIED, place: file } : undefined;
  };
  const excluded = matcher(exclude);
  const files = [];
  const skipped = [];
  for (const file of new Set([...tracked, ...list(root, UNTRACKED)])) {
    if (excluded(file) || DECLARATIONS.test(file)) continue;
    if (!lstatSync(join(root, file), { throwIfNoEntry: false })?.isFile()) continue;
    const skip = skipOf(file);
    if (skip) skipped.push(skip);
    else files.push(file);
  }
  return { files, skipped };
}

/** One line for each kind of skipped file that the check would have read. */
export function skippedNotes(skipped, reads) {
  return Object.values(Skip).flatMap((kind) => {
    const own = skipped.filter((skip) => skip.kind === kind && reads(skip.file));
    if (!own.length) return [];
    const places = [...new Set(own.map((skip) => skip.place))].sort().slice(0, NAMED_PLACES).join(LIST_JOIN);
    return [fill(MESSAGES[kind], { count: own.length, places })];
  });
}
