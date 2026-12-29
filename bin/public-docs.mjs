#!/usr/bin/env node
// Writes and checks the generated lists of the public pages (README.md and docs/**/*.md). See bin/public-docs for usage and exit codes.
// The kit is read from the repo this script is in, the text data from its bin/public-docs.json; the pages from --docs DIR.
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const NAME = 'public-docs';
const USAGE = `Usage: bin/public-docs write [--docs DIR] [--draft]
       bin/public-docs check [--docs DIR] [--draft]`;
const Exit = Object.freeze({ OK: 0, PROBLEM: 1, USAGE: 2 });
const Command = Object.freeze({ WRITE: 'write', CHECK: 'check' });
const Flag = Object.freeze({ DOCS: '--docs', DRAFT: '--draft', PREFIX: '--' });
const ARGV_START = 2;
const NL = '\n';
const BACKTICK = '`';
const HELP_WORD = 'help';
const PARENT_FOLDER = '..';
const COMMA = ',';
const HASH = '#';
const QUERY = '?';
const KEEP_GROUP_ONE = '$1';
const SETTINGS_PREFIX = '<settings folder>/';
const KIT_PREFIX = 'kit/';
const WORD_BOUNDARY = '\\b';
const ToolField = Object.freeze({ NAME: 0, COMMAND: 1, FOLDER: 3, LABEL: 4, ACCOUNTS: 6 });
const EMPTY = '';
const SPACE = ' ';
const UTF8 = 'utf8';
const MD_EXT = '.md';
const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DATA_FILE = 'bin/public-docs.json';
const README = 'README.md';
const LAUNCHER = 'agent-kit';
const INSTALL = 'install.sh';
const DOCS_FOLDER = 'docs';
const FEATURES_FOLDER = 'features';   // a published spec and plan, for the people who build the item; gone when it lands
const KIT_SKILLS = 'kit/skills';
const KIT_HOOKS = 'kit/hooks';
const KIT_DOCS = 'kit/docs';
const KIT_FOLDER = 'kit';
const DENY_FILE = 'kit/settings/claude/deny.json';
const BRAIN_SKILL_FOLDERS = Object.freeze(['brain-template/skills', 'brain/skills']);
const SKILL_FILE = 'SKILL.md';
const HOOK_META = 'meta.yaml';
const HOOK_RUN = 'run.sh';
const ADAPTATION = 'ADAPTATION.md';
const CLAUDE = 'claude';
const MAX_SCAN_BYTES = 2000000;
const SKIP_FOLDERS = new Set(['node_modules', '.git']);

const Kind = Object.freeze({ REFUSES: 'refuses', SENDS_BACK: 'sends-back', TELLS: 'tells', BACKGROUND: 'background' });
const KIND_ORDER = Object.freeze([Kind.REFUSES, Kind.SENDS_BACK, Kind.TELLS, Kind.BACKGROUND]);
const KIND_TITLES = Object.freeze({
  [Kind.REFUSES]: 'Refuses',
  [Kind.SENDS_BACK]: 'Sends a reply back',
  [Kind.TELLS]: 'Tells the agent',
  [Kind.BACKGROUND]: 'Works in the background',
});
const SUPPORTED = 'Supported';
const COMING_STATUS = 'Coming';
const IS_WORD = 'is';
const ARE_WORD = 'are';
const AND_WORD = ' and ';
const SUPPORTED_WORD = 'supported';
const COMING_WORD = 'coming';
const EXPERIMENTAL_WORD = 'experimental';
const SENTENCE_END = '.';
const TWO = 2;
const YES = 'Yes';
const NO = 'No';
const NONE = 'none';
const DASH = '-';
const GAP_SEPARATOR = ', ';
const ONE_ACCOUNT = 'One';
const MANY_ACCOUNTS = 'As many as you like';
const ACCOUNT_ONE_VAR = '$ONE';
const HOME_PREFIX = '~/';
const EXAMPLE_SKILL = 'planning';
const OFF_SUFFIX = '=off';
const TOOLS_HEADER = '| Tool | Status | You type |';
const ACCOUNTS_HEADER = '| Tool | Command | Usual settings folder | Accounts |';
const SKILLS_HEADER = '| Command | What it does | Starts by itself |';
const HOOKS_HEADER = '| Name | What it does | Turn it off |';
const TABLE_RULE = '| --- | --- | --- |';
const TABLE_RULE_4 = '| --- | --- | --- | --- |';
const ALL = 'all';

const DenyKind = Object.freeze({
  READ: Object.freeze({ tool: 'Read', title: "### Files it can't read" }),
  BASH: Object.freeze({ tool: 'Bash', title: "### Commands it can't run" }),
  EDIT: Object.freeze({ tool: 'Edit', title: "### Files it can't change" }),
});
const DENY_RE = /^(?<tool>\w+)\((?<pattern>.*)\)$/s;
const SETTINGS_RELATIVE_RE = /^\/(?!\/)/;

