// kit/bin/checks/check-skill.mjs, including the kit's rules:
// and the agnostic rule for shared skills.
import { test } from "node:test";
import { spawnSync } from "node:child_process";
import assert from "node:assert/strict";
import { chmodSync, readdirSync, writeFileSync, mkdtempSync, mkdirSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { checkSkill, parseFrontmatter, firstSentence } from "../../kit/bin/checks/check-skill.mjs";

const FIXTURES_ROOT = "../fixtures/check-skill";
const FIXTURES_DIR = `${FIXTURES_ROOT}/`;
const KIT_SKILLS_DIR = "../../kit/skills";
const SKILL_FILE = "SKILL.md";
const HIDDEN_PREFIX = ".";
const TMP_PREFIX = "check-skill-";
const TMP_HOST_PREFIX = "check-skill-host-";
const BRAIN_DIR = "brain";
const BRAIN_LINT_DIR = "brain/lint";
const PROJECT_NAMES_FILE = "brain/lint/project-names.txt";
const DENYLIST_FILE = "denylist";
const NO_LISTS = "none";
const TYPED_ONLY = "typed-only";
const HOSTS = ["GitHub", "GitLab", "Bitbucket"];
const Fixture = Object.freeze({
  SHARED_NAMED: "shared-named",
  PRIVATE_NAMED: "private-named",
  SHARED_CLEAN: "shared-clean",
  SHARED_HOSTS: "shared-hosts",
  HOST_LINK: "host-link",
  HOST_WORD: "host-word",
});
const Msg = Object.freeze({
  BAD_NAME: /name "Tide Tables": use lowercase/,
  FOLDER_DIFFERS: /differs from the folder name/,
  PLACEHOLDER: /placeholder left: .*TODO/,
  MISSING_LINK: /links to references\/harbours\.md, which does not exist/,
  NO_USE_WHEN: /no "Use when/,
  TOO_VAGUE: /too vague/,
  FILLER_KEEP_IN_MIND: /filler "keep in mind"/,
  FILLER_BE_CAREFUL: /filler "be careful"/,
  NO_GOTCHAS: /no Gotchas section/,
  NOT_EXECUTABLE: /scripts\/fetch\.sh is run directly but is not executable/,
  SPEC_LIMIT: /Agent Skills spec allows 1024/,
  CAP: /Claude Code cuts it at 1536/,
  LINEAR: /names the tracker "Linear"/,
  SHORTCUT: /names the tracker "Shortcut"/,
  TRACKER: /SKILL\.md:\d+: names the tracker "Trello"/,
  OWNER_PROJECT: /SKILL\.md:\d+: names the owner project "Plumbus"/,
  DENYLIST_WORD: /SKILL\.md:\d+: names a word from the name denylist/,
  ZORBLAX: /Zorblax/,
  TRELLO: /Trello/,
  OWNER_LISTS: /Plumbus|denylist/,
  GITHUB: /"GitHub"/,
});
const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const fx = (name) => here(FIXTURES_DIR + name);
const has = (list, re) => list.some((m) => re.test(m));

// Owner names: a made-up project list in a fake brain, and a made-up name denylist.
const tmp = mkdtempSync(join(tmpdir(), TMP_PREFIX));
mkdirSync(join(tmp, BRAIN_LINT_DIR), { recursive: true });
writeFileSync(join(tmp, PROJECT_NAMES_FILE), "# projects\nPlumbus\n");
writeFileSync(join(tmp, DENYLIST_FILE), "# names\nZorblax\n");
const names = { brainDir: join(tmp, BRAIN_DIR), denylist: join(tmp, DENYLIST_FILE) };

test("a typed-only skill needs no \"Use when\": its description is for people", () => {
  const dir = join(tmp, TYPED_ONLY);
  mkdirSync(dir, { recursive: true });
  const text = (extra) => `---\nname: typed-only\ndescription: "Rotate the API keys for the billing service, one at a time, then check each service still answers."\n${extra}---\n\n# Rotate\n\n1. Rotate. Done when it answers.\n\n## Gotchas\n\n- None yet.\n`;
  writeFileSync(join(dir, SKILL_FILE), text("disable-model-invocation: true\n"));
  assert.ok(!has(checkSkill(dir, names).warns, Msg.NO_USE_WHEN));
  writeFileSync(join(dir, SKILL_FILE), text(""));
  assert.ok(has(checkSkill(dir, names).warns, Msg.NO_USE_WHEN));
});

test("a shared skill fails on a tracker, an owner project and a denylisted name", () => {
  const { fails } = checkSkill(fx(Fixture.SHARED_NAMED), names);
  assert.ok(has(fails, Msg.TRACKER));
  assert.ok(has(fails, Msg.OWNER_PROJECT));
  assert.ok(has(fails, Msg.DENYLIST_WORD));
  assert.ok(!has(fails, Msg.ZORBLAX), "a denylisted word is never printed");
});

test("the agnostic rule skips skills that are not shared, and passes clean shared ones", () => {
  assert.deepEqual(checkSkill(fx(Fixture.PRIVATE_NAMED), names).fails, []);
  assert.deepEqual(checkSkill(fx(Fixture.SHARED_CLEAN), names).fails, []);
});

test("no owner lists: trackers are still checked", () => {
  const { fails } = checkSkill(fx(Fixture.SHARED_NAMED), { brainDir: join(tmp, NO_LISTS), denylist: join(tmp, NO_LISTS) });
  assert.ok(has(fails, Msg.TRELLO));
  assert.ok(!has(fails, Msg.OWNER_LISTS));
});

test("a shared skill fails on GitHub, GitLab and Bitbucket, each reported with its line", () => {
  const { fails } = checkSkill(fx(Fixture.SHARED_HOSTS), names);
  for (const host of HOSTS) {
    assert.ok(has(fails, new RegExp(`SKILL\\.md:\\d+: names .*"${host}"`)), `${host}: ${fails.join(" | ")}`);
  }
});

test("a host name is a whole word: github.com in a link still fails, GitHubby does not", () => {
  const dir = mkdtempSync(join(tmpdir(), TMP_HOST_PREFIX));
  const write = (name, body) => {
    const d = join(dir, name);
    mkdirSync(d, { recursive: true });
    writeFileSync(join(d, SKILL_FILE), `---\nname: ${name}\ndescription: Do the thing. Use when the owner says do the thing.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n# T\n\n${body}\n\nDone when it is done.\n\n## Gotchas\n\n- None yet.\n`);
    return d;
  };
  assert.ok(has(checkSkill(write(Fixture.HOST_LINK, "See https://github.com/o/r for the change request."), names).fails, Msg.GITHUB));
  assert.deepEqual(checkSkill(write(Fixture.HOST_WORD, "A githubby word is not the host."), names).fails, []);
});

test("every kit skill passes (no FAIL)", () => {
  for (const name of readdirSync(here(KIT_SKILLS_DIR)).filter((n) => !n.startsWith(HIDDEN_PREFIX))) {
    const { fails } = checkSkill(here(join(KIT_SKILLS_DIR, name)), names);
    assert.deepEqual(fails, [], name);
  }
});

// Project names come from $BRAIN_DIR/lint/project-names.txt only; BRAIN_PRIVATE_DIR (the retired private layer) is ignored.
const PRIVATE_DIR = "not-a-layer";
const PRIVATE_NAMES_FILE = "not-a-layer/lint/project-names.txt";
const BRAIN_ONLY_NAME = "Plumbus";
const PRIVATE_ONLY_NAME = "Gizmoton";
const LAYER_SKILL_DIR = "layer-skill";
const LINT_DIR = "lint";
const OUTPUT_ENCODING = "utf8";
const NO_DIR = join(tmp, "no-such-layer");
const layerSkill = join(tmp, LAYER_SKILL_DIR);
mkdirSync(layerSkill, { recursive: true });
writeFileSync(join(layerSkill, SKILL_FILE), `---\nname: layer-skill\ndescription: Do the thing. Use when the owner says do the thing.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n# T\n\n1. Ask about ${BRAIN_ONLY_NAME}.\n2. Ask about ${PRIVATE_ONLY_NAME}.\n\nDone when it is done.\n\n## Gotchas\n\n- None yet.\n`);
mkdirSync(join(tmp, PRIVATE_DIR, LINT_DIR), { recursive: true });
writeFileSync(join(tmp, PRIVATE_NAMES_FILE), `# private projects\n${PRIVATE_ONLY_NAME}\n`);
const CLI = here("../../kit/bin/checks/check-skill.mjs");
const runCli = (env) => {
  const r = spawnSync(process.execPath, [CLI, layerSkill], {
    env: { PATH: process.env.PATH, AGENT_KIT_DENYLIST: join(tmp, DENYLIST_FILE), ...env },
    encoding: OUTPUT_ENCODING,
  });
  return r.stdout + r.stderr;
};
const ownerNamed = (out, name) => new RegExp(`names the owner project "${name}"`).test(out);

test("project names come from the brain's lint/project-names.txt", () => {
  const out = runCli({ BRAIN_DIR: join(tmp, BRAIN_DIR) });
  assert.ok(ownerNamed(out, BRAIN_ONLY_NAME), out);
  assert.ok(!ownerNamed(out, PRIVATE_ONLY_NAME), out);
});

test("BRAIN_PRIVATE_DIR is ignored: its names file does not count", () => {
  const out = runCli({ BRAIN_DIR: join(tmp, BRAIN_DIR), BRAIN_PRIVATE_DIR: join(tmp, PRIVATE_DIR) });
  assert.ok(ownerNamed(out, BRAIN_ONLY_NAME), out);
  assert.ok(!ownerNamed(out, PRIVATE_ONLY_NAME), out);
});

test("BRAIN_PRIVATE_DIR alone gives no names", () => {
  const out = runCli({ BRAIN_DIR: NO_DIR, BRAIN_PRIVATE_DIR: join(tmp, PRIVATE_DIR) });
  assert.ok(!ownerNamed(out, PRIVATE_ONLY_NAME), out);
  assert.ok(!ownerNamed(out, BRAIN_ONLY_NAME), out);
});

test("a missing BRAIN_PRIVATE_DIR folder changes nothing", () => {
  const out = runCli({ BRAIN_DIR: join(tmp, BRAIN_DIR), BRAIN_PRIVATE_DIR: NO_DIR });
  assert.ok(ownerNamed(out, BRAIN_ONLY_NAME), out);
  assert.ok(!ownerNamed(out, PRIVATE_ONLY_NAME), out);
});

// --- made-up skills: one per defect the linter once missed -------------------------------------------------------------------
const MADE_DIR = "made";
const MADE_NAME = "made-skill";
const NOTES_FILE = "notes.md";
const NOWHERE = "nowhere.md";
const SCRIPT = "scripts/a.sh";
const SCRIPT_BODY = "Run `scripts/a.sh.bak`.";
const LINE_FEED = "\n";
const CRLF = "\r\n";
const HELP_FLAG = "--help";
const UNKNOWN_FLAG = "--nope";
const LONG_BODY_LINES = 150;
const WHEN_LENGTH = 1500;
const FILL = "x";
const LINKED_CLI = "../../kit/skills/write-great-skill/scripts/check-skill.mjs";
const DESCRIPTION = "Rotate the API keys for the billing service, one at a time. Use when a key leaks or expires.";
const BODY = "1. Rotate. Done when it answers.\n\n## Gotchas\n\n- None yet.\n";
const TRACKER_BODY = `Open the Trello board.\n${BODY}`;
const ExitCode = Object.freeze({ OK: 0, FAILED: 1, USAGE: 2 });
const Text = Object.freeze({
  CANNOT_READ: /^cannot read notes\.md: ENOENT/,
  FAIL_LINE: /^FAIL cannot read notes\.md/m,
  STACK: /\n\s+at /,
  STOPPED: /^the check stopped early/,
  PLACEHOLDER_LINE: /^SKILL\.md:\d+: placeholder left: TODO now$/,
  PRIVATE_WORD: /zorblax/i,
  NOT_EXECUTABLE: /not executable/,
  USAGE: /usage/,
  OK: /^OK \(0 WARN\)$/m,
  LISTING: /description plus when_to_use has \d+ characters: Claude Code cuts it at 1536/,
  SHARE_PLACE: /share stands outside metadata/,
  LONG_BODY: /over 150/,
});
const COMMENTED_VALUES = Object.freeze({ a: "one # two", b: "it's", c: "plain", d: "a#b", e: "last" });
let made = 0;
const makeSkill = ({ name = MADE_NAME, head = `description: ${DESCRIPTION}`, body = BODY, files = {} } = {}) => {
  made += 1;
  const dir = join(tmp, MADE_DIR, String(made), MADE_NAME);
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, SKILL_FILE), `---\nname: ${name}\n${head}\n---\n${body}`);
  for (const [file, text] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, file)), { recursive: true });
    writeFileSync(join(dir, file), text);
  }
  return dir;
};
const failsOf = (skill) => checkSkill(makeSkill(skill), names).fails;
const warnsOf = (skill) => checkSkill(makeSkill(skill), names).warns;
const command = (cli, ...args) => spawnSync(process.execPath, [cli, ...args], { env: { PATH: process.env.PATH, HOME: tmp }, encoding: OUTPUT_ENCODING });

