#!/usr/bin/env node
// Skill lint: reports the defects of one skill folder that need no judgment. Read-only, no network, Node built-ins only.
//   node kit/bin/checks/check-skill.mjs <skill-folder>
// kit/docs/skill-lint.md lists every check with its repair. Doctor reads only the lines that begin with FAIL or WARN, so
// anything that goes wrong here must end as a FAIL line, never as a stack trace.
import { existsSync, readFileSync, readdirSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const SKILL_FILE = "SKILL.md";
const SCRIPTS_DIR = "scripts";
const NODE_MODULES = "node_modules";
const HIDDEN_PREFIX = ".";
const HOME_PREFIX = "~";
const MARKDOWN_EXT = ".md";
const SKILL_DIRS = ["scripts/", "references/", "examples/", "assets/", "templates/"];
const RELATIVE_PREFIXES = ["./", "../"];
const PROJECT_NAMES_PATH = "lint/project-names.txt";
const DEFAULT_DENYLIST = ".config/agent-kit/name-denylist.txt";
const TEXT_ENCODING = "utf8";
const NEWLINE = "\n";
const SPACE = " ";
const COMMENT = "#";
const MASK = "[private]";
const IGNORE_CASE = "i";
const IGNORE_CASE_ALL = "gi";
const EXECUTE_BITS = 0o111;
const ARGV_START = 2;
const HELP_FLAGS = new Set(["-h", "--help"]);
const OPTION_PREFIX = "-";
const USAGE = "usage: check-skill.mjs <skill-folder>\nExit 0: no FAIL. Exit 1: at least one FAIL. Exit 2: wrong arguments.";
const Exit = Object.freeze({ OK: 0, FAILED: 1, USAGE: 2 });

const SHARED = "yes";
const TRUE = "true";
const OTHER_TRUE = new Set(["true", "yes", "on", "1"]);

// The spec's limits come from agentskills.io/specification, the listing cap from code.claude.com/docs/en/skills. The others are ours.
const Limit = Object.freeze({
  NAME: 64,
  DESCRIPTION_MIN: 80,
  DESCRIPTION_SPEC: 1024,
  LISTING: 1536,
  BODY_ADVISED: 150,
  BODY_MAX: 500,
});

// tests/delivery/host-neutral.test.sh keeps a copy of both lists: change both or neither.
const TRACKERS = ["Trello", "Jira", "Linear", "Asana", "ClickUp", "YouTrack", "Basecamp", "Monday.com", "Shortcut"];
// Everyday English words in lower case, so only the capitalised form names the product.
const NEEDS_CAPITAL = new Set(["Linear", "Shortcut"]);
const CODE_HOSTS = ["GitHub", "GitLab", "Bitbucket"];
const CODE_HOST_LABEL = "the code host";
// Skills that ask a person which code host to use, so they have to name them.
const HOST_CHOICE_SKILLS = new Set(["scaffold"]);
// Where a person gets the kit: an address, not a choice of code host.
const KIT_ADDRESS = /https:\/\/github\.com\/AI-Crew-team\/agent-kit(?![\w-])[^\s)]*/g;
// One line per file may explain "change request" by these examples, as in tests/delivery/host-neutral.test.sh.
const EXAMPLE_WORDS = ["pull request", "merge request", "github", "gitlab"];
// Instructions that name no action or measure, so an agent cannot tell whether it followed them.
const EMPTY_PHRASES = [
  "make sure", "best practice", "be careful", "pay attention", "as appropriate", "as needed", "handle errors properly",
  "think carefully", "use common sense", "do a good job", "keep in mind",
];