const FRONT_RE = /^---\r?\n([\s\S]*?)\r?\n---/;
const FRONT_TOP_RE = /^\S/;
const FRONT_META_RE = /^metadata:\s*$/;
const FRONT_NOAUTO_RE = /^disable-model-invocation:\s*true\s*$/;
const FRONT_SHARE_RE = /^\s+share:\s*(\S+)/;
const FRONT_TOOLS_RE = /^\s+tools:\s*\[(.*)\]/;
const SHARE_YES = 'yes';
const HOOK_SHARE_RE = /^share:\s*yes\s*$/m;
const TOOLS_TABLE_RE = /^readonly TOOLS="([^"]*)"/m;
const USAGE_LINE_RE = /^#\s+agent-kit\s+(\S+)/;
const LINE_SPLIT_RE = /\r?\n/;
const FIELD_SEPARATOR = '|';
const TOOL_FIELDS = 7;
const AGENT_KIT_VAR_RE = /AGENT_KIT_[A-Z0-9_]+/g;
const SCHEME_RE = /^[a-z][a-z0-9+.-]*:/i;

const START_RE = /^<!-- generated: (\S+) -->\s*$/;
const END_RE = /^<!-- end generated -->\s*$/;
const ONE_START_RE = /^<!--\s*one tool:\s*(\S+)\s*-->\s*$/;
const ONE_END_RE = /^<!--\s*end one tool\s*-->\s*$/;
const FENCE_OPEN_RE = /^ {0,3}(`{3,}|~{3,})/;
const BACKTICK_RUN_RE = /(`+)([^`]|[^`][\s\S]*?[^`])\1(?!`)/g;
const NOT_NEWLINE_RE = /[^\n]/g;
const HTML_COMMENT_RE = /<!--[\s\S]*?-->/g;
const TODO_RE = /\bTODO\b/;
const TODO_MESSAGE = 'visible TODO: finish it or remove it before publishing';
const MD_LINK_RE = /!?\[(?:[^[\]]|\[[^\]]*\])*\]\(\s*<?([^)\s>]+)>?(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/g;
const REF_LINK_RE = /^ {0,3}\[[^\]]+\]:\s*<?([^\s>]+)>?/gm;
const HTML_LINK_RE = /<(?:img|a)\b[^>]*?\b(?:src|href)\s*=\s*["']([^"']+)["']/gi;
const HEADING_RE = /^ {0,3}#{1,6}\s+(.*?)\s*#*\s*$/;
const HTML_ID_RE = /\b(?:id|name)\s*=\s*["']([^"']+)["']/g;
const HEADING_MARKUP_RE = /<[^>]*>|!?\[([^\]]*)\]\([^)]*\)/g;
const SLUG_DROP_RE = /[^\p{L}\p{N}\s_-]/gu;
const WHITESPACE_RE = /\s/g;
const WHITESPACES_RE = /\s+/g;
const PIPE_RE = /\|/g;
const ESCAPED_PIPE = '\\|';
const COMMAND_RE = /^(?<lead>[/$])(?<name>[a-z0-9-]+)(?=\s|$)/;
const AGENT_KIT_WORD_RE = /(?<![\w/.-])agent-kit\s+(\S+)/g;
const TRAILING_PUNCT_RE = /[.,;:)]+$/;
const CAPITAL_RE = /^[A-Z][A-Z0-9_]*$/;
const ANGLE_RE = /^<[^>]+>$/;
const BRACKET_RE = /^\[.*\]$/;
const ACCOUNT_RE = /^[a-z0-9][a-z0-9-]*$/;
const KIT_PATH_RE = /(?<![\w./-]|agent-kit\/)(?:~\/\.local\/share\/agent-kit\/source\/)?((?:kit|kit-bin|kit-docs|kit-agents)\/[^\s`'"),;]*)/g;
const PATH_SKIP_RE = /[*<>{}$[\]]/;
const PATH_TRAILING_RE = /[.:]+$/;
const KIT_ALIAS_RE = /^kit-/;
const ANY_AGENT_RE = /\bany\s+(?:\w+\s+){0,2}agents?\b/gi;
const REGEX_ESCAPE_RE = /[.*+?^${}()|[\]\\]/g;
const ESCAPE_REPLACEMENT = '\\$&';
const LEADING_CHAR_RE = /^./;

const LeadChar = Object.freeze({ SLASH: '/', DOLLAR: '$' });
const Region = Object.freeze({ TEXT: 'text', CODE: 'code', EDGE: 'edge', GEN: 'gen' });

const problems = [];
const dataProblem = (msg) => problems.push(`${DATA_FILE}: ${msg}`);
const pageProblem = (file, line, msg) => problems.push(`${file}:${line}: ${msg}`);
const read = (file) => readFileSync(file, UTF8);
const isDir = (p) => existsSync(p) && statSync(p).isDirectory();
const isFile = (p) => existsSync(p) && statSync(p).isFile();
const subfolders = (dir) => (isDir(dir) ? readdirSync(dir).filter((n) => isDir(join(dir, n))).sort() : []);
const inlineCode = (text) => [BACKTICK, text, BACKTICK].join(EMPTY);
const cell = (text) => text.replace(PIPE_RE, ESCAPED_PIPE);
const row = (...cells) => `| ${cells.join(' | ')} |`;
const byLabel = (a, b) => a.label.localeCompare(b.label);
const lineAt = (text, offset) => text.slice(0, offset).split(NL).length;
const toRegexSource = (s) => s.replace(REGEX_ESCAPE_RE, ESCAPE_REPLACEMENT);
const usageExit = (msg) => {
  process.stderr.write(`${NAME}: ${msg}${NL}${USAGE}${NL}`);
  process.exit(Exit.USAGE);
};

function parseArgs(argv) {
  const opts = { command: null, docs: ROOT, draft: false };
  const [command, ...rest] = argv;
  if (command !== Command.WRITE && command !== Command.CHECK) usageExit('unknown or missing command');
  opts.command = command;
  for (let i = 0; i < rest.length; i += 1) {
    if (rest[i] === Flag.DRAFT) opts.draft = true;
    else if (rest[i] === Flag.DOCS) {
      i += 1;
      if (i >= rest.length || rest[i].startsWith(Flag.PREFIX)) usageExit(`${Flag.DOCS} needs a folder`);
      opts.docs = resolve(rest[i]);
    } else usageExit(`unexpected: ${rest[i]}`);
  }
  if (!isDir(opts.docs)) usageExit(`not a folder: ${opts.docs}`);
  if (!isFile(join(opts.docs, README))) usageExit(`no ${README} in ${opts.docs}`);
  if (!isFile(join(opts.docs, LAUNCHER))) usageExit(`no ${LAUNCHER} in ${opts.docs}`);
  return opts;
}

function frontmatter(file) {
  const info = { share: false, noAuto: false, tools: [] };
  const m = read(file).match(FRONT_RE);
  if (!m) return info;
  let inMeta = false;
  for (const line of m[1].split(LINE_SPLIT_RE)) {
    if (FRONT_TOP_RE.test(line)) {
      inMeta = FRONT_META_RE.test(line);
      if (FRONT_NOAUTO_RE.test(line)) info.noAuto = true;
    } else if (inMeta) {
      const share = line.match(FRONT_SHARE_RE);
      const tools = line.match(FRONT_TOOLS_RE);
      if (share) info.share = share[1] === SHARE_YES;
      if (tools) info.tools = tools[1].split(COMMA).map((t) => t.trim()).filter(Boolean);
    }
  }
  return info;
}

function readSkillFolder(dir) {
  const skills = new Map();
  for (const name of subfolders(dir)) if (isFile(join(dir, name, SKILL_FILE))) skills.set(name, frontmatter(join(dir, name, SKILL_FILE)));
  return skills;
}

// The kit's skills (all of them, shared or not), the shared brain skills, and the public ones: shared, or every kit folder with --draft.
function loadSkills(draft) {
  const kitAll = readSkillFolder(join(ROOT, KIT_SKILLS));
  const brainDir = BRAIN_SKILL_FOLDERS.map((d) => join(ROOT, d)).find(isDir);
  const brainShared = new Map([...(brainDir ? readSkillFolder(brainDir) : new Map())].filter(([, info]) => info.share));
  const known = new Set([...kitAll.keys(), ...brainShared.keys()]);
  const publicSkills = new Map();
  for (const [name, info] of kitAll) if (draft || info.share) publicSkills.set(name, info);
  for (const [name, info] of brainShared) if (!publicSkills.has(name)) publicSkills.set(name, info);
  return { known, publicSkills };
}

function loadHooks() {
  const folders = subfolders(join(ROOT, KIT_HOOKS));
  const shared = (name) => isFile(join(ROOT, KIT_HOOKS, name, HOOK_META)) && HOOK_SHARE_RE.test(read(join(ROOT, KIT_HOOKS, name, HOOK_META)));
  return { folders: new Set(folders), shared: new Set(folders.filter(shared)) };
}

function loadLauncher(file) {
  const text = read(file);
  const table = text.match(TOOLS_TABLE_RE);
  const tools = new Map();
  if (table) {
    for (const line of table[1].split(NL)) {
      const f = line.split(FIELD_SEPARATOR);
      if (f.length >= TOOL_FIELDS) tools.set(f[ToolField.NAME], { name: f[ToolField.NAME], command: f[ToolField.COMMAND], folder: f[ToolField.FOLDER], label: f[ToolField.LABEL], accounts: f[ToolField.ACCOUNTS] });
    }
  }
  const words = new Set([HELP_WORD]);
  for (const line of text.split(LINE_SPLIT_RE)) {
    if (!line.startsWith(HASH)) break;
    const w = line.match(USAGE_LINE_RE);
    if (w) words.add(w[1]);
  }
  return { found: Boolean(table), tools, words };
}

function loadData() {
  try {
    return JSON.parse(read(join(ROOT, DATA_FILE)));
  } catch (e) {
    dataProblem(`cannot read the data file: ${e.message}`);
    return null;
  }
}

function checkData(data, ctx) {
  const { skills, hooks, launcher } = ctx;
  const groups = data.groups ?? [];
  const entries = data.skills ?? {};
  for (const name of skills.publicSkills.keys()) if (!(name in entries)) dataProblem(`skill ${name} has no entry in skills`);
  for (const [name, entry] of Object.entries(entries)) {
    if (!skills.known.has(name)) dataProblem(`skills entry ${name} is not a skill of the kit`);
    else if (!groups.includes(entry.group)) dataProblem(`skill ${name} has a group that is not in groups: ${entry.group}`);
  }
  const listed = { ...(data.hooks ?? {}), ...(data.unlistedHooks ?? {}) };
  for (const name of hooks.shared) if (!(name in listed)) dataProblem(`hook ${name} is in neither hooks nor unlistedHooks`);
  for (const name of Object.keys(listed)) {
    if (!hooks.folders.has(name)) dataProblem(`hook ${name} has no folder in ${KIT_HOOKS}`);
    else if (!hooks.shared.has(name)) dataProblem(`hook ${name} is listed but its ${HOOK_META} does not say share: ${SHARE_YES}`);
  }
  for (const [name, hook] of Object.entries(data.hooks ?? {})) {
    if (!KIND_ORDER.includes(hook.kind)) dataProblem(`hook ${name} has an unknown kind: ${hook.kind}`);
    const runFile = join(ROOT, KIT_HOOKS, name, HOOK_RUN);
    if (hook.off && !(isFile(runFile) && read(runFile).includes(hook.off))) dataProblem(`hook ${name}: ${hook.off} does not occur in its ${HOOK_RUN}`);
  }
  checkTools(data.tools ?? {}, launcher);
  checkSystems(data.systems);
  for (const command of Object.keys(data.pending ?? {})) {
    if (skills.publicSkills.has(command.replace(LEADING_CHAR_RE, EMPTY))) dataProblem(`pending command ${command} is a public skill: remove it from pending`);
  }
}

function checkTools(tools, launcher) {
  if (!launcher.found) dataProblem(`the launcher ${LAUNCHER} has no TOOLS table`);
  for (const name of launcher.tools.keys()) if (!(name in tools)) dataProblem(`launcher tool ${name} has no entry in tools`);
  for (const [name, tool] of Object.entries(tools)) {
    if (!tool.coming && launcher.found && !launcher.tools.has(name)) dataProblem(`tools entry ${name} is not in the launcher`);
    if (tool.proof && !existsSync(join(ROOT, tool.proof))) dataProblem(`tool ${name}: proof file ${tool.proof} is missing`);
  }
}

function checkSystems(systems) {
  if (!systems || typeof systems !== 'object') {
    dataProblem('systems is missing: list the systems in systems');
    return;
  }
  for (const [name, system] of Object.entries(systems)) {
    if (system.proof && !existsSync(join(ROOT, system.proof))) dataProblem(`system ${name}: proof file ${system.proof} is missing`);
  }
}

// The publish check also wants a recorded run (a proof file) for each tool and system that is supported on its own.
function checkRecorded(data) {
  for (const [name, tool] of Object.entries(data.tools ?? {})) {
    if (!tool.coming && !tool.proof) dataProblem(`tool ${name}: no recorded run; put its file in proof`);
  }
  for (const [name, system] of Object.entries(data.systems ?? {})) {
    if (!system.coming && !system.experimental && !system.byToolRuns && !system.proof) dataProblem(`system ${name}: no recorded run; put its file in proof`);
  }
}

// "Mac and Linux", "Mac, Linux and BSD": the labels joined as a sentence says them.
function joinLabels(labels) {
  if (labels.length < TWO) return labels.join(EMPTY);
  return `${labels.slice(0, -1).join(GAP_SEPARATOR)}${AND_WORD}${labels[labels.length - 1]}`;
}

function systemSentence(labels, word) {
  return [joinLabels(labels), labels.length === 1 ? IS_WORD : ARE_WORD, word + SENTENCE_END].join(SPACE);
}

// One entry per tool the pages name: its label, prefix, proof, coming flag and the launcher's fields.
function toolList(data, launcher) {
  const names = new Set([...Object.keys(data.tools ?? {}), ...launcher.tools.keys()]);
  return [...names].map((name) => {
    const entry = data.tools?.[name] ?? {};
    const fromLauncher = launcher.tools.get(name) ?? {};
    return { name, label: entry.label ?? fromLauncher.label ?? name, prefix: entry.prefix, proof: entry.proof, status: entry.status, coming: Boolean(entry.coming), launcher: fromLauncher };
  });
}

const BLOCKS = {
  tools({ tools }) {
    const sorted = [...tools.filter((t) => !t.coming).sort(byLabel), ...tools.filter((t) => t.coming).sort(byLabel)];
    const rows = sorted.map((t) => {
      const status = t.coming ? COMING_STATUS : (t.status ?? SUPPORTED);
      return row(t.label, status, t.coming ? DASH : inlineCode(`${t.prefix}${EXAMPLE_SKILL}`));
    });
    return [TOOLS_HEADER, TABLE_RULE, ...rows];
  },
  systems({ data }) {
  const all = Object.values(data.systems ?? {});
  const sentences = [[all.filter((x) => !x.coming && !x.experimental), SUPPORTED_WORD], [all.filter((x) => x.experimental), EXPERIMENTAL_WORD], [all.filter((x) => x.coming), COMING_WORD]];
  return [sentences.filter(([list]) => list.length > 0).map(([list, word]) => systemSentence(list.map((x) => x.label), word)).join(SPACE)];
  },
  accounts({ tools }) {
    const rows = tools.filter((t) => !t.coming).sort(byLabel).map((t) => {
      const accounts = t.launcher.accounts === ACCOUNT_ONE_VAR ? ONE_ACCOUNT : MANY_ACCOUNTS;
      return row(t.label, inlineCode(t.launcher.command), inlineCode(`${HOME_PREFIX}${t.launcher.folder}`), accounts);
    });
    return [ACCOUNTS_HEADER, TABLE_RULE_4, ...rows];
  },
  skills({ data, skills }) {
    const lines = [];
    for (const group of data.groups) {
      const members = Object.entries(data.skills).filter(([name, e]) => e.group === group && skills.publicSkills.has(name));
      if (members.length === 0) continue;
      const rows = members.map(([name, e]) => row(inlineCode(`${LeadChar.SLASH}${name}`), cell(e.summary), skills.publicSkills.get(name).noAuto ? NO : YES));
      lines.push(`### ${group}`, EMPTY, SKILLS_HEADER, TABLE_RULE, ...rows, EMPTY);
    }
    return lines.slice(0, -1);
  },
  'skill-gaps'({ tools, skills }) {
    const names = [...skills.publicSkills.keys()].sort();
    return tools.filter((t) => !t.coming).sort(byLabel).map((t) => {
      const missing = t.name === CLAUDE ? [] : names.filter((n) => !skills.publicSkills.get(n).tools.includes(t.name));
      const list = missing.length === 0 ? NONE : missing.length === names.length ? ALL : missing.map(inlineCode).join(GAP_SEPARATOR);
      return `- ${t.label}: ${list}`;
    });
  },
  hooks({ data, hooks }) {
    const lines = [];
    for (const kind of KIND_ORDER) {
      const members = Object.entries(data.hooks).filter(([name, h]) => h.kind === kind && hooks.shared.has(name));
      if (members.length === 0) continue;
      const rows = members.map(([name, h]) => row(inlineCode(name), cell(h.summary), h.off ? inlineCode(`${h.off}${OFF_SUFFIX}`) : DASH));
      lines.push(`### ${KIND_TITLES[kind]}`, EMPTY, HOOKS_HEADER, TABLE_RULE, ...rows, EMPTY);
    }
    return lines.slice(0, -1);
  },
  denied({ deny }) {
    const lines = [];
    for (const kind of Object.values(DenyKind)) {
      const patterns = deny.filter((d) => d.tool === kind.tool).map((d) => d.pattern);
      const shown = patterns.map((p) => `- ${inlineCode(kind.tool === DenyKind.BASH.tool ? p : p.replace(SETTINGS_RELATIVE_RE, SETTINGS_PREFIX))}`);
      lines.push(kind.title, EMPTY, ...shown, EMPTY);
    }
    return lines.slice(0, -1);
  },
};