test("a comment after a quoted value ends the value, and the next keys are still read", () => {
  const text = "---\na: \"one # two\" # note\nb: 'it''s' # note\nc: plain # note\nd: a#b\ne: last\n---\n";
  assert.deepEqual({ ...parseFrontmatter(text).fm }, COMMENTED_VALUES);
  assert.ok(has(failsOf({ head: `description: "${DESCRIPTION}" # note\nmetadata:\n  share: yes`, body: TRACKER_BODY }), Msg.TRACKER));
});

const KIT_ADDRESS = "https://github.com/AI-Crew-team/agent-kit";
const HOST_EXAMPLE = "A pull request (GitHub) or a merge request (GitLab).";
const HOST_CHOICE_SKILL = "scaffold";
test("a shared skill may name a code host only where a person needs it", () => {
  const head = SHARED_HEAD;
  const clean = { address: `Clone ${KIT_ADDRESS} or [read it](${KIT_ADDRESS}/blob/main/README.md).`, example: HOST_EXAMPLE };
  for (const [label, body] of Object.entries(clean)) assert.deepEqual(failsOf({ head, body }), [], label);
  const flagged = {
    "another repository": `Clone ${KIT_ADDRESS}-other.`,
    "the word beside the address": `On GitHub: ${KIT_ADDRESS}`,
    "a second example line": HOST_EXAMPLE + LINE_FEED + HOST_EXAMPLE,
  };
  for (const [label, body] of Object.entries(flagged)) assert.ok(has(failsOf({ head, body }), Msg.GITHUB), label);
  assert.ok(!has(failsOf({ name: HOST_CHOICE_SKILL, head, body: "Choose GitHub or GitLab." }), Msg.GITHUB), "scaffold asks which host");
});

