// What the check is told: the command line, and from agent-kit.json the parts, layout.profile, layout.roots,
// layout.exclude and the base. Broken is the error that means "the check could not run" (exit 2).
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { ENCODING, HERE, LIST_JOIN, SETTINGS_FILE } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";
import { SEP } from "./tree.mjs";

export class Broken extends Error {}

const Option = Object.freeze({
  CONFIG: "--config",
  BASELINE: "--baseline",
  BASE: "--base",
  UPDATE: "--update-baseline",
  LIST: "--list",
});
const VALUE_OPTIONS = new Map([[Option.CONFIG, "config"], [Option.BASELINE, "baseline"], [Option.BASE, "base"]]);
const FLAG_OPTIONS = new Map([[Option.UPDATE, "update"], [Option.LIST, "list"]]);
const OPTION_PREFIX = "-";
const Message = Object.freeze({
  NEEDS_VALUE: "{option} needs a value.",
  UNKNOWN_OPTION: "unknown option {option}.",
  SECOND_FOLDER: "one folder at a time: unexpected argument {argument}.",
  NOT_OBJECT: "{what} must be an object.",
  NOT_LIST: "{what} must be a list.",
  NOT_TEXT: "{what} must be text that is not blank.",
  UNKNOWN_KEY: "{what} has an unknown key: {key}.",
  OUTSIDE: "{what} must stay inside the repository: {value}",
  NO_SETTINGS: "there is no settings file {file}.",
  NOT_JSON: "{file} cannot be read as JSON: {error}",
  ROOT_ENTRY: "an entry of layout.roots",
  ROOT_PATH: "layout.roots path",
  ROOT_PROFILE: "the profile of layout.roots {path}",
  EXCLUDE_ENTRY: "an entry of layout.exclude",
  EXCLUDE_PATH: "layout.exclude path",
  EXCLUDE_KIND: "the kind of layout.exclude {path}",
  UNKNOWN_KIND: "layout.exclude {path} has the unknown kind {kind}; use one of {kinds}.",
  EXCLUDE_REASON: "the reason of layout.exclude {path}",
  PROFILE_WITH_PARTS: "layout.profile is for a repository without parts; give each part its own profile.",
  TWICE: "a folder is registered twice as a root: {path}",
});

export function parseArgs(argv) {
  const options = { directory: null, config: null, baseline: null, base: null, update: false, list: false };
  const rest = [...argv];
  while (rest.length) {
    const arg = rest.shift();
    if (VALUE_OPTIONS.has(arg)) {
      const value = rest.shift();
      if (!value) throw new Broken(fill(Message.NEEDS_VALUE, { option: arg }));
      options[VALUE_OPTIONS.get(arg)] = value;
    } else if (FLAG_OPTIONS.has(arg)) {
      options[FLAG_OPTIONS.get(arg)] = true;
    } else if (arg.startsWith(OPTION_PREFIX)) {
      throw new Broken(fill(Message.UNKNOWN_OPTION, { option: arg }));
    } else if (options.directory === null) {
      options.directory = arg;
    } else {
      throw new Broken(fill(Message.SECOND_FOLDER, { argument: arg }));
    }
  }
  return options;
}

const BASELINE_NAME = "structure-baseline.json";
const DEFAULT_DEV_BRANCH = "main";
const BACKSLASH = /\\/g;
const ABSOLUTE = /^(\/|[A-Za-z]:)/;
const PARENT = "..";
const KEY_JOIN = ".";
const PROFILE_KEY = "profile";
const PATH_KEY = "path";
const LAYOUT_KEYS = new Set(["profile", "roots", "exclude"]);
const ROOT_KEYS = new Set(["path", "profile"]);
const EXCLUDE_KEYS = new Set(["path", "kind", "reason"]);
export const ExcludeKind = Object.freeze({ GENERATED: "generated", VENDORED: "vendored", FIXTURE: "fixture" });
const EXCLUDE_KINDS = new Set(Object.values(ExcludeKind));
const TEXT = "string";
export const Setting = Object.freeze({
  PARTS: "parts", LAYOUT: "layout", PROFILE: "layout.profile", ROOTS: "layout.roots", EXCLUDE: "layout.exclude",
});
const OBJECT = "object";

const isObject = (value) => value !== null && typeof value === OBJECT && !Array.isArray(value);
export const isText = (value) => typeof value === TEXT && value.trim() !== "";