function loadDeny() {
  try {
    const list = JSON.parse(read(join(ROOT, DENY_FILE))).permissions.deny;
    return list.map((entry) => entry.match(DENY_RE)).filter(Boolean).map((m) => m.groups);
  } catch (e) {
    dataProblem(`cannot read ${DENY_FILE}: ${e.message}`);
    return [];
  }
}

// Splits a page into regions per line and finds its generated blocks and one-tool blocks.
function scanPage(text, file, report = pageProblem) {
  const lines = text.split(LINE_SPLIT_RE);
  const regions = [];
  const blocks = [];
  const oneTools = [];
  const oneLines = new Set();
  let fence = null;
  let gen = null;
  let one = null;
  lines.forEach((line, i) => {
    const lineNo = i + 1;
    if (fence) {
      const closes = new RegExp(`^ {0,3}${toRegexSource(fence.ch)}{${fence.n},}\\s*$`).test(line);
      regions.push(closes ? Region.EDGE : Region.CODE);
      if (closes) fence = null;
      return;
    }
    const open = !gen && line.match(FENCE_OPEN_RE);
    if (open) {
      fence = { ch: open[1][0], n: open[1].length };
      regions.push(Region.EDGE);
      return;
    }
    const start = line.match(START_RE);
    if (start) {
      if (gen) report(file, gen.line, `generated block ${gen.name} has no end marker`);
      gen = { name: start[1], line: lineNo, index: i };
      regions.push(Region.GEN);
      return;
    }
    if (END_RE.test(line)) {
      regions.push(Region.GEN);
      if (gen) blocks.push({ name: gen.name, line: gen.line, start: gen.index, end: i });
      else report(file, lineNo, 'end marker with no start marker');
      gen = null;
      return;
    }
    regions.push(gen ? Region.GEN : Region.TEXT);
    if (gen) return;
    const oneStart = line.match(ONE_START_RE);
    if (oneStart) {
      if (one) report(file, one.line, 'one tool block has no end marker');
      one = { name: oneStart[1], line: lineNo };
      oneTools.push(one);
    } else if (ONE_END_RE.test(line)) {
      if (!one) report(file, lineNo, 'end of a one tool block with no start');
      one = null;
    }
    if (one || ONE_END_RE.test(line)) oneLines.add(i);
  });
  if (gen) report(file, gen.line, `generated block ${gen.name} has no end marker`);
  if (one) report(file, one.line, 'one tool block has no end marker');
  return { lines, regions, blocks, oneTools, oneLines };
}

