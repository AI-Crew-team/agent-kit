#!/usr/bin/env node
// Second step of the overview: checks the notes a model wrote against the diff and the author's words, and adds them to the report.
//
//   node annotate.mjs <overview-<n>.json> <notes.json>
//
// Every problem is printed and then nothing is written. Warnings start with "warn:" and never stop the run.
// A second run replaces the earlier notes. Exit: 0 written, 1 usage, a problem or another kind of report.

import { renameSync, writeFileSync } from "node:fs";
import { Intent, NEWLINE, Origin, REPORT_KIND, Severity, UserError, readJson, readOptions, runCommand } from "./lib.mjs";
import { pairTests } from "./classify.mjs";
import { readingOrder } from "./facts.mjs";
import { checkNotes } from "./notes.mjs";

const USAGE = "usage: annotate.mjs <overview-<n>.json> <notes.json>";
const JSON_INDENT = 1;
const UNFINISHED = ".tmp";
const ItemKind = Object.freeze({ MODEL: "look-here", MAP: "unexplained" });

const NO_WORDS = "The author gave no reason for this change. Ask why this file is part of it.";
const NOT_COVERED = "Nothing the author wrote explains this file. Ask why it is part of the change.";

// One pointer per unexplained file. A test stays silent when its source already has one.
function unexplainedItems(report, unexplained) {
  const pairs = pairTests(report.files), missing = new Set(unexplained);
  return report.files.filter(({ path }) => missing.has(path) && !missing.has(pairs.get(path))).map(({ path, areas }) => ({
    source: Origin.MAP, kind: ItemKind.MAP, severity: areas.length ? Severity.HIGH : Severity.MEDIUM, file: path, line: null,
    text: report.intent.status === Intent.UNKNOWN ? NO_WORDS : NOT_COVERED,
  }));
}

runCommand(() => {
  const [reportPath, notesPath] = readOptions([])._;
  if (!reportPath || !notesPath) throw new UserError(USAGE);
  const report = readJson(reportPath, "the report");
  if (report?.kind !== REPORT_KIND) throw new UserError(`${reportPath} is not an overview report (kind ${JSON.stringify(report?.kind)})`);
  const { problems, warnings, fields } = checkNotes(readJson(notesPath, "the notes"), report);
  for (const line of [...warnings, ...problems]) console.error(line);
  if (problems.length) throw new UserError(`${problems.length} to fix in ${notesPath}; the report is unchanged`);

  const { pointers, ...kept } = fields;
  const items = [
    ...report.items.filter((item) => item.source === Origin.FACT),
    ...pointers.map((pointer) => ({ source: Origin.MODEL, kind: ItemKind.MODEL, ...pointer })),
    ...unexplainedItems(report, fields.unexplained),
  ];
  const done = { ...report, ...kept, items, order: readingOrder(report.files, items, report.config.readingOrder) };
  writeFileSync(reportPath + UNFINISHED, JSON.stringify(done, null, JSON_INDENT) + NEWLINE);
  renameSync(reportPath + UNFINISHED, reportPath);
  console.log(`annotated ${reportPath}`);
});
