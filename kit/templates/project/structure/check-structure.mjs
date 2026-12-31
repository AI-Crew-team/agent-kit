#!/usr/bin/env node
// check-structure: one folder structure for every project and every part of a monorepo. It reads file names, modes and
// contents from git's index, and settings and baseline from the work tree. Rules and profiles: kit/docs/structure.md.
// Usage: node check-structure.mjs [DIR] [--config FILE] [--baseline FILE] [--base REF] [--update-baseline] [--list]
// Exit: 0 nothing new; 1 findings; 2 the check could not run.
import { analyse } from "./lib/analyse.mjs";
import * as baseline from "./lib/baseline.mjs";
import { openRepository } from "./lib/git.mjs";
import { history } from "./lib/history.mjs";
import { loadProfiles } from "./lib/profiles.mjs";
import { Exit, printReport } from "./lib/report.mjs";
import { Broken, loadSettings, parseArgs } from "./lib/settings.mjs";
import { PROGRAM_PREFIX } from "./lib/shared/names.mjs";
import { fill } from "./lib/shared/text.mjs";

const FIRST_ARGUMENT = 2;
const Message = Object.freeze({
  NO_HISTORY: "--update-baseline cannot compare with the history: {reason} Give the base with --base REF.",
  NOT_CHANGED: "{prefix} the baseline was not changed, because it may not record growth.\n",
  WROTE: "note: wrote {file}: {violations} violations, {exceptions} exceptions.\n",
  NOT_RUN: "{prefix} could not run: {text}\n",
});

function main() {
  const options = parseArgs(process.argv.slice(FIRST_ARGUMENT));
  const repository = openRepository(options.directory);
  const settings = loadSettings(options, repository.directory);
  const profiles = loadProfiles();
  const current = analyse(repository.index(), settings, profiles);
  const stored = baseline.load(options.baseline ?? settings.baselineFile);
  const past = history(repository, options, settings, profiles, current, stored);
  if (options.update) return update(current, stored, past);
  const state = baseline.compare(stored, current);
  return printReport({ current, state, past, list: options.list });
}

function update(current, stored, past) {
  if (past.unavailable && stored.exists) {
    throw new Broken(fill(Message.NO_HISTORY, { reason: past.unavailable }));
  }
  if (past.findings.length) {
    printReport({ current, state: { findings: [], baselined: new Set() }, past, list: false });
    process.stderr.write(fill(Message.NOT_CHANGED, { prefix: PROGRAM_PREFIX }));
    return Exit.FINDINGS;
  }
  const next = baseline.write(stored, current);
  const state = baseline.compare(next, current);
  const code = printReport({ current, state, past, list: false });
  const counts = { file: next.file, violations: next.violations.length, exceptions: next.exceptions.length };
  process.stdout.write(fill(Message.WROTE, counts));
  return code;
}

try {
  process.exitCode = main();
} catch (error) {
  const text = error instanceof Broken ? error.message : (error.stack ?? String(error));
  process.stderr.write(fill(Message.NOT_RUN, { prefix: PROGRAM_PREFIX, text }));
  process.exitCode = Exit.BROKEN;
}
