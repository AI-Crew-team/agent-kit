// The rules about folders: how many files one holds, what it is called, how deep a family goes, and the one-file families.
import { finding, key, LIMIT, Rule } from "./report.mjs";
import { join, matches, nameOf, parentOf, relativeTo, segmentsOf, SEP, shown, within } from "./tree.mjs";
import { RULES_DOC, WORD_GAP } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

export const TESTS_FOLDER = "__tests__";
export const DATA_FOLDERS = new Set(["testdata", "fixtures"]);
export const UNCOUNTED_LEVELS = new Set([TESTS_FOLDER, ...DATA_FOLDERS]);
const MIGRATIONS = "migrations";
const ORDERED = /^\d/;
const GO_TEST = /_test\.go$/;
const CATCH_ALL = new Set(["misc", "other", "others", "util", "utils", "utilities", "helper", "helpers", "common", "stuff"]);
const PARTITION = /^((part|group|batch|chunk|split|section|set)[-_]?\d+|\d+)$/i;
const NUMBERED = /^(.*?[^-_\d])[-_]?(\d+)$/;
const VERSION_STEM = "v";
const FAMILY_LEVELS = 2;
const SOURCE_FILES = "source files";
const TEST_FILES = "test files";
const Message = Object.freeze({
  SIZE_ALLOWED: "at most {limit} in one folder",
  SIZE_REMEDY: "Split it into folders named for what they hold ({doc}).",
  CATCH_ALL: "a catch-all folder named {name}",
  PARTITION: "a numbered partition named {name}",
  NAME_ALLOWED: "a folder is named for what it holds",
  NAME_REMEDY: "Rename it, or move its files to the folders they belong to.",
  DEPTH: "{levels} family levels below the family root",
  DEPTH_ALLOWED: "at most {limit}",
  DEPTH_REMEDY: "Move the files up, or make the family its own area.",
  LAID_OUT: "the size of {path} leaves out files that gqlgen lays out: {count}.",
  ONE_FILE: "warning: one-file-family {path}: only {name}; a family starts at two files.",
});

const isData = (segments) => segments.some((segment) => DATA_FOLDERS.has(segment));
export const belowData = (folder) => isData(segmentsOf(folder));
const belowMigrations = (folder) => segmentsOf(folder).includes(MIGRATIONS);

function isRoute(file) {
  const name = nameOf(file.path);
  const inner = relativeTo(file.path, file.root.path);
  return file.profile.routes.some((route) => inner.startsWith(route.path + SEP) && !name.startsWith(route.privatePrefix)
    && route.extensions.some((extension) => name.toLowerCase().endsWith(extension)));
}

// every folder with source in or below it: its direct files, its whole subtree and its child folders
export function folderTree(files) {
  const folders = new Map();
  const node = (path) => {
    if (!folders.has(path)) {
      folders.set(path, { path, direct: [], all: [], children: new Set() });
      if (path) node(parentOf(path)).children.add(path);
    }
    return folders.get(path);
  };
  for (const file of files) {
    node(file.folder).direct.push(file);
    for (let path = file.folder; ; path = parentOf(path)) {
      node(path).all.push(file);
      if (!path) break;
    }
  }
  return folders;
}

const paths = (files) => files.map((file) => file.path);

export function addCase(cases, rule, path, files, observed, allowed, remedy, count = files.length) {
  cases.set(key(rule, path), { ...finding(rule, path, observed, allowed, remedy), count, files: paths(files) });
}

const isLaidOut = (file) => file.profile.goCounts && file.laidOut;

// one note for each folder whose count leaves out files that gqlgen lays out
export const laidOutNotes = (folders) => [...folders.values()]
  .map(({ path, direct }) => ({ path: shown(path), count: direct.filter(isLaidOut).length }))
  .filter(({ count }) => count > 0)
  .map((folder) => fill(Message.LAID_OUT, folder))
  .sort();

export function sizeCases(folders, cases) {
  for (const { path, direct } of folders.values()) {
    const counted = direct.filter((file) => !(belowMigrations(path) && ORDERED.test(nameOf(file.path)))
      && !isRoute(file) && !isLaidOut(file) && !file.profile.uncounted.includes(file.language));
    const tests = counted.filter((file) => file.profile.goCounts && GO_TEST.test(file.path));
    const rest = counted.filter((file) => !tests.includes(file));
    for (const [rule, files, what] of [[Rule.SIZE, rest, SOURCE_FILES], [Rule.SIZE_TESTS, tests, TEST_FILES]]) {
      if (files.length <= LIMIT) continue;
      addCase(cases, rule, path, files, [files.length, what].join(WORD_GAP), fill(Message.SIZE_ALLOWED, { limit: LIMIT }),
        fill(Message.SIZE_REMEDY, { doc: RULES_DOC }));
    }
  }
}