const blank = (page, keep) => page.lines.map((l, i) => (keep(i) ? l : EMPTY)).join(NL);

// Page text with code spans turned into blanks of the same length, and the spans themselves with their lines.
function stripCode(prose) {
  const spans = [];
  const stripped = prose.replace(BACKTICK_RUN_RE, (m, ticks, inner, offset) => {
    spans.push({ text: inner.trim(), line: lineAt(prose, offset) });
    return m.replace(NOT_NEWLINE_RE, SPACE);
  });
  return { spans, stripped };
}

function extractLinks(stripped) {
  const links = [];
  for (const re of [MD_LINK_RE, REF_LINK_RE, HTML_LINK_RE]) {
    for (const m of stripped.matchAll(re)) links.push({ target: m[1], line: lineAt(stripped, m.index) });
  }
  return links;
}

const slugOf = (heading) => heading.replace(HEADING_MARKUP_RE, KEEP_GROUP_ONE).trim().toLowerCase().replace(SLUG_DROP_RE, EMPTY).replace(WHITESPACE_RE, DASH);
const anchorCache = new Map();

function anchorsOf(file) {
  if (anchorCache.has(file)) return anchorCache.get(file);
  const text = read(file);
  const page = scanPage(text, file, () => {});
  const seen = new Map();
  const anchors = new Set();
  page.lines.forEach((line, i) => {
    if (page.regions[i] === Region.CODE || page.regions[i] === Region.EDGE) return;
    const h = line.match(HEADING_RE);
    if (h) {
      const slug = slugOf(h[1]);
      const n = seen.get(slug) ?? 0;
      seen.set(slug, n + 1);
      anchors.add(n === 0 ? slug : `${slug}${DASH}${n}`);
    }
    for (const m of line.matchAll(HTML_ID_RE)) anchors.add(m[1].toLowerCase());
  });
  anchorCache.set(file, anchors);
  return anchors;
}

