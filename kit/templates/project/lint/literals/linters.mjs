// Runs the project's own oxlint or ESLint with the no-literal-values rule added by a temporary config: the project
// edits nothing. Anything short of a full report of every file is CannotRun.
import { spawnSync } from "node:child_process";
import { closeSync, existsSync, mkdtempSync, openSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { answers, CannotRun, canonicalString, fill, globSource, isObject, isQuoted, Need, needIfMissing, spawnReason } from "../settings.mjs";
import { shippedByKit } from "./shipped.mjs";

const ENCODING = "utf8";
const PLUGIN_FILE = fileURLToPath(new URL("./plugin.js", import.meta.url));
const RULE = "no-literal-values";
const ERROR = "error";
const OFF = "off";
const ESLINT_PLUGIN = "code-checks";
const ESLINT_RULE_ID = [ESLINT_PLUGIN, RULE].join("/");
const OXLINT_PLUGIN = "house";
const OXLINT_RULE_ID = [OXLINT_PLUGIN, RULE].join("/");
const OXLINT_CODE = fill("{plugin}({rule})", { plugin: OXLINT_PLUGIN, rule: RULE });
const Linter = Object.freeze({ OXLINT: "oxlint", ESLINT: "eslint" });
const CONFIGS = Object.freeze({
  oxlint: [".oxlintrc.json", ".oxlintrc.jsonc", "oxlint.config.ts"],
  eslint: ["eslint.config.js", "eslint.config.mjs", "eslint.config.cjs", "eslint.config.ts", "eslint.config.mts", "eslint.config.cts"],
});
const UNREADABLE_CONFIG = ".ts";
const OXLINT_FILES = /\.(?:[cm]?[jt]s|[jt]sx|vue)$/;
const BINARIES = Object.freeze(["node_modules", ".bin"]);
const HIDDEN_PREFIX = ".";
const NAMED_FILES = 5;
const TEMP_PREFIX = "code-checks-";
const ESLINT_CONFIG_NAME = "eslint.config.mjs";
const OXLINT_CONFIG_NAME = "oxlintrc.json";
const OUTPUT_NAME = "report.json";
const WRITE = "w";
const IGNORE = "ignore";
const PIPE = "pipe";
const OK_STATUS = Object.freeze(new Set([0, 1]));
const BATCH_CHARS = 100000;
const SHOWN_CHARS = 2000;
const ERROR_BUFFER = 64 * 1024 * 1024;
// ESLint would leave a compile cache in the temporary folder
const LINTER_ENV = Object.freeze({ NODE_DISABLE_COMPILE_CACHE: "1" });
const IGNORED_MESSAGE = "File ignored";
const LEGITIMATE_IGNORE = /ignore pattern|ignored by default/;
const JSONC_TOKEN = /"(?:\\[\s\S]|[^"\\])*"|\/\/[^\n]*|\/\*[\s\S]*?\*\/|,(?=(?:\s|\/\/[^\n]*\n|\/\*[\s\S]*?\*\/)*[\]}])/g;
const QUOTE = '"';
const SPACE = " ";
const LIST_JOIN = ", ";
const EMPTY = "";
const WINDOWS = "win32";
const PATH_LIST = Object.freeze({ win32: ";", other: ":" });
const ESLINT_FLAGS = Object.freeze(["--no-inline-config", "--format", "json"]);
const CONFIG_FLAG = "--config";
const OXLINT_FLAGS = Object.freeze(["--disable-nested-config", "--no-error-on-unmatched-pattern", "--format", "json"]);
const IGNORE_FLAG = "--ignore-pattern";
const ESLINT_TEMPLATE = Object.freeze([
  "import project from {config};",
  "import plugin from {plugin};",
  "const added = { plugins: { {name}: plugin }, rules: { {rule}: {options} } };",
  "export default [await project, added].flat(Infinity);",
]);
// Used on files with no config above them: only the runner's rule, on every kind of script
const ESLINT_BARE_TEMPLATE = Object.freeze([
  "import plugin from {plugin};",
  "const files = {files};",
  "const languageOptions = { parserOptions: { ecmaFeatures: { jsx: true } } };",
  "export default [{ files, languageOptions, plugins: { {name}: plugin }, rules: { {rule}: {options} } }];",
]);
const ALL_SCRIPTS = Object.freeze(["**/*.{js,mjs,cjs,jsx,ts,mts,cts,tsx,vue}"]);
const NEGATION = "!";
const TRAILING_SLASH = /\/$/;
const SLASH = "/";
// a line comment, or a block comment read to its end; each with its rule list
const RULE_LIST = Object.freeze({ line: "lineRules", block: "blockRules" });
const DISABLE_COMMENT =
  /\/\/[^\S\n]*(?:eslint|oxlint)-disable(?:-next-line|-line)?(?![-\w])(?<lineRules>[^\n]*)|\/\*\s*(?:eslint|oxlint)-disable(?:-next-line|-line)?(?![-\w])(?<blockRules>[\s\S]*?)\*\//g;