const TRACKER_LABEL = "the tracker";
const EXACT_CASE = "";
const LINE_BREAK = /\r?\n/;
const WHITESPACE_RUN = /\s+/;
const WHITESPACE_RUNS = /\s+/g;
const REGEX_SPECIALS = /[\\^$.*+?()[\]{}|]/g;
const ESCAPED_MATCH = "\\$&";
const WORD_START = "(?<![A-Za-z0-9])";
const WORD_END = "(?![A-Za-z0-9])";
const ANY_SPACE = "\\s+";
const OPTIONAL_PLURAL = "s?";
const TYPED_ONLY_KEY = "disable-model-invocation";
const DESCRIPTION_KEY = "description";
const BOTH_LISTING_KEYS = "description plus when_to_use";
const NAME_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const TRIGGER_PHRASE = /\buse\s+(?:(?:it|this)\s+)?(?:when|before|after|for)\b/i;
const SENTENCE = /^[\s\S]*?[.!?](?=\s|$)/;
const GOTCHAS_HEADING = /^\s{0,3}#{1,6}\s+gotchas\b/i;
const DONE_WHEN = /\bdone\s+when\b/i;
const PLACEHOLDER = /\b(?:TODO|TBD|FIXME)\b/;

const FENCE_MARK = "---";
const CODE_FENCE = /^\s*(?:(?:[-*+]|\d+[.)])\s+)?(?<marks>`{3,}(?!.*`)|~{3,})(?<info>.*)$/;
const CODE_SPAN = /(?<!`)(`+)(?!`)(?<code>.*?[^`])\1(?!`)/g;
const CODE_OR_QUOTE = /(?<!`)(`+)(?!`)(?:.*?[^`])\1(?!`)|"[^"]*"|“[^”]*”/g;
const INLINE_LINK = /\]\(\s*(<[^<>]*>|(?:[^\s()]|\([^\s()]*\))+)(?:\s+(?:"[^"]*"|'[^']*'|\([^()]*\)))?\s*\)/g;
const LINK_DEFINITION = /^\s*\[(?!\^)[^\]]+\]:\s*(<[^<>]*>|\S+)/;
const ANGLE_BRACKETS = /^<|>$/g;
const IN_ANGLE_BRACKETS = /^<[^<>]*>$/;
const ANCHOR = /#.*$/;
const URL_SCHEME = /^[a-z][a-z0-9+.-]*:/i;
const TEMPLATE_CHARACTER = /[<>*{}$]/;
const LINE_REFERENCE = /:\d+$/;

// Frontmatter. This is a subset of YAML, enough for a skill's header and free of a dependency:
//   - keys of letters, digits, "_" and "-", plain or quoted; a repeated key keeps its last value
//   - plain, "double" and 'single' quoted values, each also over several indented lines
//   - block text after ">" or "|", with an optional "-", "+" or indent digit
//   - a nested block or an inline {map}: its own keys are in `maps`
//   - comments: a whole line, or after white space behind a value
// Not supported: lists, anchors, tags, and several documents. Lines in no known form are skipped.
const KEY_LINE = /^(["']?)([A-Za-z0-9_-]+)\1\s*:(?:\s+(.*))?$/;
const INDENTED = /^\s/;
const INDENT = /^\s*/;
const BLOCK_TEXT = /^([>|])[-+\d]{0,2}(?:\s+#.*)?$/;
const FOLDED = ">";
const TRAILING_COMMENT = /(?:^|\s+)#.*$/;
const DOUBLE_QUOTED = /^"((?:[^"\\]|\\[\s\S])*)"/;
const SINGLE_QUOTED = /^'((?:[^']|'')*)'/;
const DOUBLED_QUOTE = /''/g;
const QUOTE = "'";
const FOLDED_BREAK = /[ \t]*\n\s*/g;
const ESCAPE_OR_BREAK = /\\(?:\n\s*|x([0-9a-f]{2})|u([0-9a-f]{4})|U([0-9a-f]{8})|([\s\S]))|[ \t]*\n\s*/gi;
const ESCAPES = Object.freeze({ n: "\n", t: "\t", r: "\r", 0: "\0", a: "\x07", b: "\b", e: "\x1b", f: "\f", v: "\v", _: "\xa0" });
const BACKSLASH = "\\";
const HEX = 16;
const MAP_OPEN = "{";
const MAP_GAP = /[{,\s]*/y;
const MAP_ENTRY = /(["']?)([A-Za-z0-9_-]+)\1\s*:\s*("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|\{[^{}]*\}|\[[^\]]*\]|[^,{}]*)/y;

function decodeDouble(text) {
  return text.replace(ESCAPE_OR_BREAK, (token, hex2, hex4, hex8, letter) => {
    if (!token.startsWith(BACKSLASH)) return SPACE;
    const hex = hex2 ?? hex4 ?? hex8;
    if (hex !== undefined) return String.fromCodePoint(Number.parseInt(hex, HEX));
    return letter === undefined ? "" : (ESCAPES[letter] ?? letter);
  });
}

function readInlineMap(text) {
  const values = Object.create(null);
  let at = 0;
  for (;;) {
    MAP_GAP.lastIndex = at;
    MAP_GAP.exec(text);
    MAP_ENTRY.lastIndex = MAP_GAP.lastIndex;
    const entry = MAP_ENTRY.exec(text);
    if (!entry) return values;
    at = MAP_ENTRY.lastIndex; // before readFlow, which reads a nested map with the same patterns
    const [, , key, value] = entry;
    values[key] = readFlow([value.trim()]).text;
  }
}

/** A value that starts on `parts[0]`; the other parts are its indented lines, trimmed. */
function readFlow(parts) {
  const whole = parts.join(NEWLINE);
  const double = DOUBLE_QUOTED.exec(whole);
  if (double) return { text: decodeDouble(double[1]) };
  const single = SINGLE_QUOTED.exec(whole);
  if (single) return { text: single[1].replace(FOLDED_BREAK, SPACE).replace(DOUBLED_QUOTE, QUOTE) };
  const text = parts.map((p) => p.replace(TRAILING_COMMENT, "").trim()).filter(Boolean).join(SPACE);
  return whole.startsWith(MAP_OPEN) ? { text, map: readInlineMap(text) } : { text };
}

function dedent(lines) {
  const first = lines.find((l) => l.trim() !== "") ?? "";
  const width = INDENT.exec(first)[0].length;
  return lines.map((l) => l.slice(Math.min(width, INDENT.exec(l)[0].length)));
}

function readValue(inline, indented) {
  const head = inline.trim();
  const block = BLOCK_TEXT.exec(head);
  if (block) {
    if (block[1] === FOLDED) return { text: indented.map((l) => l.trim()).filter(Boolean).join(SPACE) };
    return { text: dedent(indented).join(NEWLINE).trim() };
  }
  if (head !== "" && !head.startsWith(COMMENT)) return readFlow([head, ...indented.map((l) => l.trim())]);
  const own = indented.filter((l) => l.trim() !== "" && !l.trim().startsWith(COMMENT));
  if (own.length > 0 && KEY_LINE.test(own[0].trim())) {
    return { text: own.join(NEWLINE).trim(), map: readMapping(dedent(own)).values };
  }
  return readFlow(own.map((l) => l.trim()));
}

function readMapping(lines) {
  const values = Object.create(null);
  const maps = Object.create(null);
  let at = 0;
  while (at < lines.length) {
    const key = KEY_LINE.exec(lines[at]);
    at += 1;
    if (!key) continue;
    const start = at;
    while (at < lines.length && (lines[at].trim() === "" || INDENTED.test(lines[at]))) at += 1;
    const [, , name, inline = ""] = key;
    const { text, map } = readValue(inline, lines.slice(start, at));
    values[name] = text;
    maps[name] = map;
  }
  return { values, maps };
}

/** Null without a closed frontmatter block. `bodyStart` is the index in `lines` of the first body line. */
export function parseFrontmatter(text) {
  const lines = text.split(LINE_BREAK);
  if (lines.at(-1) === "") lines.pop();
  if (lines.length === 0 || lines[0].trim() !== FENCE_MARK) return null;
  const close = lines.findIndex((l, i) => i > 0 && l.trim() === FENCE_MARK);
  if (close === -1) return null;
  const { values, maps } = readMapping(lines.slice(1, close));
  return { fm: values, maps, lines, bodyStart: close + 1 };
}

export function firstSentence(text) {
  const whole = text.trim();
  return SENTENCE.exec(whole)?.[0] ?? whole;
}

const characters = (text) => [...text].length;
const oneLine = (text) => text.replace(WHITESPACE_RUNS, SPACE).trim();

/** Matches `text` literally as a whole word: it ends at anything but an ASCII letter or digit. */
function wordPattern(text, flags) {
  return new RegExp(WORD_START + text.replace(REGEX_SPECIALS, ESCAPED_MATCH) + WORD_END, flags);
}

function readNames(path) {
  if (!path || !existsSync(path)) return [];
  return readFileSync(path, TEXT_ENCODING).split(LINE_BREAK).map((l) => l.trim()).filter((l) => l !== "" && !l.startsWith(COMMENT));
}

/** The lines outside fenced code, as { number, text }, with 1-based numbers of the whole file. */
function proseLines(lines, start = 0) {
  const prose = [];
  let open = null;
  for (let i = start; i < lines.length; i += 1) {
    const fence = CODE_FENCE.exec(lines[i]);
    if (open) {
      if (fence && fence.groups.marks.startsWith(open) && fence.groups.info.trim() === "") open = null;
    } else if (fence) {
      open = fence.groups.marks;
    } else {
      prose.push({ number: i + 1, text: lines[i] });
    }
  }
  return prose;
}

const codeSpans = (text) => [...text.matchAll(CODE_SPAN)].map((m) => m.groups.code.trim());

function checkName(fm, folder, report) {
  const name = fm.name ?? "";
  if (name === "") {
    report.fail("frontmatter has no name");
    return;
  }
  if (name.length > Limit.NAME || !NAME_PATTERN.test(name)) {
    report.fail(`name "${name}": use lowercase letters, digits and single hyphens, at most ${Limit.NAME} characters`);
  }
  if (name !== basename(folder)) report.fail(`name "${name}" differs from the folder name "${basename(folder)}"`);
}

function checkDescription(fm, report) {
  const description = (fm.description ?? "").trim();
  const flag = fm[TYPED_ONLY_KEY] ?? "";
  const typedOnly = OTHER_TRUE.has(flag.toLowerCase());
  if (typedOnly && flag !== TRUE) {
    report.warn(`disable-model-invocation is "${flag}": write true, the only spelling the kit's other checks know`);
  }
  if (description === "") {
    report.fail("frontmatter has no description");
    return description;
  }
  const length = characters(description);
  const listed = length + characters((fm.when_to_use ?? "").trim());
  if (listed > Limit.LISTING) {
    const what = listed === length ? DESCRIPTION_KEY : BOTH_LISTING_KEYS;
    report.fail(`${what} has ${listed} characters: Claude Code cuts it at ${Limit.LISTING}`);
  } else if (length > Limit.DESCRIPTION_SPEC) {
    report.warn(`description has ${length} characters: the Agent Skills spec allows ${Limit.DESCRIPTION_SPEC}`);
  }
  if (typedOnly) return description;
  if (length < Limit.DESCRIPTION_MIN) {
    report.warn(`description has ${length} characters, under ${Limit.DESCRIPTION_MIN}: probably too vague to be picked`);
  }
  if (!TRIGGER_PHRASE.test(description)) report.warn('description has no "Use when ...": say which requests should load the skill');
  return description;
}

function checkBody(body, prose, report) {
  if (body.length > Limit.BODY_MAX) {
    report.fail(`body has ${body.length} lines, over the limit of ${Limit.BODY_MAX}: move detail into references/`);
  } else if (body.length > Limit.BODY_ADVISED) {
    report.warn(`body has ${body.length} lines, over ${Limit.BODY_ADVISED}: move detail that only one step needs into references/`);
  }
  if (!prose.some((l) => GOTCHAS_HEADING.test(l.text))) report.warn("no Gotchas section: add the traps this work has shown");
  if (!DONE_WHEN.test(body.join(NEWLINE))) report.warn('no "Done when": give each step a result the agent can check');
  const phrases = EMPTY_PHRASES.map((phrase) => {
    const source = WORD_START + phrase.replaceAll(SPACE, ANY_SPACE) + OPTIONAL_PLURAL + WORD_END;
    return { phrase, pattern: new RegExp(source, IGNORE_CASE) };
  });
  for (const { number, text } of prose) {
    const plain = text.replace(CODE_OR_QUOTE, SPACE);
    if (PLACEHOLDER.test(plain)) report.fail(`SKILL.md:${number}: placeholder left: ${text}`);
    for (const { phrase, pattern } of phrases) {
      if (pattern.test(plain)) report.warn(`SKILL.md:${number}: filler "${phrase}": name the action or the measure instead`);
    }
  }
}

function checkNeutral(skill, lines, projects, denied, report) {
  const groups = [
    { label: TRACKER_LABEL, names: TRACKERS },
    { label: CODE_HOST_LABEL, names: HOST_CHOICE_SKILLS.has(skill) ? [] : CODE_HOSTS },
    { label: "the owner project", names: projects },
  ].flatMap(({ label, names }) => names.map((name) => ({ label, name, pattern: wordPattern(name, label === TRACKER_LABEL && NEEDS_CAPITAL.has(name) ? EXACT_CASE : IGNORE_CASE) })));
  const example = lines.findIndex((line) => EXAMPLE_WORDS.every((word) => line.toLowerCase().includes(word)));
  lines.forEach((line, i) => {
    const text = line.replace(KIT_ADDRESS, "");
    for (const { label, name, pattern } of groups) {
      if (label === CODE_HOST_LABEL && i === example) continue;
      if (pattern.test(text)) report.fail(`SKILL.md:${i + 1}: names ${label} "${name}", but the skill is shared: use a neutral word`);
    }
    if (denied.some((pattern) => line.search(pattern) !== -1)) {
      report.fail(`SKILL.md:${i + 1}: names a word from the name denylist, but the skill is shared`);
    }
  });
}

function markdownFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    if (entry.name.startsWith(HIDDEN_PREFIX) || entry.name === NODE_MODULES) return [];
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return markdownFiles(path);
    if (!entry.name.toLowerCase().endsWith(MARKDOWN_EXT)) return [];
    return statSync(path, { throwIfNoEntry: false })?.isDirectory() ? [] : [path];
  });
}