const decode = (s) => {
  try { return decodeURIComponent(s); } catch { return s; }
};

// Resolves a link of a page to a file; null for a link that is not opened.
function resolveLink(pageFile, root, target) {
  if (SCHEME_RE.test(target)) return null;
  const [pathPart, ...rest] = target.split(HASH);
  const [filePart] = pathPart.split(QUERY);
  const anchor = rest.length > 0 ? decode(rest.join(HASH)) : null;
  const base = filePart.startsWith(LeadChar.SLASH) ? root : dirname(pageFile);
  const file = filePart === EMPTY ? pageFile : resolve(base, decode(filePart));
  // Drafts outside this repo link to the kit as if it sat beside them; the kit is always the one of this repo.
  const inKit = relative(join(root, KIT_FOLDER), file);
  return { file: root === ROOT || inKit.startsWith(PARENT_FOLDER) ? file : join(ROOT, KIT_FOLDER, inKit), anchor };
}

function checkLinks(pageFile, root, label, links) {
  for (const { target, line } of links) {
    const r = resolveLink(pageFile, root, target);
    if (!r) continue;
    if (!existsSync(r.file)) {
      pageProblem(label, line, `link to ${target}: no such file`);
    } else if (r.anchor && r.file.endsWith(MD_EXT) && isFile(r.file) && !anchorsOf(r.file).has(r.anchor.toLowerCase())) {
      pageProblem(label, line, `link to ${target}: no heading makes the anchor #${r.anchor}`);
    }
  }
}