test("quoted values over several lines, literal blocks and CRLF are read", () => {
  const text = "---\na: \"one\n  two\"\nb: |\n  x\n   y\nc: the end\n---\n";
  const expected = { a: "one two", b: "x\n y", c: "the end" };
  assert.deepEqual({ ...parseFrontmatter(text).fm }, expected);
  assert.deepEqual({ ...parseFrontmatter(text.replaceAll(LINE_FEED, CRLF)).fm }, expected);
  assert.equal(parseFrontmatter("---\na: b\n"), null, "an unclosed block is no frontmatter");
});

test("share: yes counts however it is written", () => {
  const forms = [
    "metadata:\n  share: yes",
    "metadata:\n  share: \"yes\"",
    "metadata:\n  share: 'yes' # note",
    "metadata: {origin: own, share: yes}",
    "metadata: { \"share\": \"yes\" }",
  ];
  for (const form of forms) {
    assert.ok(has(failsOf({ head: `description: ${DESCRIPTION}\n${form}`, body: TRACKER_BODY }), Msg.TRACKER), form);
  }
});

test("share: yes counts only as a key of metadata itself", () => {
  const forms = [
    "metadata:\n  share: \"no\"",
    "metadata:\n  note: \"share: yes\"",
    "metadata:\n  deep:\n    share: yes",
    "metadata: {deep: {share: yes}}",
    "metadata: {note: \"a, share: yes\"}",
  ];
  for (const form of forms) {
    assert.deepEqual(failsOf({ head: `description: ${DESCRIPTION}\n${form}`, body: TRACKER_BODY }), [], form);
  }
  assert.ok(has(warnsOf({ head: `description: ${DESCRIPTION}\nshare: yes` }), Text.SHARE_PLACE));
});