function object(value, what) {
  if (!isObject(value)) throw new Broken(fill(Message.NOT_OBJECT, { what }));
  return value;
}

function list(value, what) {
  if (!Array.isArray(value)) throw new Broken(fill(Message.NOT_LIST, { what }));
  return value;
}

function text(value, what) {
  if (!isText(value)) throw new Broken(fill(Message.NOT_TEXT, { what }));
  return value;
}

function knownKeys(value, keys, what) {
  for (const key of Object.keys(value)) if (!keys.has(key)) throw new Broken(fill(Message.UNKNOWN_KEY, { what, key }));
}

// a path inside the repository, without "./" or a trailing slash; "" is the top folder
function inside(value, what) {
  const path = text(value, what).replace(BACKSLASH, SEP);
  const segments = path.split(SEP).filter((segment) => segment && segment !== HERE);
  if (ABSOLUTE.test(path) || segments.includes(PARENT)) throw new Broken(fill(Message.OUTSIDE, { what, value }));
  return segments.join(SEP);
}

function readJson(file, required) {
  if (!existsSync(file)) {
    if (required) throw new Broken(fill(Message.NO_SETTINGS, { file }));
    return {};
  }
  try {
    return JSON.parse(readFileSync(file, ENCODING));
  } catch (error) {
    throw new Broken(fill(Message.NOT_JSON, { file, error: error.message }));
  }
}

function readParts(parts) {
  return Object.entries(object(parts, Setting.PARTS)).map(([name, part]) => {
    const what = [Setting.PARTS, name].join(KEY_JOIN);
    object(part, what);
    const profile = part.profile === undefined ? null : text(part.profile, [what, PROFILE_KEY].join(KEY_JOIN));
    return { name, path: inside(part.path, [what, PATH_KEY].join(KEY_JOIN)), profile };
  });
}

function readRoots(roots) {
  return list(roots, Setting.ROOTS).map((root) => {
    knownKeys(object(root, Message.ROOT_ENTRY), ROOT_KEYS, Message.ROOT_ENTRY);
    const path = inside(root.path, Message.ROOT_PATH);
    return { path, profile: text(root.profile, fill(Message.ROOT_PROFILE, { path })) };
  });
}

function readExclude(exclude) {
  return list(exclude, Setting.EXCLUDE).map((entry) => {
    knownKeys(object(entry, Message.EXCLUDE_ENTRY), EXCLUDE_KEYS, Message.EXCLUDE_ENTRY);
    const path = inside(entry.path, Message.EXCLUDE_PATH);
    const kind = text(entry.kind, fill(Message.EXCLUDE_KIND, { path }));
    if (!EXCLUDE_KINDS.has(kind)) throw new Broken(fill(Message.UNKNOWN_KIND, { path, kind, kinds: [...EXCLUDE_KINDS].join(LIST_JOIN) }));
    text(entry.reason, fill(Message.EXCLUDE_REASON, { path }));
    return { path, kind };
  });
}

function duplicates(paths) {
  return paths.filter((path, at) => paths.indexOf(path) !== at);
}

export function loadSettings(options, directory) {
  const file = options.config ? resolve(options.config) : join(directory, SETTINGS_FILE);
  const config = object(readJson(file, Boolean(options.config)), file);
  const layout = config.layout === undefined ? {} : object(config.layout, Setting.LAYOUT);
  knownKeys(layout, LAYOUT_KEYS, Setting.LAYOUT);
  const parts = config.parts === undefined ? [] : readParts(config.parts);
  const hasParts = parts.length > 0;
  const profile = layout.profile === undefined ? null : text(layout.profile, Setting.PROFILE);
  if (hasParts && profile) throw new Broken(Message.PROFILE_WITH_PARTS);
  const roots = layout.roots === undefined ? [] : readRoots(layout.roots);
  const twice = duplicates([...parts, ...roots].map((root) => root.path));
  if (twice.length) throw new Broken(fill(Message.TWICE, { path: twice[0] || HERE }));
  return {
    parts,
    profile,
    roots,
    exclude: layout.exclude === undefined ? [] : readExclude(layout.exclude),
    base: isText(config.base) ? config.base : null,
    devBranch: isText(config.environments?.dev?.branch) ? config.environments.dev.branch : null,
    defaultBranch: DEFAULT_DEV_BRANCH,
    baselineFile: join(dirname(file), BASELINE_NAME),
  };
}