function checkCode(ctx, label, text, line) {
  const { skillNames, launcher, vars } = ctx;
  const command = text.match(COMMAND_RE);
  if (command && !skillNames.has(command.groups.name)) pageProblem(label, line, `command ${command.groups.lead}${command.groups.name} is no public skill and not pending`);
  for (const m of text.matchAll(AGENT_KIT_WORD_RE)) {
    const word = m[1].replace(TRAILING_PUNCT_RE, EMPTY);
    const account = [...launcher.tools.keys()].some((t) => word.startsWith(`${t}${DASH}`) && ACCOUNT_RE.test(word.slice(t.length + 1)));
    const fine = launcher.tools.has(word) || account || word.startsWith(DASH) || CAPITAL_RE.test(word) || ANGLE_RE.test(word) || BRACKET_RE.test(word) || launcher.words.has(word);
    if (!fine) pageProblem(label, line, `${LAUNCHER} ${word}: not a tool, account or subcommand of the launcher`);
  }
  for (const m of text.matchAll(KIT_PATH_RE)) {
    const shown = m[1].replace(PATH_TRAILING_RE, EMPTY);
    if (PATH_SKIP_RE.test(shown)) continue;
    const mapped = shown.replace(KIT_ALIAS_RE, KIT_PREFIX);
    if (!existsSync(join(ROOT, mapped))) pageProblem(label, line, `${shown}: no such file or folder in the kit`);
  }
  for (const v of text.match(AGENT_KIT_VAR_RE) ?? []) {
    if (!vars.has(v)) pageProblem(label, line, `${v}: nothing in the kit, the launcher or the install script reads it`);
  }
}