function decodeTarget(target) {
  try {
    return decodeURIComponent(target);
  } catch {
    return target; // a bare "%" is legal in a file name
  }
}

const inSkillFolder = (target) => SKILL_DIRS.some((d) => target.startsWith(d));

function linkTargets(text) {
  const plain = text.replace(CODE_SPAN, SPACE);
  const links = [...plain.matchAll(INLINE_LINK)].map((m) => m[1]);
  const definition = LINK_DEFINITION.exec(plain);
  if (definition) links.push(definition[1]);
  // A bare `examples/` speaks of the kind of folder, not of a file in this skill.
  const spans = codeSpans(text).filter((s) => inSkillFolder(s) && !SKILL_DIRS.includes(s) && !WHITESPACE_RUN.test(s));
  return [...links.map((l) => (IN_ANGLE_BRACKETS.test(l) ? l.replace(ANGLE_BRACKETS, "") : l)), ...spans];
}

function isChecked(target) {
  if (URL_SCHEME.test(target) || TEMPLATE_CHARACTER.test(target) || LINE_REFERENCE.test(target)) return false;
  if (target.startsWith(HOME_PREFIX)) return false;
  return inSkillFolder(target) || RELATIVE_PREFIXES.some((p) => target.startsWith(p)) || target.toLowerCase().endsWith(MARKDOWN_EXT);
}