// names that are not judged: what testdata, fixtures, migrations, route trees and the profile fix
function exemptions(folders, tree, profiles) {
  const chained = new Set();
  const sorted = [...folders.values()].sort((a, b) => a.path.length - b.path.length);
  const judgedBy = (path) => {
    const root = tree.ownerOf(path);
    return root && profiles.get(root.profile) && { root, profile: profiles.get(root.profile) };
  };
  const fixedBy = (path) => {
    const owner = judgedBy(path);
    if (!owner) return null;
    const inner = segmentsOf(relativeTo(path, owner.root.path));
    return owner.profile.fixed.find((entry) => matches(entry.pattern, inner)) ?? null;
  };
  // the single-folder chain below a source set is its package path
  for (const folder of sorted) {
    if (!fixedBy(folder.path)?.packageChain) continue;
    const layers = new Set(judgedBy(folder.path).profile.modules.flatMap((module) => module.layers));
    for (let at = folder; at.children.size === 1 && (at === folder || !at.direct.length);) {
      const [child] = at.children;
      if (layers.has(nameOf(child))) break;
      chained.add(child);
      at = folders.get(child);
    }
  }
  return (path) => {
    const parent = parentOf(path);
    if (belowData(parent) || belowMigrations(parent) || chained.has(path) || fixedBy(path)) return true;
    const owner = judgedBy(path);
    if (!owner) return false;
    const inner = relativeTo(path, owner.root.path);
    return owner.profile.routes.some((route) => within(inner, route.path));
  };
}

function numberedSiblings(folders) {
  const found = new Set();
  for (const { children } of folders.values()) {
    const stems = new Map();
    for (const child of children) {
      const [, stem, number] = nameOf(child).toLowerCase().match(NUMBERED) ?? [];
      if (!stem || stem === VERSION_STEM) continue;
      if (!stems.has(stem)) stems.set(stem, new Map());
      stems.get(stem).set(Number(number), child);
    }
    for (const numbers of stems.values()) if (numbers.size > 1) for (const child of numbers.values()) found.add(child);
  }
  return found;
}

export function nameCases(folders, tree, profiles, cases) {
  const exempt = exemptions(folders, tree, profiles);
  const siblings = numberedSiblings(folders);
  const flagged = [];
  for (const path of [...folders.keys()].filter(Boolean).sort((a, b) => a.length - b.length)) {
    const name = nameOf(path);
    const catchAll = CATCH_ALL.has(name.toLowerCase());
    if (!catchAll && !PARTITION.test(name) && !siblings.has(path)) continue;
    if (exempt(path) || flagged.some((above) => within(path, above))) continue;
    flagged.push(path);
    addCase(cases, Rule.FAMILY_NAME, path, folders.get(path).all,
      fill(catchAll ? Message.CATCH_ALL : Message.PARTITION, { name }), Message.NAME_ALLOWED, Message.NAME_REMEDY);
  }
}

// how many family levels a folder is below the deepest family root of its profile; null outside every family
function family(folder, tree, profiles) {
  const root = tree.ownerOf(folder);
  const profile = root && profiles.get(root.profile);
  if (!profile) return null;
  const inner = segmentsOf(relativeTo(folder, root.path));
  let start = 0;
  for (let length = 1; length <= inner.length; length++) {
    if (profile.familyRoots.some((pattern) => matches(pattern, inner.slice(0, length)))) start = length;
  }
  if (!start) return null;
  const levels = inner.slice(start).filter((segment) => !UNCOUNTED_LEVELS.has(segment));
  // a Go folder is a package, so one file in it is normal
  return { levels: levels.length, pack: profile.goCounts, data: inner.slice(start).some((segment) => UNCOUNTED_LEVELS.has(segment)) };
}

export function depthCases(folders, tree, profiles, cases) {
  const warnings = [];
  const single = [];
  for (const path of [...folders.keys()].filter(Boolean).sort((a, b) => a.length - b.length)) {
    const found = family(path, tree, profiles);
    if (!found || !found.levels) continue;
    const { all } = folders.get(path);
    const counted = !UNCOUNTED_LEVELS.has(nameOf(path));
    if (found.levels === FAMILY_LEVELS + 1 && counted) {
      addCase(cases, Rule.FAMILY_DEPTH, path, all, fill(Message.DEPTH, { levels: found.levels }),
        fill(Message.DEPTH_ALLOWED, { limit: FAMILY_LEVELS }), Message.DEPTH_REMEDY);
    }
    if (all.length === 1 && !found.data && !found.pack && !single.some((above) => within(path, above))) {
      single.push(path);
      warnings.push(fill(Message.ONE_FILE, { path: join(path), name: nameOf(all[0].path) }));
    }
  }
  return warnings;
}
