// What every check of this folder shares: the settings of a project (agent-kit.json), path globs and messages.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

export const PROJECT_FILE = "agent-kit.json";
const ENCODING = "utf8";
const PLACEHOLDER = /\{(\w+)\}/g;
const REGEXP_SPECIAL = /[.+^$()|[\]\\]/;
const GLOB_TOKEN = /\*\*\/|\*\*|\*|\?|\{[^}]*\}|[\s\S]/g;
const GLOB_PARTS = Object.freeze({ "**/": "(?:.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]" });
const GROUP_OPEN = "{";
const GROUP_LIST = ",";
const ALTERNATIVE = "|";
const ESCAPE = "\\";
const PLAIN_GROUP = Object.freeze({ OPEN: "(?:", CLOSE: ")" });
const WHOLE = Object.freeze({ START: "^", END: "$" });
const KEY_JOIN = ".";
const EMPTY = "";
const TypeOf = Object.freeze({ BOOLEAN: "boolean", OBJECT: "object", STRING: "string" });
const MESSAGES = Object.freeze({
  UNREADABLE: "{file}: cannot read it: {reason}",
  NOT_OBJECT: "{file}: {key} must be an object",
  UNKNOWN: "{file}: unknown key {key}",
  WRONG_TYPE: "{file}: {key} must be {wanted}",
});
const WANTED = Object.freeze({
  boolean: "true or false",
  strings: "a list of strings",
  command: "a list of strings with at least one: the command and its arguments",
});

export const Type = Object.freeze({ BOOLEAN: "boolean", STRINGS: "strings", COMMAND: "command" });

/** What a check may lack, worded to follow "install". A caller reads it to tell a person what to add. */
export const Need = Object.freeze({
  GO: "the go command",
  LINTER: "oxlint or ESLint, as a development dependency",
  PYTHON: "python3",
  VUE_COMPILER: "the Vue compiler, @vue/compiler-sfc, which the vue package brings",
});

const NO_SUCH_COMMAND = "ENOENT";

/** `need` when a command could not be started because it is not there. One that is there and fails needs nothing installed. */
export const needIfMissing = (error, need) => (error?.code === NO_SUCH_COMMAND ? need : undefined);

const VERSION_ARGS = Object.freeze(["--version"]);
const NO_STREAMS = "ignore";

/**
 * A tool is installed when its version call answers. A version manager's shim with no version set is on PATH and fails
 * whatever it is asked, so the file alone says nothing. `options` are those of the spawn, its folder among them.
 */
export const answers = (command, args = VERSION_ARGS, options = {}) =>
  spawnSync(command, args, { ...options, stdio: NO_STREAMS }).status === 0;

/** Why a spawned program failed: what it wrote, else the spawn's own error, which a program that exits early hides behind. */
export const spawnReason = (result, limit) => result.stderr?.trim().slice(-limit) || result.error?.message || "";

/** The check could not run: exit 2, never a pass. `need` is set only when the thing is not there to run. */
export class CannotRun extends Error {
  constructor(message, need) {
    super(message);
    this.need = need;
  }
}

const QUOTE_MARK = '"';
const ESCAPED_QUOTE = '\\"';
const QUOTE_MARKS = Object.freeze(new Set(["'", '"', "`"]));
const STRING_ESCAPE = /\\([\s\S])/g;
const DOUBLE_QUOTE = /"/g;

export const isQuoted = (source) => source.length > 1 && QUOTE_MARKS.has(source[0]) && source.endsWith(source[0]);

/** A quoted string or a template without placeholders in one spelling, so that a formatter changes no key. */
export function canonicalString(source) {
  const plain = source.slice(1, -1).replace(STRING_ESCAPE, (escape, char) => (QUOTE_MARKS.has(char) ? char : escape));
  return QUOTE_MARK + plain.replace(DOUBLE_QUOTE, ESCAPED_QUOTE) + QUOTE_MARK;
}

export const fill = (template, values) => template.replace(PLACEHOLDER, (whole, name) => values[name] ?? whole);

export const isObject = (value) => !!value && typeof value === TypeOf.OBJECT && !Array.isArray(value);
export const isString = (value) => typeof value === TypeOf.STRING;
const isStrings = (value) => Array.isArray(value) && value.every(isString);
const TESTS = Object.freeze({
  boolean: (value) => typeof value === TypeOf.BOOLEAN,
  strings: isStrings,
  command: (value) => isStrings(value) && value.length > 0,
});

function globPart(token) {
  if (Object.hasOwn(GLOB_PARTS, token)) return GLOB_PARTS[token];
  if (token.length > 1 && token.startsWith(GROUP_OPEN)) {
    const names = token.slice(1, -1).split(GROUP_LIST);
    const choices = names.map((name) => [...name].map(globPart).join(EMPTY)).join(ALTERNATIVE);
    return [PLAIN_GROUP.OPEN, choices, PLAIN_GROUP.CLOSE].join(EMPTY);
  }
  return REGEXP_SPECIAL.test(token) || token === GROUP_OPEN ? ESCAPE + token : token;
}

/** The source of a regular expression for a path glob (`*`, `**`, `?`, `{a,b}`), without anchors. */
export const globSource = (glob) => (glob.match(GLOB_TOKEN) ?? []).map(globPart).join(EMPTY);

export function matcher(globs) {
  const expressions = globs.map((glob) => new RegExp([WHOLE.START, globSource(glob), WHOLE.END].join(EMPTY)));
  return (path) => expressions.some((expression) => expression.test(path));
}

export function readJson(file, name = file) {
  try {
    return JSON.parse(readFileSync(file, ENCODING));
  } catch (error) {
    throw new CannotRun(fill(MESSAGES.UNREADABLE, { file: name, reason: error.message }));
  }
}

function checkKeys(value, schema, file, prefix) {
  if (!isObject(value)) throw new CannotRun(fill(MESSAGES.NOT_OBJECT, { file, key: prefix }));
  for (const [key, entry] of Object.entries(value)) {
    const name = [prefix, key].join(KEY_JOIN);
    if (!Object.hasOwn(schema, key)) throw new CannotRun(fill(MESSAGES.UNKNOWN, { file, key: name }));
    const wanted = schema[key];
    if (isObject(wanted)) checkKeys(entry, wanted, file, name);
    else if (!TESTS[wanted](entry)) throw new CannotRun(fill(MESSAGES.WRONG_TYPE, { file, key: name, wanted: WANTED[wanted] }));
  }
}

/**
 * The project file of ROOT and the settings under its `key`, or those of configFile in their place.
 * `schema` maps each known key to a Type or to a nested schema.
 */
export function loadSettings({ root, key, schema, configFile }) {
  const projectFile = join(root, PROJECT_FILE);
  const project = existsSync(projectFile) ? readJson(projectFile, PROJECT_FILE) : {};
  if (!isObject(project)) throw new CannotRun(fill(MESSAGES.NOT_OBJECT, { file: PROJECT_FILE, key: PROJECT_FILE }));
  const file = configFile ?? PROJECT_FILE;
  const found = configFile ? readJson(configFile) : project[key];
  const settings = found === undefined ? {} : found;
  checkKeys(settings, schema, file, key);
  return { project, settings };
}