function checkLinks(folder, report) {
  for (const path of markdownFiles(folder)) {
    const file = relative(folder, path);
    let text;
    try {
      text = readFileSync(path, TEXT_ENCODING);
    } catch (error) {
      report.fail(`cannot read ${file}: ${error.code ?? error.message}`);
      continue;
    }
    const lines = text.split(LINE_BREAK);
    const seen = new Set();
    for (const line of proseLines(lines)) {
      for (const raw of linkTargets(line.text)) {
        const target = raw.replace(ANCHOR, "");
        if (seen.has(target) || !isChecked(target)) continue;
        seen.add(target);
        const spellings = [target, decodeTarget(target)];
        const found = [dirname(path), folder].some((base) => spellings.some((t) => existsSync(resolve(base, t))));
        if (!found) report.fail(`${file}:${line.number}: links to ${target}, which does not exist`);
      }
    }
  }
}

function checkScripts(folder, prose, report) {
  const dir = join(folder, SCRIPTS_DIR);
  if (!existsSync(dir)) return;
  const called = new Set(prose.flatMap((l) => codeSpans(l.text)).map((s) => join(s.split(WHITESPACE_RUN)[0])));
  for (const name of readdirSync(dir)) {
    const script = join(SCRIPTS_DIR, name);
    const stat = statSync(join(folder, script), { throwIfNoEntry: false });
    if (!stat?.isFile() || (stat.mode & EXECUTE_BITS) !== 0 || !called.has(script)) continue;
    report.warn(`${script} is run directly but is not executable: chmod +x it, or call it through its interpreter`);
  }
}