test("a file that cannot be read is a FAIL line, not a crash, and the other checks still run", () => {
  const dir = makeSkill({ body: `TODO now\n${BODY}` });
  symlinkSync(NOWHERE, join(dir, NOTES_FILE));
  const { fails } = checkSkill(dir, names);
  assert.ok(has(fails, Text.CANNOT_READ), fails.join(" | "));
  assert.ok(has(fails, Text.PLACEHOLDER_LINE), fails.join(" | "));
  const run = command(CLI, dir);
  assert.equal(run.status, ExitCode.FAILED);
  assert.match(run.stdout, Text.FAIL_LINE);
  assert.doesNotMatch(run.stdout + run.stderr, Text.STACK);
});

test("a name list that cannot be read is a FAIL", () => {
  assert.ok(has(checkSkill(makeSkill(), { denylist: tmp }).fails, Text.STOPPED));
});

test("a denylisted word is masked in every finding and fact", () => {
  const dir = makeSkill({ head: "description: Ask Zorblax about keys.", body: "TODO ask zorblax\n[x](references/Zorblax.md)\n" });
  const result = checkSkill(dir, names);
  assert.ok(has(result.fails, Msg.PLACEHOLDER));
  assert.doesNotMatch(JSON.stringify(result), Text.PRIVATE_WORD);
});

