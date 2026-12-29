// What the check is told: the command line, and from agent-kit.json the parts, layout.profile, layout.roots,
// layout.exclude and the base. Broken is the error that means "the check could not run" (exit 2).
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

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

export function parseArgs(argv) {
  const options = { directory: null, config: null, baseline: null, base: null, update: false, list: false };
  const rest = [...argv];
  while (rest.length) {
    const arg = rest.shift();
    if (VALUE_OPTIONS.has(arg)) {
      const value = rest.shift();
      if (!value) throw new Broken(`${arg} needs a value.`);
      options[VALUE_OPTIONS.get(arg)] = value;
    } else if (FLAG_OPTIONS.has(arg)) {
      options[FLAG_OPTIONS.get(arg)] = true;
    } else if (arg.startsWith(OPTION_PREFIX)) {
      throw new Broken(`unknown option ${arg}.`);
    } else if (options.directory === null) {
      options.directory = arg;
    } else {
      throw new Broken(`one folder at a time: unexpected argument ${arg}.`);
    }
  }
  return options;
}

const CONFIG_NAME = "agent-kit.json";
const BASELINE_NAME = "structure-baseline.json";
const DEFAULT_DEV_BRANCH = "main";
const ENCODING = "utf8";
const SEP = "/";
const BACKSLASH = /\\/g;
const ABSOLUTE = /^(\/|[A-Za-z]:)/;
const PARENT = "..";
const HERE = ".";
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
const isText = (value) => typeof value === TEXT && value.trim() !== "";

function object(value, what) {
  if (!isObject(value)) throw new Broken(`${what} must be an object.`);
  return value;
}

function list(value, what) {
  if (!Array.isArray(value)) throw new Broken(`${what} must be a list.`);
  return value;
}

function text(value, what) {
  if (!isText(value)) throw new Broken(`${what} must be text that is not blank.`);
  return value;
}

function knownKeys(value, keys, what) {
  for (const key of Object.keys(value)) if (!keys.has(key)) throw new Broken(`${what} has an unknown key: ${key}.`);
}

// a path inside the repository, without "./" or a trailing slash; "" is the top folder
function inside(value, what) {
  const path = text(value, what).replace(BACKSLASH, SEP);
  const segments = path.split(SEP).filter((segment) => segment && segment !== HERE);
  if (ABSOLUTE.test(path) || segments.includes(PARENT)) throw new Broken(`${what} must stay inside the repository: ${value}`);
  return segments.join(SEP);
}

function readJson(file, required) {
  if (!existsSync(file)) {
    if (required) throw new Broken(`there is no settings file ${file}.`);
    return {};
  }
  try {
    return JSON.parse(readFileSync(file, ENCODING));
  } catch (error) {
    throw new Broken(`${file} cannot be read as JSON: ${error.message}`);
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
    knownKeys(object(root, "an entry of layout.roots"), ROOT_KEYS, "an entry of layout.roots");
    const path = inside(root.path, "layout.roots path");
    return { path, profile: text(root.profile, `the profile of layout.roots ${path}`) };
  });
}

function readExclude(exclude) {
  return list(exclude, Setting.EXCLUDE).map((entry) => {
    knownKeys(object(entry, "an entry of layout.exclude"), EXCLUDE_KEYS, "an entry of layout.exclude");
    const path = inside(entry.path, "layout.exclude path");
    const kind = text(entry.kind, `the kind of layout.exclude ${path}`);
    if (!EXCLUDE_KINDS.has(kind)) throw new Broken(`layout.exclude ${path} has the unknown kind ${kind}; use one of ${[...EXCLUDE_KINDS].join(", ")}.`);
    text(entry.reason, `the reason of layout.exclude ${path}`);
    return { path, kind };
  });
}

function duplicates(paths) {
  return paths.filter((path, at) => paths.indexOf(path) !== at);
}

export function loadSettings(options, directory) {
  const file = options.config ? resolve(options.config) : join(directory, CONFIG_NAME);
  const config = object(readJson(file, Boolean(options.config)), file);
  const layout = config.layout === undefined ? {} : object(config.layout, Setting.LAYOUT);
  knownKeys(layout, LAYOUT_KEYS, Setting.LAYOUT);
  const parts = config.parts === undefined ? [] : readParts(config.parts);
  const hasParts = parts.length > 0;
  const profile = layout.profile === undefined ? null : text(layout.profile, Setting.PROFILE);
  if (hasParts && profile) throw new Broken("layout.profile is for a repository without parts; give each part its own profile.");
  const roots = layout.roots === undefined ? [] : readRoots(layout.roots);
  const twice = duplicates([...parts, ...roots].map((root) => root.path));
  if (twice.length) throw new Broken(`a folder is registered twice as a root: ${twice[0] || HERE}`);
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