const DESCRIPTION = /-{2,}[\s\S]*$/;
const WHITESPACE_RUN = /\s+/g;
const TEMPLATE_GAP = "${…}";
const RULE_LIST_GAP = /[,\s]+/;
const NEWLINE = "\n";
const PATH_END = "(?:/|$)";
const Anchor = Object.freeze({ ROOT: "^", ANY: "(?:^|/)" });
const VALUE_MESSAGE = /^Hard-coded value ([\s\S]*): name it as /;
const NAMED_MESSAGE = /^Constant (\S+) is named after its value/;
const NAMED_KEY = "named-by-value:";
const MESSAGES = Object.freeze({
  NO_LINTER: "no oxlint or ESLint in the project or on PATH for {count} file(s): {files}. Add oxlint to the project, or list them in code_checks.literals.exclude in agent-kit.json",
  UNREADABLE_CONFIG: "{file}: only .oxlintrc.json and .oxlintrc.jsonc can be read for oxlint",
  BAD_CONFIG: "{file}: cannot read it: {reason}",
  NOT_STARTED: "cannot start {command}: {reason}",
  FAILED: "{command} failed ({status}) in {folder}:\n{output}",
  BAD_REPORT: "{command} gave no report that can be read in {folder}:\n{output}",
  NOT_LINTED: "{command} did not lint {files}: add them to its config, or exclude them",
  PARSE: "{command} cannot parse {file}: {reason}",
  DISABLED: "A disable comment hides findings of this rule from oxlint; remove it: {comment}",
});

export const DISABLED_RULE = "disabled";
export const LITERAL_RULE = "literal";

const posix = (path) => path.split(sep).join(SLASH);
const shown = (text) => text.trim().slice(0, SHOWN_CHARS);

function upward(folder, stop) {
  const folders = [folder];
  while (folders.at(-1) !== stop && dirname(folders.at(-1)) !== folders.at(-1)) folders.push(dirname(folders.at(-1)));
  return folders;
}

const configIn = (folder, linter) => CONFIGS[linter].map((name) => join(folder, name)).find((file) => existsSync(file));

function binaryFor(folder, name) {
  const local = upward(folder).map((at) => join(at, ...BINARIES, name)).find((file) => existsSync(file));
  return local ?? name;
}

const isOxlint = (argv) => argv.some((part) => basename(part).startsWith(Linter.OXLINT));

// Whether the linter `name` on PATH runs when started in `folder`; asked once for each.
const asked = new Map();
function usable(name, folder) {
  if (!onPath(name)) return false;
  const key = [folder, name].join(NEWLINE);
  if (!asked.has(key)) asked.set(key, answers(name, undefined, { cwd: folder, env: { ...process.env, ...LINTER_ENV } }));
  return asked.get(key);
}