function runChecks(folder, projectNames, denied, report) {
  if (!existsSync(folder)) {
    report.fail(`no such folder: ${folder}`);
    return;
  }
  const skillFile = join(folder, SKILL_FILE);
  if (!existsSync(skillFile)) {
    report.fail(`no SKILL.md in ${folder}`);
    return;
  }
  const parsed = parseFrontmatter(readFileSync(skillFile, TEXT_ENCODING));
  if (!parsed) {
    report.fail(`SKILL.md in ${folder} does not open with a closed frontmatter block (--- above and below)`);
    return;
  }
  const { fm, maps, lines, bodyStart } = parsed;
  const body = lines.slice(bodyStart);
  const prose = proseLines(lines, bodyStart);
  checkName(fm, folder, report);
  const description = checkDescription(fm, report);
  const sentence = firstSentence(description);
  report.fact({ descriptionLength: characters(description), firstSentence: sentence, firstSentenceLength: characters(sentence), bodyLines: body.length });
  checkBody(body, prose, report);
  if (fm.share !== undefined) report.warn("share stands outside metadata, where it has no effect: indent it under metadata");
  if (maps.metadata?.share === SHARED) checkNeutral(fm.name, lines, readNames(projectNames), denied, report);
  checkLinks(folder, report);
  checkScripts(folder, prose, report);
}