function walkFiles(dir, accept, out = []) {
  for (const name of readdirSync(dir).sort()) {
    const p = join(dir, name);
    if (SKIP_FOLDERS.has(name)) continue;
    if (isDir(p)) walkFiles(p, accept, out);
    else if (accept(name)) out.push(p);
  }
  return out;
}

function collectVars(docsDir) {
  const vars = new Set();
  const add = (file) => {
    if (isFile(file) && statSync(file).size < MAX_SCAN_BYTES) for (const v of read(file).match(AGENT_KIT_VAR_RE) ?? []) vars.add(v);
  };
  for (const f of walkFiles(join(ROOT, KIT_FOLDER), () => true)) add(f);
  add(join(docsDir, LAUNCHER));
  add(join(docsDir, INSTALL));
  return vars;
}

function checkAnyAgent(label, text) {
  for (const m of text.matchAll(ANY_AGENT_RE)) pageProblem(label, lineAt(text, m.index), `the words "${m[0].replace(WHITESPACES_RE, SPACE)}": name the tools instead`);
}

const labelRegex = (label) => new RegExp([WORD_BOUNDARY, toRegexSource(label), WORD_BOUNDARY].join(EMPTY));

function checkAllOrNone(label, text, ctx) {
  const named = ctx.namedTools.filter((t) => labelRegex(t.label).test(text));
  if (named.length === 0 || named.length === ctx.namedTools.length) return;
  const first = Math.min(...named.map((t) => text.search(labelRegex(t.label))));
  const missing = ctx.namedTools.filter((t) => !named.includes(t)).map((t) => t.label);
  pageProblem(label, lineAt(text, first), `names ${named.map((t) => t.label).join(GAP_SEPARATOR)} but not ${missing.join(GAP_SEPARATOR)}: name all the tools or none`);
}

// A TODO in the text a reader sees: not in code, not in an HTML comment. `stripped` has code spans blanked; comments are blanked here, newlines kept.
function checkTodos(label, stripped) {
  const visible = stripped.replace(HTML_COMMENT_RE, (m) => m.replace(NOT_NEWLINE_RE, SPACE));
  visible.split(LINE_SPLIT_RE).forEach((line, i) => {
    if (TODO_RE.test(line)) pageProblem(label, i + 1, TODO_MESSAGE);
  });
}

function checkPage(file, label, ctx) {
  const page = scanPage(read(file), label);
  const text = page.lines.join(NL);
  const { spans, stripped } = stripCode(blank(page, (i) => page.regions[i] === Region.TEXT));
  for (const b of page.blocks) {
    const make = BLOCKS[b.name];
    if (!Object.hasOwn(BLOCKS, b.name)) pageProblem(label, b.line, `unknown generated block ${b.name}`);
    else if (ctx.blocksReady && page.lines.slice(b.start + 1, b.end).join(NL) !== [EMPTY, ...make(ctx.blockData), EMPTY].join(NL)) {
      pageProblem(label, b.line, `generated block ${b.name} is stale: run bin/${NAME} write${ctx.draft ? SPACE + Flag.DRAFT : EMPTY}`);
    }
  }
  for (const o of page.oneTools) if (!ctx.toolNames.has(o.name)) pageProblem(label, o.line, `one tool block names ${o.name}, which is no tool`);
  checkLinks(file, ctx.docs, label, extractLinks(stripped));
  page.lines.forEach((line, i) => {
    if (page.regions[i] === Region.CODE) checkCode(ctx, label, line.trim(), i + 1);
  });
  for (const s of spans) checkCode(ctx, label, s.text, s.line);
  if (!ctx.draft) checkTodos(label, stripped);
  checkAnyAgent(label, text);
  checkAllOrNone(label, stripCode(blank(page, (i) => page.regions[i] === Region.TEXT && !page.oneLines.has(i))).stripped, ctx);
}

