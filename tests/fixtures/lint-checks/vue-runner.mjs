// Runs vue-cases.json through the exported checkTemplate of the copied template check.
//   node vue-runner.mjs CHECK_FILE COMPILER_FROM_DIR CASES_FILE
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { fill } from "./match.mjs";

const ARGS_START = 2;
const PACKAGE_JSON = "package.json";
const COMPILER = "vue/compiler-sfc";
const ENCODING = "utf8";
const NEWLINE = "\n";
const INDENT = "  ";
const WORD_GAP = " ";
const CHECK_ID = "vue-template";
const EXTRA_KIND = "literal";
const EITHER = "|";
const FIRST_LINE = 1;
const FILE_NAME = "Case.vue";
const MOVED_NAME = "elsewhere/Moved.vue";
const PADDING = "<!-- moved -->\n\n\n";
const TEXT_FIELDS = ["check", "kind", "key", "file", "message"];
const KEY_TEMPLATE = '<p v-if="a.kind === Kind.X">Hello</p>';
const KEY_RESPACED = '<p v-if="a.kind   ===   Kind.X">Hello</p>';
const KEY_OTHER = '<p v-if="a.kind === Kind.Y">Goodbye</p>';
const KEY_COUNT = 2;
const LINES_SOURCE = '<script setup>\nconst a = 1;\n</script>\n<template>\n  <div>\n    <p v-if="a &amp;&amp; b" />\n    <p>Hello</p>\n  </div>\n</template>\n';
const LINES = { condition: 6, "raw-text": 7 };
const TEMPLATE_OPEN = "<template>";
const TEMPLATE_CLOSE = "</template>";
const Text = Object.freeze({
  WRONG_KINDS: "{id}: want {want}, got {got}",
  BAD_SHAPE: "{id}: bad finding shape {found}",
  CASE_ERROR: "{id}: {reason}",
  KEY_TOTAL: "key: want {want} findings, got {got}",
  KEY_MOVES: "key: changes when the code moves",
  KEY_SPACING: "key: changes with spacing inside the expression",
  KEY_SHARED: "key: two different findings share a key",
  KEY_FILE: "key: holds the file name",
  KEY_KINDS: "key: two kinds share a key",
  WRONG_LINE: "line: {kind} at {line}, want {want}",
  LINE_TOTAL: "line: want two findings",
  CHECKS_ERROR: "key and line checks: {reason}",
  SUMMARY: "{cases} template cases, {failed} failures",
});

const [checkFile, fromDir, casesFile] = process.argv.slice(ARGS_START);
const compiler = createRequire(join(fromDir, PACKAGE_JSON))(COMPILER);
const { checkTemplate } = await import(pathToFileURL(checkFile).href);
const sfc = (template, script = "") => [script, TEMPLATE_OPEN, template, TEMPLATE_CLOSE, ""].join(NEWLINE).trimStart();
let failed = 0;
const fail = (text) => {
  failed += 1;
  console.log(INDENT + text);
};

function fits(test, findings) {
  const left = findings.map((f) => f.kind);
  for (const want of test.findings) {
    const at = left.findIndex((kind) => want.split(EITHER).includes(kind));
    if (at < 0) return false;
    left.splice(at, 1);
  }
  return left.every((kind) => (test.loose && kind === EXTRA_KIND) || (test.repeat && test.findings.includes(kind)));
}

const cases = JSON.parse(readFileSync(casesFile, ENCODING));
for (const test of cases) {
  try {
    const findings = checkTemplate(sfc(test.template, test.script), FILE_NAME, compiler);
    if (!fits(test, findings)) {
      const got = JSON.stringify(findings.map((f) => [f.kind, f.message].join(WORD_GAP)));
      fail(fill(Text.WRONG_KINDS, { id: test.id, want: JSON.stringify(test.findings), got }));
    }
    for (const found of findings) {
      const bad = TEXT_FIELDS.filter((field) => typeof found[field] !== "string" || !found[field]);
      if (bad.length || !Number.isInteger(found.line) || found.line < FIRST_LINE || found.check !== CHECK_ID || found.file !== FILE_NAME) {
        fail(fill(Text.BAD_SHAPE, { id: test.id, found: JSON.stringify(found) }));
      }
    }
  } catch (error) {
    fail(fill(Text.CASE_ERROR, { id: test.id, reason: error.message.split(NEWLINE)[0] }));
  }
}

try {
  const keys = (template, name) => checkTemplate(template, name, compiler).map((f) => f.key).sort();
  const here = keys(sfc(KEY_TEMPLATE), FILE_NAME);
  const same = JSON.stringify(here);
  if (here.length !== KEY_COUNT) fail(fill(Text.KEY_TOTAL, { want: KEY_COUNT, got: same }));
  if (same !== JSON.stringify(keys(PADDING + sfc(KEY_TEMPLATE), MOVED_NAME))) fail(Text.KEY_MOVES);
  if (same !== JSON.stringify(keys(sfc(KEY_RESPACED), FILE_NAME))) fail(Text.KEY_SPACING);
  if (keys(sfc(KEY_OTHER), FILE_NAME).some((key) => here.includes(key))) fail(Text.KEY_SHARED);
  if (here.some((key) => key.includes(FILE_NAME))) fail(Text.KEY_FILE);
  if (new Set(here).size !== KEY_COUNT) fail(Text.KEY_KINDS);
  for (const found of checkTemplate(LINES_SOURCE, FILE_NAME, compiler)) {
    if (found.line !== LINES[found.kind]) fail(fill(Text.WRONG_LINE, { kind: found.kind, line: found.line, want: LINES[found.kind] }));
  }
  if (checkTemplate(LINES_SOURCE, FILE_NAME, compiler).length !== KEY_COUNT) fail(Text.LINE_TOTAL);
} catch (error) {
  fail(fill(Text.CHECKS_ERROR, { reason: error.message.split(NEWLINE)[0] }));
}
console.log(fill(Text.SUMMARY, { cases: cases.length, failed }));
process.exitCode = failed || !cases.length ? 1 : 0;