// The linter and config of one folder: oxlint where it has a config and can be run, else ESLint. `missing` when the folder
// has a config and every linter on PATH for it fails to answer: no other linter stands in for it.
function setupAt(folder, override) {
  const kinds = override ? [isOxlint(override) ? Linter.OXLINT : Linter.ESLINT] : [Linter.OXLINT, Linter.ESLINT];
  const found = kinds.flatMap((kind) => {
    const config = configIn(folder, kind);
    return config ? [{ kind, config, folder, command: override ?? [binaryFor(folder, kind)] }] : [];
  });
  const runnable = found.find((setup) => override || setup.command[0] !== setup.kind || usable(setup.kind, folder));
  if (runnable) return runnable;
  // one that is nowhere on PATH is left to fail when it is started, which names it
  return found.some((setup) => onPath(setup.kind)) ? { missing: true } : found.at(-1);
}

const onPath = (name) => (process.env.PATH ?? EMPTY).split(process.platform === WINDOWS ? PATH_LIST.win32 : PATH_LIST.other).some((at) => at && existsSync(join(at, name)));

// The first linter of a kind in any folder under root, the nearest to root first.
function binaryUnder(root, name) {
  const folders = [root];
  for (const folder of folders) {
    const file = join(folder, ...BINARIES, name);
    if (existsSync(file)) return file;
    for (const entry of readdirSync(folder, { withFileTypes: true })) {
      if (!entry.isDirectory() || entry.name.startsWith(HIDDEN_PREFIX) || entry.name === BINARIES[0]) continue;
      folders.push(join(folder, entry.name));
    }
  }
}

// For files with no config above them: a linter from elsewhere in the project, else from PATH. No project config is read.
function strayLinter(root, override) {
  const bare = (kind, command) => ({ kind, command, folder: root });
  if (override) return bare(isOxlint(override) ? Linter.OXLINT : Linter.ESLINT, override);
  const kinds = [Linter.OXLINT, Linter.ESLINT];
  for (const kind of kinds) {
    const file = binaryUnder(root, kind);
    if (file) return bare(kind, [file]);
  }
  const kind = kinds.find((name) => usable(name, root));
  return kind && bare(kind, [kind]);
}

function group(root, files, override) {
  const setups = new Map();
  const groups = new Map();
  const strays = [];
  // files whose folder has a config and no linter for it
  const blocked = [];
  const add = (setup, file) => {
    if (!groups.has(setup)) groups.set(setup, []);
    groups.get(setup).push(posix(relative(setup.folder, resolve(root, file))));
  };
  for (const file of files) {
    let setup;
    for (const folder of upward(dirname(resolve(root, file)), root)) {
      if (!setups.has(folder)) setups.set(folder, setupAt(folder, override));
      setup = setups.get(folder);
      if (setup) break;
    }
    if (setup?.missing) blocked.push(file);
    else if (setup) add(setup, file);
    else strays.push(file);
  }
  const linter = strays.length ? strayLinter(root, override) : undefined;
  if (linter) for (const file of strays) add(linter, file);
  const unlinted = linter ? blocked : [...blocked, ...strays];
  const foreign = unlinted.filter((file) => !shippedByKit(resolve(root, file), root));
  if (foreign.length) {
    const named = shown(foreign.slice(0, NAMED_FILES).join(LIST_JOIN));
    throw new CannotRun(fill(MESSAGES.NO_LINTER, { count: foreign.length, files: named }), Need.LINTER);
  }
  return groups;
}

function batches(files) {
  const all = [[]];
  let size = 0;
  for (const file of files) {
    if (size + file.length > BATCH_CHARS && all.at(-1).length) {
      all.push([]);
      size = 0;
    }
    all.at(-1).push(file);
    size += file.length;
  }
  return all;
}