test("fenced code, inline code and quotes hide a placeholder; line numbers stay right", () => {
  const body = "  ````md\n  ```\n  TODO inside\n  ````\nWrite `TODO` or \"TBD\".\nTODO now\n[a](references/gone.md)\n```\n[b](references/sample.md)\n```\n";
  assert.deepEqual(failsOf({ body }), [
    "SKILL.md:10: placeholder left: TODO now",
    "SKILL.md:11: links to references/gone.md, which does not exist",
  ]);
});

test("links: definitions and titles are read; URLs, home paths, project paths and templates are not", () => {
  const files = { "references/a b.md": "", "references/deep/one.md": "[up](../two.md) [root](references/two.md)", "references/two.md": "" };
  const good = "[a](https://x.test/a.md) [b](~/a.md) [c](src/app.ts) [d](<references/a b.md>) [e](references/a%20b.md#part) [f](references/<name>.md) [g](#part) `examples/`\n";
  assert.deepEqual(failsOf({ body: good + BODY, files }), []);
  assert.deepEqual(failsOf({ body: `[a](./gone.md "title")\n[b]: references/lost.md\n${BODY}` }), [
    "SKILL.md:5: links to ./gone.md, which does not exist",
    "SKILL.md:6: links to references/lost.md, which does not exist",
  ]);
});

test("when_to_use counts toward the 1536 characters of the listing", () => {
  assert.ok(has(failsOf({ head: `description: ${DESCRIPTION}\nwhen_to_use: ${FILL.repeat(WHEN_LENGTH)}` }), Text.LISTING));
});

test("the last newline is not a body line", () => {
  const bodyLines = BODY.split(LINE_FEED).length - 1;
  const body = BODY + LINE_FEED.repeat(LONG_BODY_LINES - bodyLines);
  assert.ok(!has(warnsOf({ body }), Text.LONG_BODY));
  assert.ok(has(warnsOf({ body: body + LINE_FEED }), Text.LONG_BODY));
});

test("a script name is matched whole", () => {
  assert.ok(!has(warnsOf({ body: SCRIPT_BODY, files: { [SCRIPT]: "" } }), Text.NOT_EXECUTABLE));
});

test("the command: help, wrong arguments, no folder, and a run through the skill's link", () => {
  const help = command(CLI, HELP_FLAG);
  assert.equal(help.status, ExitCode.OK);
  assert.match(help.stdout, Text.USAGE);
  const dir = makeSkill();
  for (const args of [[], [dir, dir], [UNKNOWN_FLAG]]) {
    const run = command(CLI, ...args);
    assert.equal(run.status, ExitCode.USAGE);
    assert.match(run.stderr, Text.USAGE);
  }
  assert.equal(command(CLI, join(tmp, NO_LISTS)).status, ExitCode.FAILED);
  const linked = command(here(LINKED_CLI), dir + sep);
  assert.equal(linked.status, ExitCode.OK, linked.stdout + linked.stderr);
  assert.match(linked.stdout, Text.OK);
});

// --- the everyday rules, on a skill about tide tables -------------------------------------------------------------------------
const Tide = Object.freeze({
  OTHER_NAME: "tides",
  FETCH: "scripts/fetch.sh",
  FETCH_BODY: "#!/usr/bin/env bash\n",
  STATIONS: "references/stations.md",
  STATIONS_BODY: "Codes come from `lib/stations.rb:40`, see [the parser](lib/stations.rb:40).\n",
  FIRST: "Load next month's tide tables (CSV or PDF) into the harbour site.",
  REST: "Use when the harbour asks for new tides.",
  BODY: "1. Run `scripts/fetch.sh Leith`. Done when it prints 60 rows or more.\n2. An unknown code: look in [stations](references/stations.md).\n\n## Gotchas\n\n- Summer time shifts every row by an hour.\n",
});
const RUNNABLE = 0o755;
const NOT_RUNNABLE = 0o644;
const SPEC_MAX = 1024;
const LISTING_MAX = 1536;
const PADDING = "z";
const FOLD_MARKS = Object.freeze([">", ">-", ""]);
const SHARED_HEAD = `description: ${DESCRIPTION}\nmetadata:\n  share: yes`;
const tideFiles = { [Tide.FETCH]: Tide.FETCH_BODY, [Tide.STATIONS]: Tide.STATIONS_BODY };
const tideHead = `description: ${Tide.FIRST} ${Tide.REST}`;
const describe = (length) => `description: ${Tide.REST.padEnd(length, PADDING)}`;

