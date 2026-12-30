// Runs literal-cases.json through oxlint with the copied plugin, one run for each set of rule options.
//   node oxlint-runner.mjs OXLINT_BIN PLUGIN_FILE CASES_FILE WORK_DIR
import { spawnSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { fill, mismatch } from "./match.mjs";

const ARGS_START = 2;
const RULE_ID = "house/no-literal-values";
const RULE_CODE = "house(no-literal-values)";
const ERROR = "error";
const OFF = "off";
const DEFAULT_EXT = "js";
const ENCODING = "utf8";
const EXT_JOIN = ".";
const CONFIG_FLAG = "-c";
const CONFIG_NAME = ".oxlintrc.json";
const GROUP_PREFIX = "group-";
const FORMAT_ARGS = ["-f", "json"];
const NO_REPORT = "  oxlint gave no report: {stdout}{stderr}";
const OTHER_ORIGIN = "not the rule: {message}";
const SUMMARY = "{ran} oxlint cases, {failed} failed";

const [oxlint, pluginFile, casesFile, workDir] = process.argv.slice(ARGS_START);
const cases = JSON.parse(readFileSync(casesFile, ENCODING));
const groups = new Map();
for (const test of cases) {
  const key = JSON.stringify(test.options ?? null);
  groups.set(key, [...(groups.get(key) ?? []), test]);
}
let failed = 0;
let index = 0;
for (const [key, members] of groups) {
  const dir = join(workDir, GROUP_PREFIX + index);
  index += 1;
  mkdirSync(dir, { recursive: true });
  const options = JSON.parse(key);
  const config = {
    plugins: [],
    categories: { correctness: OFF },
    jsPlugins: [pluginFile],
    rules: { [RULE_ID]: options ? [ERROR, options] : ERROR },
  };
  writeFileSync(join(dir, CONFIG_NAME), JSON.stringify(config));
  const names = members.map((test) => [test.id, test.ext ?? DEFAULT_EXT].join(EXT_JOIN));
  members.forEach((test, at) => writeFileSync(join(dir, names[at]), test.code));
  const run = spawnSync(oxlint, [CONFIG_FLAG, CONFIG_NAME, ...FORMAT_ARGS, ...names], { cwd: dir, encoding: ENCODING });
  let diagnostics;
  try {
    ({ diagnostics } = JSON.parse(run.stdout));
  } catch {
    console.log(fill(NO_REPORT, run));
    failed += members.length;
    continue;
  }
  members.forEach((test, at) => {
    const mine = diagnostics.filter((d) => basename(d.filename) === names[at]);
    // A diagnostic of another origin (a parse error, a plugin that did not load) never counts as a finding.
    const messages = mine.map((d) => (d.code === RULE_CODE ? d.message : fill(OTHER_ORIGIN, d)));
    const line = mismatch(test.id, test.findings, messages);
    if (line) {
      failed += 1;
      console.log(line);
    }
  });
}
console.log(fill(SUMMARY, { ran: cases.length, failed }));
process.exitCode = failed || !cases.length ? 1 : 0;
