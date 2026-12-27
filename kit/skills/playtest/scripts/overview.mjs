#!/usr/bin/env node
// First step of the overview: turns one change into <out>/overview-<n>.json and draws the page from it. No model involved.
//
//   node overview.mjs <pull request number> [--repo owner/name]
//   node overview.mjs --git A...B          three dots compare B with the merge base, two dots with A
//   node overview.mjs --diff-file PATH [--branch NAME]
//   more: --number N, --title TEXT, --body-file PATH (not with a pull request), --spec PATH, --handoff DIR, --out DIR, --config PATH
//
// Exit: 0 written, 1 for anything else. Without an error nothing is left half done: the JSON is written before the page.

import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Severity, NEWLINE, UserError, readOptions, run, runCommand } from "./lib.mjs";
import { buildReport, countReading } from "./build.mjs";
import { readDoor } from "./door.mjs";

const OPTIONS = Object.freeze(["repo", "git", "diff-file", "title", "body-file", "branch", "number", "spec", "handoff", "out", "config"]);
const DIFF_FILE = "diff-file";
const USAGE = "usage: overview.mjs <pull request number> | --git A...B | --diff-file PATH  [--repo, --title, --body-file, --branch, --number, --spec, --handoff, --out, --config]";
const DEFAULT_OUT = ".pr-review";
const RENDER = fileURLToPath(new URL("render.mjs", import.meta.url));
const PLACE_MARK = ":";
const RESULT = "overview-<n>.json";
const NUMBER = "<n>";
const JSON_INDENT = 1;

runCommand(() => {
  const options = readOptions(OPTIONS);
  const [pullRequest] = options._;
  if (!pullRequest && options.git === undefined && options[DIFF_FILE] === undefined) throw new UserError(USAGE);
  if (options.config && !existsSync(options.config)) console.error(`warn: ${options.config} does not exist, so the defaults apply`);
  const door = options.handoff === undefined ? {} : { door: readDoor(options.handoff) };
  const report = { ...buildReport(pullRequest, options), ...door };

  const out = options.out ?? DEFAULT_OUT;
  const json = join(out, RESULT.replace(NUMBER, () => report.pr.number));
  mkdirSync(out, { recursive: true });
  writeFileSync(json, JSON.stringify(report, null, JSON_INDENT) + NEWLINE);
  console.log(json);
  process.stdout.write(run(process.execPath, [RENDER, json]));

  const { noiseLines, noiseFiles } = countReading(report);
  const high = report.items.filter((item) => item.severity === Severity.HIGH);
  console.log(`noise: ${noiseLines} lines in ${noiseFiles} files, collapsed`);
  console.log(`intent: ${report.intent.status} (${report.intent.sources.map((source) => source.type).join(", ") || "no source"}); ${report.files.length} files, `
    + `${noiseFiles} noise, ${report.items.length} facts, ${high.length} high`);
  for (const item of report.items) {
    if (item.severity !== Severity.LOW) console.log(`${item.severity}: ${[item.file, item.line ?? []].flat().join(PLACE_MARK)} ${item.text}`);
  }
});