test("a complete skill gets no finding, and a file:line reference to the project is no link", () => {
  const dir = makeSkill({ head: tideHead, body: Tide.BODY, files: tideFiles });
  chmodSync(join(dir, Tide.FETCH), RUNNABLE);
  const { fails, warns, facts } = checkSkill(dir, names);
  assert.deepEqual({ fails, warns }, { fails: [], warns: [] });
  assert.equal(facts.firstSentence, Tide.FIRST);
  chmodSync(join(dir, Tide.FETCH), NOT_RUNNABLE);
  assert.ok(has(checkSkill(dir, names).warns, Msg.NOT_EXECUTABLE));
});

test("each fault gives its own finding", () => {
  const cases = [
    [failsOf, { name: "Tide Tables" }, Msg.BAD_NAME],
    [failsOf, { name: Tide.OTHER_NAME }, Msg.FOLDER_DIFFERS],
    [failsOf, { body: `Ask the harbour TODO.\n${BODY}` }, Msg.PLACEHOLDER],
    [failsOf, { body: `See [the list](references/harbours.md).\n${BODY}` }, Msg.MISSING_LINK],
    [warnsOf, { head: `description: ${Tide.FIRST}` }, Msg.NO_USE_WHEN],
    [warnsOf, { head: "description: Tides." }, Msg.TOO_VAGUE],
    [warnsOf, { body: `Keep in mind the moon.\n${BODY}` }, Msg.FILLER_KEEP_IN_MIND],
    [warnsOf, { body: `Be careful near rocks.\n${BODY}` }, Msg.FILLER_BE_CAREFUL],
    [warnsOf, { body: "1. Load them. Done when they show.\n" }, Msg.NO_GOTCHAS],
  ];
  const clean = makeSkill();
  for (const [findings, skill, wanted] of cases) {
    assert.ok(has(findings(skill), wanted), `${wanted}: ${findings(skill).join(" | ")}`);
    const { fails, warns } = checkSkill(clean, names);
    assert.ok(!has([...fails, ...warns], wanted), `${wanted} on a clean skill`);
  }
});

test("a description block is joined into one line, folded or indented", () => {
  for (const mark of FOLD_MARKS) {
    const { fm } = parseFrontmatter(`---\nname: tides\ndescription: ${mark}\n  High water\n  at noon.\n---\n`);
    assert.equal(fm.description.trim(), "High water at noon.", mark);
  }
  assert.equal(parseFrontmatter("# Tides\n"), null);
});

test("a dot inside a file name does not end the first sentence", () => {
  assert.equal(firstSentence("Reads tides.csv and v1.2 files. Then it stops."), "Reads tides.csv and v1.2 files.");
});

test("description length: the spec's limit warns, the Claude Code limit fails, and the limits themselves are allowed", () => {
  assert.ok(!has(warnsOf({ head: describe(SPEC_MAX) }), Msg.SPEC_LIMIT));
  assert.ok(has(warnsOf({ head: describe(SPEC_MAX + 1) }), Msg.SPEC_LIMIT));
  assert.deepEqual(failsOf({ head: describe(LISTING_MAX) }), []);
  assert.ok(has(failsOf({ head: describe(LISTING_MAX + 1) }), Msg.CAP));
});

test("Linear and Shortcut are trackers only with a capital", () => {
  const shared = (line) => failsOf({ head: SHARED_HEAD, body: line + LINE_FEED + BODY });
  assert.deepEqual(shared("Fit a linear trend; a shortcut is fine."), []);
  const named = shared("Move it in Linear or Shortcut.");
  assert.ok(has(named, Msg.LINEAR) && has(named, Msg.SHORTCUT), named.join(" | "));
});
