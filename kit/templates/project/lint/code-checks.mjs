// The code checks of a project, one command. See README.md.
//   node code-checks.mjs <literals|vue-template> [ROOT] [--update-baseline] [--list] [--base REF] [--config FILE]
//     [--baseline FILE]
// Exit codes: 0 clean, 1 findings, 2 cannot run. A check that could not look at everything never passes.
import { spawnSync } from "node:child_process";
import { closeSync, lstatSync, openSync, readFileSync, readSync, realpathSync } from "node:fs";
import { isAbsolute, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { baselineAtBase, compare, growth, readBaseline, writeBaseline } from "./baseline.mjs";
import { scanGo } from "./literals/go.mjs";
import { DISABLED_RULE, LITERAL_RULE, lintScripts } from "./literals/linters.mjs";
import { scanSwift } from "./literals/swift.mjs";
import { CannotRun, fill, isString, loadSettings, answers, matcher, Need, PROJECT_FILE, spawnReason, Type } from "./settings.mjs";
import { checkTemplate, compilerFor } from "./vue/template-check.mjs";

const EXIT_CLEAN = 0;
const EXIT_FINDINGS = 1;
const EXIT_CANNOT = 2;
const ARGS_START = 2;
const ENCODING = "utf8";
const NEWLINE = "\n";
const SLASH = "/";
const CURRENT_DIR = ".";
const FLAG_PREFIX = "-";
const PIPE = "pipe";
const GIT = "git";
const LIST_FILES = Object.freeze(["ls-files", "-z", "--cached", "--others", "--exclude-standard"]);
const IN_FOLDER = "-C";
const NUL = "\0";
const LABEL_JOIN = ": ";
const LIST_JOIN = ", ";
const NAMED_FILES = 5;
const KEY_PATH_JOIN = ".";
const BASE_KEY = Object.freeze(["base"]);
const DEV_BRANCH_KEY = Object.freeze(["environments", "dev", "branch"]);
const ScanFlag = Object.freeze({ JSON: "--json", NO_TEXT: "--no-text", KEY: "--key=", END: "--" });
const Rule = Object.freeze({ STALE: "stale-baseline", GROWTH: "baseline-growth" });
const PYTHON = "python3";
const PYTHON_SCAN = fileURLToPath(new URL("./literals/literals.py", import.meta.url));
const SHOWN_CHARS = 2000;
const BATCH_FILES = 500;
const SHEBANG_BYTES = 256;
const BUFFER = 1024 * 1024 * 1024;
const SETTINGS_KEY = "code_checks";
const BASELINE_FIELDS = Object.freeze({ identity: ["rule", "key"], path: "path" });
const NEVER_BASELINED = Object.freeze(new Set([DISABLED_RULE]));
const DEFAULT_EXCLUDED_DIRS = Object.freeze(new Set(["node_modules", "dist", "build", "coverage", ".output", ".nuxt", "vendor"]));
const DEFAULT_EXCLUDED_FILES = /\.min\.js$|\.d\.[cm]?ts$/;
const SCRIPT_FILES = /\.(?:[cm]?[jt]s|[jt]sx|vue)$/;
const PYTHON_FILES = /\.py$/;
const SHELL_FILES = /\.sh$/;
const GO_FILES = /\.go$/;
const SWIFT_FILES = /\.swift$/;
const VUE_FILES = /\.vue$/;
// Go itself reads nothing in these
const GO_SKIPPED_DIR = "testdata";
const SHEBANGS = Object.freeze({ shell: /^#!.*\b(?:ba)?sh\b/, python: /^#!.*\bpython/, swift: /^#!.*\bswift\b/, script: /^#!.*\bnode\b/ });
const Language = Object.freeze({ SCRIPT: "script", PYTHON: "python", SHELL: "shell", GO: "go", SWIFT: "swift" });
const BY_NAME = Object.freeze([
  [Language.SCRIPT, SCRIPT_FILES],
  [Language.PYTHON, PYTHON_FILES],
  [Language.SHELL, SHELL_FILES],
  [Language.GO, GO_FILES],
  [Language.SWIFT, SWIFT_FILES],
]);
// code this check cannot read: each such language of a project is named in the output
const NOT_COVERED = Object.freeze([
  ["Kotlin", /\.kts?$/],
  ["Java", /\.java$/],
  ["Rust", /\.rs$/],
  ["Ruby", /\.rb$/],
  ["PHP", /\.php$/],
  ["C", /\.[ch]$/],
  ["C++", /\.(?:cc|cpp|cxx|hh|hpp|hxx)$/],
  ["Objective-C", /\.mm?$/],
  ["C#", /\.cs$/],
  ["Dart", /\.dart$/],
  ["Svelte", /\.svelte$/],
  ["Astro", /\.astro$/],
  ["Elixir", /\.exs?$/],
  ["Scala", /\.(?:scala|sc)$/],
  ["Lua", /\.lua$/],
  ["Groovy", /\.groovy$/],
  ["Clojure", /\.clj[cs]?$/],
  ["Erlang", /\.erl$/],
  ["Haskell", /\.hs$/],
  ["OCaml", /\.mli?$/],
  ["F#", /\.fsx?$/],
  ["Perl", /\.p[lm]$/],
  ["R", /\.[rR]$/],
  ["Julia", /\.jl$/],
  ["Zig", /\.zig$/],
  ["PowerShell", /\.psm?1$/],
  ["Zsh", /\.zsh$/],
  ["Bash", /\.bash$/],
  ["Fish", /\.fish$/],
  ["Gradle", /\.gradle$/],
  ["Metal", /\.metal$/],
  ["Solidity", /\.sol$/],
  ["SQL", /\.sql$/],
]);
const UNCOVERED_SHEBANGS = Object.freeze([
  ["Ruby", /^#!.*\bruby/],
  ["PHP", /^#!.*\bphp/],
  ["Perl", /^#!.*\bperl/],
  ["Lua", /^#!.*\blua/],
  ["Zsh", /^#!.*\bzsh\b/],
  ["Fish", /^#!.*\bfish\b/],
]);
const Scan = Object.freeze({ python: "py", shell: "sh" });
const Option = Object.freeze({ UPDATE: "--update-baseline", LIST: "--list", BASE: "--base", CONFIG: "--config", BASELINE: "--baseline" });
const SCHEMA = Object.freeze({
  literals: { exclude: Type.STRINGS, text: Type.BOOLEAN, keyFunctions: Type.STRINGS, linter: Type.COMMAND },
  vue_template: { exclude: Type.STRINGS, keyFunctions: Type.STRINGS },
});
const MESSAGES = Object.freeze({
  USAGE: "usage: node code-checks.mjs <literals|vue-template> [ROOT] [--update-baseline] [--list] [--base REF] [--config FILE] [--baseline FILE]",
  UNKNOWN_CHECK: "unknown check {name}",
  UNKNOWN_OPTION: "unknown option {name}",
  NO_VALUE: "{name} needs a value",
  NO_GIT: "cannot list the files of {root} with git: {reason}",
  SCAN_FAILED: "the scan with {command} failed: {reason}",
  WRONG_SETTING: "{file}: {key} must be a string",
  FINDING: "code-checks: {rule} {path}:{line}: {message}",
  GROWN: "{message} ({now} in the project, the baseline allows {allowed})",
  STALE: "{key}: {now} in the project, the baseline still allows {allowed}. Run again with --update-baseline.",
  GROWTH: "{key}: the baseline allows {allowed} at the base ({commit}) and {now} here. A baseline only goes down.",
  NOTE: "note: {text}",
  LISTED: "{line} (baseline)",
  WRITTEN: "{file}: {count} entries written",
  REFUSED: "{file} was not changed: it only goes down. Fix the findings above.",
  CANNOT: "code-checks cannot run: {reason}",
  NEEDS: "code-checks needs: {need}",
  CLEAN: "{name}: clean",
  IGNORED: "{count} file(s) ignored by the ESLint config were not checked: {files}",
  NOT_COVERED_ONE: "not covered: {language} ({count} file)",
  NOT_COVERED: "not covered: {language} ({count} files)",
});

const posix = (path) => path.split(sep).join(SLASH);

function parseArgs(args) {
  const given = { positional: [], update: false, list: false };
  const rest = [...args];
  const value = (name) => {
    if (!rest.length) throw new CannotRun(fill(MESSAGES.NO_VALUE, { name }));
    return rest.shift();
  };
  while (rest.length) {
    const arg = rest.shift();
    if (arg === Option.UPDATE) given.update = true;
    else if (arg === Option.LIST) given.list = true;
    else if (arg === Option.BASE) given.base = value(arg);
    else if (arg === Option.CONFIG) given.config = value(arg);
    else if (arg === Option.BASELINE) given.baseline = value(arg);
    else if (arg.startsWith(FLAG_PREFIX)) throw new CannotRun(fill(MESSAGES.UNKNOWN_OPTION, { name: arg }));
    else given.positional.push(arg);
  }
  const [name, root = CURRENT_DIR, ...more] = given.positional;
  if (!name || more.length) throw new CannotRun(MESSAGES.USAGE);
  return { ...given, name, root };
}

/** Tracked and untracked files under root that git does not ignore, without the excluded ones. */
function projectFiles(root, exclude) {
  const listed = spawnSync(GIT, [IN_FOLDER, root, ...LIST_FILES], {
    encoding: ENCODING,
    maxBuffer: BUFFER,
  });
  if (listed.status !== 0) {
    throw new CannotRun(fill(MESSAGES.NO_GIT, { root, reason: listed.error?.message ?? listed.stderr.trim() }));
  }
  const excluded = matcher(exclude);
  return [...new Set(listed.stdout.split(NUL))].filter((file) => {
    if (!file || excluded(file) || DEFAULT_EXCLUDED_FILES.test(file)) return false;
    if (file.split(SLASH).slice(0, -1).some((folder) => DEFAULT_EXCLUDED_DIRS.has(folder))) return false;
    return lstatSync(join(root, file), { throwIfNoEntry: false })?.isFile() ?? false;
  });
}

function firstLine(file) {
  const bytes = Buffer.alloc(SHEBANG_BYTES);
  const handle = openSync(file);
  const length = readSync(handle, bytes);
  closeSync(handle);
  return bytes.toString(ENCODING, 0, length).split(NEWLINE, 1)[0];
}

// { covered: a Language } or { uncovered: a name }; neither for what is not code
function languageOf(root, file) {
  const covered = BY_NAME.find(([, names]) => names.test(file))?.[0];
  if (covered) return { covered };
  const uncovered = NOT_COVERED.find(([, names]) => names.test(file))?.[0];
  if (uncovered) return { uncovered };
  const line = firstLine(join(root, file));
  const run = Object.values(Language).find((language) => SHEBANGS[language]?.test(line));
  return run ? { covered: run } : { uncovered: UNCOVERED_SHEBANGS.find(([, shebang]) => shebang.test(line))?.[0] };
}

function scan(root, language, files, { text, keyFunctions = [] }) {
  const options = [...(text ? [] : [ScanFlag.NO_TEXT]), ...keyFunctions.map((name) => ScanFlag.KEY + name)];
  const flags = [PYTHON_SCAN, Scan[language], ScanFlag.JSON, ...options, ScanFlag.END];
  const found = [];
  for (let at = 0; at < files.length; at += BATCH_FILES) {
    const result = spawnSync(PYTHON, [...flags, ...files.slice(at, at + BATCH_FILES)], {
      cwd: root,
      encoding: ENCODING,
      stdio: PIPE,
      maxBuffer: BUFFER,
    });
    // asked after a failure only: a shim exits as a scan with findings does, and then writes no report
    const failed = (reason) => {
      const need = answers(PYTHON, undefined, { cwd: root }) ? undefined : Need.PYTHON;
      return new CannotRun(fill(MESSAGES.SCAN_FAILED, { command: PYTHON, reason }), need);
    };
    if (result.status !== EXIT_CLEAN && result.status !== EXIT_FINDINGS) {
      throw failed(spawnReason(result, SHOWN_CHARS));
    }
    let data;
    try {
      data = JSON.parse(result.stdout);
    } catch (error) {
      throw failed(spawnReason(result, SHOWN_CHARS) || error.message);
    }
    for (const { file, line, key, message } of data) found.push({ rule: LITERAL_RULE, key, path: file, line, message });
  }
  return found;
}

function literalFindings(root, files, settings) {
  const { text = true, keyFunctions, linter } = settings;
  const byLanguage = Object.fromEntries(Object.values(Language).map((language) => [language, []]));
  const uncovered = new Map();
  for (const file of files) {
    const language = languageOf(root, file);
    if (language.covered) byLanguage[language.covered].push(file);
    if (language.uncovered) uncovered.set(language.uncovered, (uncovered.get(language.uncovered) ?? 0) + 1);
  }
  const options = keyFunctions ? { text, keyFunctions } : { text };
  const scripts = byLanguage[Language.SCRIPT];
  const linted = scripts.length ? lintScripts(root, scripts, { override: linter, options }) : { found: [], ignored: [] };
  const scanned = [Language.PYTHON, Language.SHELL].flatMap((language) =>
    scan(root, language, byLanguage[language], { text, keyFunctions }));
  const goFiles = byLanguage[Language.GO].filter((file) => !file.split(SLASH).slice(0, -1).includes(GO_SKIPPED_DIR));
  const compiled = [
    ...(goFiles.length ? scanGo(root, goFiles, { text }) : []),
    ...scanSwift(root, byLanguage[Language.SWIFT], { text }),
  ].map(({ file, line, key, message }) => ({ rule: LITERAL_RULE, key, path: file, line, message }));
  return { found: [...linted.found, ...scanned, ...compiled], notes: [...ignoredNotes(linted.ignored), ...uncoveredNotes(uncovered)] };
}

function uncoveredNotes(counts) {
  return [...counts].sort().map(([language, count]) =>
    fill(count === 1 ? MESSAGES.NOT_COVERED_ONE : MESSAGES.NOT_COVERED, { language, count }));
}

function ignoredNotes(files) {
  if (!files.length) return [];
  const named = [...files].sort().slice(0, NAMED_FILES).join(LIST_JOIN);
  return [fill(MESSAGES.IGNORED, { count: files.length, files: named })];
}

function templateFindings(root, files, { keyFunctions }) {
  const found = files.filter((file) => VUE_FILES.test(file)).flatMap((file) => {
    const full = join(root, file);
    let found;
    try {
      found = checkTemplate(readFileSync(full, ENCODING), full, compilerFor(full), { keyFunctions });
    } catch (error) {
      throw new CannotRun([file, error.message].join(LABEL_JOIN), error.need);
    }
    return found.map((one) => ({
      rule: one.kind,
      key: one.key,
      path: posix(isAbsolute(one.file) ? relative(root, one.file) : one.file),
      line: one.line,
      message: one.message,
    }));
  });
  return { found, notes: [] };
}

const CHECKS = Object.freeze({
  literals: { section: "literals", baseline: "literals-baseline.json", findings: literalFindings },
  "vue-template": { section: "vue_template", baseline: "vue-template-baseline.json", findings: templateFindings },
});

function setting(project, path) {
  const value = path.reduce((at, key) => at?.[key], project);
  if (value !== undefined && !isString(value)) {
    throw new CannotRun(fill(MESSAGES.WRONG_SETTING, { file: PROJECT_FILE, key: path.join(KEY_PATH_JOIN) }));
  }
  return value;
}

const line = (rule, path, number, message) => fill(MESSAGES.FINDING, { rule, path, line: number, message });
const lineOf = (item, message = item.message) => line(item.rule, item.path, item.line, message);
const byPlace = (a, b) => (a.path === b.path ? a.line - b.line : a.path < b.path ? -1 : 1);

/** The lines to print and the exit code. Nothing is printed before the whole check has run. */
function run(args) {
  const given = parseArgs(args);
  if (!Object.hasOwn(CHECKS, given.name)) throw new CannotRun(fill(MESSAGES.UNKNOWN_CHECK, { name: given.name }));
  const check = CHECKS[given.name];
  let root;
  try {
    root = realpathSync(resolve(given.root));
  } catch (error) {
    throw new CannotRun(error.message);
  }
  const { project, settings } = loadSettings({ root, key: SETTINGS_KEY, schema: SCHEMA, configFile: given.config });
  const own = settings[check.section] ?? {};
  const baselineFile = given.baseline ? posix(relative(root, resolve(given.baseline))) : check.baseline;
  const baseline = readBaseline(root, baselineFile, BASELINE_FIELDS);
  const result = check.findings(root, projectFiles(root, own.exclude ?? []), own);
  const found = result.found.sort(byPlace);
  const notes = result.notes.map((text) => fill(MESSAGES.NOTE, { text }));
  const cases = found.filter((item) => !NEVER_BASELINED.has(item.rule));
  const never = found.filter((item) => NEVER_BASELINED.has(item.rule));
  const { grown, stale } = compare(cases, baseline?.entries ?? [], BASELINE_FIELDS);
  const fresh = baseline
    ? grown.map(({ item, now, allowed }) => lineOf(item, fill(MESSAGES.GROWN, { message: item.message, now, allowed })))
    : cases.map((item) => lineOf(item));
  const lines = [...never.map((item) => lineOf(item)), ...fresh];

  if (given.list) {
    const isNew = new Set(baseline ? grown.map(({ item }) => item) : cases);
    const listed = found.map((item) => {
      const known = !isNew.has(item) && !NEVER_BASELINED.has(item.rule);
      return known ? fill(MESSAGES.LISTED, { line: lineOf(item) }) : lineOf(item);
    });
    return { lines: [...listed, ...notes], code: EXIT_CLEAN };
  }
  if (given.update) {
    if (baseline && grown.length) {
      return { lines: [...lines, fill(MESSAGES.REFUSED, { file: baselineFile }), ...notes], code: EXIT_FINDINGS };
    }
    const count = writeBaseline(root, baselineFile, cases, BASELINE_FIELDS);
    const written = fill(MESSAGES.WRITTEN, { file: baselineFile, count });
    const code = never.length ? EXIT_FINDINGS : EXIT_CLEAN;
    return { lines: [...never.map((item) => lineOf(item)), written, ...notes], code };
  }

  if (baseline) {
    const values = (item, now, allowed) => ({ key: item.key, now, allowed });
    for (const { item, now, allowed } of stale) {
      lines.push(line(Rule.STALE, baselineFile, baseline.lineOf(item), fill(MESSAGES.STALE, values(item, now, allowed))));
    }
    const base = baselineAtBase(root, baselineFile, BASELINE_FIELDS, {
      base: given.base ?? setting(project, BASE_KEY),
      devBranch: setting(project, DEV_BRANCH_KEY),
    });
    if (base.note) notes.push(fill(MESSAGES.NOTE, { text: base.note }));
    if (base.entries) {
      for (const { item, now, allowed } of growth(baseline.entries, base.entries, BASELINE_FIELDS)) {
        const message = fill(MESSAGES.GROWTH, { ...values(item, now, allowed), commit: base.commit });
        lines.push(line(Rule.GROWTH, baselineFile, baseline.lineOf(item), message));
      }
    }
  }
  if (!lines.length) return { lines: [...notes, fill(MESSAGES.CLEAN, { name: given.name })], code: EXIT_CLEAN };
  return { lines: [...lines, ...notes], code: EXIT_FINDINGS };
}

try {
  const { lines, code } = run(process.argv.slice(ARGS_START));
  process.stdout.write(lines.map((text) => text + NEWLINE).join(""));
  process.exitCode = code;
} catch (error) {
  const reason = error instanceof CannotRun ? error.message : error.stack;
  process.stderr.write(fill(MESSAGES.CANNOT, { reason }) + NEWLINE);
  if (error.need) process.stderr.write(fill(MESSAGES.NEEDS, { need: error.need }) + NEWLINE);
  process.exitCode = EXIT_CANNOT;
}