function namesFromEnvironment() {
  return { brainDir: process.env.BRAIN_DIR, denylist: process.env.AGENT_KIT_DENYLIST || join(homedir(), DEFAULT_DENYLIST) };
}

/** `names` holds two paths, either of which may not exist. No text in the result shows a word of the denylist. */
export function checkSkill(folder, names = namesFromEnvironment()) {
  const result = { fails: [], warns: [], facts: {} };
  let denied = [];
  const clean = (text) => denied.reduce((t, pattern) => t.replace(pattern, MASK), oneLine(text));
  const report = {
    fail: (text) => result.fails.push(clean(text)),
    warn: (text) => result.warns.push(clean(text)),
    fact: (facts) => { result.facts = { ...facts, firstSentence: clean(facts.firstSentence) }; },
  };
  try {
    denied = readNames(names.denylist).map((word) => wordPattern(word, IGNORE_CASE_ALL));
    const projectNames = names.brainDir ? join(names.brainDir, PROJECT_NAMES_PATH) : "";
    runChecks(resolve(folder), projectNames, denied, report);
  } catch (error) {
    report.fail(`the check stopped early: ${error.message}`);
  }
  return result;
}

function main(args) {
  if (args.length === 1 && HELP_FLAGS.has(args[0])) {
    console.log(USAGE);
    return Exit.OK;
  }
  if (args.length !== 1 || args[0] === "" || args[0].startsWith(OPTION_PREFIX)) {
    console.error(USAGE);
    return Exit.USAGE;
  }
  const { fails, warns, facts } = checkSkill(args[0]);
  if (facts.descriptionLength) {
    console.log(`description: ${facts.descriptionLength} characters; first sentence (${facts.firstSentenceLength}): ${facts.firstSentence}`);
  }
  if (facts.bodyLines !== undefined) console.log(`body: ${facts.bodyLines} lines`);
  for (const text of fails) console.log(`FAIL ${text}`);
  for (const text of warns) console.log(`WARN ${text}`);
  console.log(fails.length === 0 ? `OK (${warns.length} WARN)` : `${fails.length} FAIL, ${warns.length} WARN`);
  return fails.length === 0 ? Exit.OK : Exit.FAILED;
}

// The command also runs through a link, so compare real paths. An import has another entry file, or none.
const ENTRY = process.argv[1];
if (ENTRY && existsSync(ENTRY) && realpathSync(ENTRY) === realpathSync(fileURLToPath(import.meta.url))) {
  process.exitCode = main(process.argv.slice(ARGV_START));
}