function checkKitDocs() {
  const root = join(ROOT, KIT_DOCS);
  const rootReadme = join(root, README);
  if (!isFile(rootReadme)) return;
  const pages = walkFiles(root, (n) => n.endsWith(MD_EXT) && n !== ADAPTATION);
  const linkSets = new Map();
  for (const file of pages) {
    const label = relative(ROOT, file);
    const page = scanPage(read(file), label);
    const links = extractLinks(stripCode(blank(page, (i) => page.regions[i] === Region.TEXT)).stripped);
    checkLinks(file, ROOT, label, links);
    linkSets.set(file, new Set(links.map((l) => resolveLink(file, ROOT, l.target)).filter(Boolean).map((r) => r.file)));
  }
  const fromRoot = linkSets.get(rootReadme);
  for (const file of pages) {
    if (file === rootReadme || fromRoot.has(file)) continue;
    const folderReadme = join(dirname(file), README);
    const viaFolder = folderReadme !== file && fromRoot.has(folderReadme) && linkSets.get(folderReadme)?.has(file);
    if (!viaFolder) pageProblem(relative(ROOT, file), 1, `not linked from ${KIT_DOCS}/${README} or the ${README} of its folder`);
  }
}

function pageFiles(docsDir) {
  const files = [join(docsDir, README)];
  const folder = join(docsDir, DOCS_FOLDER);
  if (isDir(folder)) files.push(...walkFiles(folder, (n) => n.endsWith(MD_EXT)).filter((f) => !relative(folder, f).startsWith(FEATURES_FOLDER + sep)));
  return files;
}

// A list whose markers were deleted would go stale unseen, so each list must be on some page.
function checkBlocksUsed(files) {
  const used = new Set(files.flatMap((f) => scanPage(read(f), f, () => {}).blocks.map((b) => b.name)));
  for (const name of Object.keys(BLOCKS)) if (!used.has(name)) pageProblem(README, 1, `no page has the generated block ${name}`);
}

function writePage(file, label, ctx) {
  const page = scanPage(read(file), label);
  for (const b of page.blocks) if (!Object.hasOwn(BLOCKS, b.name)) pageProblem(label, b.line, `unknown generated block ${b.name}`);
  for (const o of page.oneTools) if (!ctx.toolNames.has(o.name)) pageProblem(label, o.line, `one tool block names ${o.name}, which is no tool`);
  return page;
}

function main() {
  const opts = parseArgs(process.argv.slice(ARGV_START));
  const docs = opts.docs;
  const data = loadData();
  const skills = loadSkills(opts.draft);
  const hooks = loadHooks();
  const launcher = loadLauncher(join(docs, LAUNCHER));
  const deny = loadDeny();
  if (data) checkData(data, { skills, hooks, launcher });
  const dataOk = problems.length === 0;
  if (data && opts.command === Command.CHECK && !opts.draft) checkRecorded(data);
  const tools = data ? toolList(data, launcher) : [];
  const skillNames = new Set([...skills.publicSkills.keys(), ...Object.keys(data?.pending ?? {}).map((c) => c.replace(LEADING_CHAR_RE, EMPTY))]);
  const toolNames = new Set(tools.map((t) => t.name));
  const ctx = {
    docs, draft: opts.draft, skillNames, launcher, toolNames, vars: collectVars(docs), blocksReady: dataOk,
    namedTools: tools.filter((t) => !t.coming && launcher.tools.has(t.name)),
    blockData: { data, tools, skills, hooks, deny },
  };
  const files = pageFiles(docs);
  if (opts.command === Command.CHECK) {
    for (const f of files) checkPage(f, relative(docs, f), ctx);
    checkBlocksUsed(files);
    checkKitDocs();
  } else {
    const pages = files.map((f) => ({ file: f, label: relative(docs, f), page: writePage(f, relative(docs, f), ctx) }));
    if (problems.length === 0) for (const p of pages) rewrite(p, ctx);
  }
  if (problems.length > 0) process.stderr.write(`${problems.join(NL)}${NL}`);
  process.exit(problems.length > 0 ? Exit.PROBLEM : Exit.OK);
}

function rewrite({ file, page }, ctx) {
  const out = [];
  let at = 0;
  for (const b of page.blocks.sort((x, y) => x.start - y.start)) {
    out.push(...page.lines.slice(at, b.start + 1), EMPTY, ...BLOCKS[b.name](ctx.blockData), EMPTY);
    at = b.end;
  }
  out.push(...page.lines.slice(at));
  const text = out.join(NL);
  if (text !== page.lines.join(NL)) writeFileSync(file, text);
}

main();