// The report goes to a file: a pipe would cut a large one.
function report(setup, args, temp) {
  const [command, ...first] = setup.command;
  const file = join(temp, OUTPUT_NAME);
  const out = openSync(file, WRITE);
  const result = spawnSync(command, [...first, ...args], {
    cwd: setup.folder,
    env: { ...process.env, ...LINTER_ENV },
    stdio: [IGNORE, out, PIPE],
    encoding: ENCODING,
    maxBuffer: ERROR_BUFFER,
  });
  closeSync(out);
  const name = setup.command.join(SPACE);
  if (result.error) {
    // only a bare name is looked up on PATH and can be missing: a path that cannot be started is a wrong setting
    const need = basename(command) === command ? needIfMissing(result.error, command) : undefined;
    throw new CannotRun(fill(MESSAGES.NOT_STARTED, { command: name, reason: spawnReason(result, SHOWN_CHARS) }), need);
  }
  const text = readFileSync(file, ENCODING);
  const values = { command: name, folder: setup.folder, output: shown([result.stderr, text].join(NEWLINE)) };
  if (!OK_STATUS.has(result.status)) {
    throw new CannotRun(fill(MESSAGES.FAILED, { ...values, status: result.signal ?? result.status }));
  }
  try {
    return { data: JSON.parse(text), broken: () => new CannotRun(fill(MESSAGES.BAD_REPORT, values)), name };
  } catch {
    throw new CannotRun(fill(MESSAGES.BAD_REPORT, values));
  }
}

function keyOf(message) {
  const named = message.match(NAMED_MESSAGE);
  if (named) return NAMED_KEY + named[1];
  const value = message.match(VALUE_MESSAGE)?.[1];
  if (value === undefined) return message;
  return isQuoted(value) && !value.includes(TEMPLATE_GAP) ? canonicalString(value) : value;
}

const finding = (root, setup, file, line, message) => ({
  rule: LITERAL_RULE,
  key: keyOf(message),
  path: posix(relative(root, resolve(setup.folder, file))),
  line,
  message,
});

function eslintConfig(config, options) {
  const template = config ? ESLINT_TEMPLATE : ESLINT_BARE_TEMPLATE;
  return fill(template.join(NEWLINE), {
    config: config && JSON.stringify(pathToFileURL(config).href),
    files: JSON.stringify(ALL_SCRIPTS),
    plugin: JSON.stringify(pathToFileURL(PLUGIN_FILE).href),
    name: JSON.stringify(ESLINT_PLUGIN),
    rule: JSON.stringify(ESLINT_RULE_ID),
    options: JSON.stringify([ERROR, options]),
  });
}

function runEslint(root, setup, files, options, temp, ignored) {
  const config = join(temp, ESLINT_CONFIG_NAME);
  writeFileSync(config, eslintConfig(setup.config, options));
  const found = [];
  for (const batch of batches(files)) {
    const args = [CONFIG_FLAG, config, ...ESLINT_FLAGS, ...batch];
    const { data, broken, name } = report(setup, args, temp);
    if (!Array.isArray(data) || !data.every((entry) => isObject(entry) && Array.isArray(entry.messages))) throw broken();
    const linted = new Set(data.map((entry) => entry.filePath));
    const unlinted = batch.filter((file) => !linted.has(resolve(setup.folder, file)));
    for (const { filePath, messages } of data) {
      const file = relative(setup.folder, filePath);
      for (const { fatal, ruleId, message, line } of messages) {
        if (fatal) throw new CannotRun(fill(MESSAGES.PARSE, { command: name, file, reason: message }));
        if (!ruleId && message.startsWith(IGNORED_MESSAGE)) {
          if (LEGITIMATE_IGNORE.test(message)) ignored.push(posix(relative(root, filePath)));
          else unlinted.push(file);
        }
        if (ruleId === ESLINT_RULE_ID) found.push(finding(root, setup, filePath, line, message));
      }
    }
    if (unlinted.length) throw new CannotRun(fill(MESSAGES.NOT_LINTED, { command: name, files: shown(unlinted.join(LIST_JOIN)) }));
  }
  return found;
}

function ignorePatterns(config) {
  if (config.endsWith(UNREADABLE_CONFIG)) throw new CannotRun(fill(MESSAGES.UNREADABLE_CONFIG, { file: config }));
  try {
    const json = readFileSync(config, ENCODING).replace(JSONC_TOKEN, (token) => (token.startsWith(QUOTE) ? token : SPACE));
    return JSON.parse(json).ignorePatterns ?? [];
  } catch (error) {
    throw new CannotRun(fill(MESSAGES.BAD_CONFIG, { file: config, reason: error.message }));
  }
}

// The gitignore reading of the patterns: the last one that matches decides.
function ignoredBy(patterns) {
  const rules = patterns.map((pattern) => {
    const keep = pattern.startsWith(NEGATION);
    const body = pattern.slice(keep ? 1 : 0).replace(TRAILING_SLASH, EMPTY);
    const anchor = body.includes(SLASH) ? Anchor.ROOT : Anchor.ANY;
    const glob = body.startsWith(SLASH) ? body.slice(1) : body;
    return { keep, expression: new RegExp([anchor, globSource(glob), PATH_END].join(EMPTY)) };
  });
  return (file) => rules.reduce((ignored, rule) => (rule.expression.test(file) ? !rule.keep : ignored), false);
}

function disabledIn(root, setup, file) {
  const source = readFileSync(resolve(setup.folder, file), ENCODING);
  return [...source.matchAll(DISABLE_COMMENT)].flatMap((match) => {
    const rules = (match.groups[RULE_LIST.line] ?? match.groups[RULE_LIST.block]).replace(DESCRIPTION, EMPTY).trim();
    const names = rules.split(RULE_LIST_GAP).filter(Boolean);
    if (names.length && !names.some((name) => name.endsWith(RULE))) return [];
    const comment = match[0].replace(WHITESPACE_RUN, SPACE).trim();
    return [{
      rule: DISABLED_RULE,
      key: comment,
      path: posix(relative(root, resolve(setup.folder, file))),
      line: source.slice(0, match.index).split(NEWLINE).length,
      message: fill(MESSAGES.DISABLED, { comment }),
    }];
  });
}

function runOxlint(root, setup, files, options, temp, ignored) {
  const patterns = setup.config ? ignorePatterns(setup.config) : [];
  const config = join(temp, OXLINT_CONFIG_NAME);
  writeFileSync(config, JSON.stringify({
    plugins: [],
    categories: { correctness: OFF },
    jsPlugins: [PLUGIN_FILE],
    rules: { [OXLINT_RULE_ID]: [ERROR, options] },
  }));
  const flags = [CONFIG_FLAG, config, ...OXLINT_FLAGS];
  const ignores = patterns.flatMap((pattern) => [IGNORE_FLAG, pattern]);
  const name = setup.command.join(SPACE);
  const unknown = files.filter((file) => !OXLINT_FILES.test(file));
  if (unknown.length) throw new CannotRun(fill(MESSAGES.NOT_LINTED, { command: name, files: shown(unknown.join(LIST_JOIN)) }));
  const found = [];
  for (const batch of batches(files)) {
    const { data, broken } = report(setup, [...flags, ...ignores, ...batch], temp);
    if (!isObject(data) || !Array.isArray(data.diagnostics)) throw broken();
    for (const { code, message, filename, labels } of data.diagnostics) {
      if (code !== OXLINT_CODE) throw new CannotRun(fill(MESSAGES.PARSE, { command: name, file: filename, reason: message }));
      found.push(finding(root, setup, filename, labels[0].span.line, message));
    }
    const enough = patterns.length ? data.number_of_files <= batch.length : data.number_of_files === batch.length;
    if (!enough) throw broken();
  }
  const isIgnored = ignoredBy(patterns);
  ignored.push(...files.filter(isIgnored).map((file) => posix(relative(root, resolve(setup.folder, file)))));
  return found.concat(files.filter((file) => !isIgnored(file)).flatMap((file) => disabledIn(root, setup, file)));
}

/** The findings in the JavaScript, TypeScript and Vue files, and the files its config ignores (paths relative to root). */
export function lintScripts(root, files, { override, options }) {
  const temp = mkdtempSync(join(tmpdir(), TEMP_PREFIX));
  const ignored = [];
  try {
    const found = [...group(root, files, override)].flatMap(([setup, own]) => {
      const run = setup.kind === Linter.OXLINT ? runOxlint : runEslint;
      return run(root, setup, own, options, temp, ignored);
    });
    return { found, ignored };
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}
