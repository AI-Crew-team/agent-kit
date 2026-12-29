// Runs vue-cases.json through the exported checkTemplate of the copied template check.
//   node vue-runner.mjs CHECK_FILE COMPILER_FROM_DIR CASES_FILE
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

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

const [checkFile, fromDir, casesFile] = process.argv.slice(ARGS_START);
const compiler = createRequire(join(fromDir, PACKAGE_JSON))(COMPILER);
const { checkTemplate } = await import(pathToFileURL(checkFile).href);
const sfc = (template) => `<template>\n${template}\n</template>\n`;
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
    const findings = checkTemplate(sfc(test.template), FILE_NAME, compiler);
    if (!fits(test, findings)) {
      fail(`${test.id}: want ${JSON.stringify(test.findings)}, got ${JSON.stringify(findings.map((f) => [f.kind, f.message].join(WORD_GAP)))}`);
    }
    for (const found of findings) {
      const bad = TEXT_FIELDS.filter((field) => typeof found[field] !== "string" || !found[field]);
      if (bad.length || !Number.isInteger(found.line) || found.line < FIRST_LINE || found.check !== CHECK_ID || found.file !== FILE_NAME) {
        fail(`${test.id}: bad finding shape ${JSON.stringify(found)}`);
      }
    }
  } catch (error) {
    fail(`${test.id}: ${error.message.split(NEWLINE)[0]}`);
  }
}

try {
  const keys = (template, name) => checkTemplate(template, name, compiler).map((f) => f.key).sort();
  const here = keys(sfc(KEY_TEMPLATE), FILE_NAME);
  const same = JSON.stringify(here);
  if (here.length !== KEY_COUNT) fail(`key: want ${KEY_COUNT} findings, got ${same}`);
  if (same !== JSON.stringify(keys(PADDING + sfc(KEY_TEMPLATE), MOVED_NAME))) fail("key: changes when the code moves");
  if (same !== JSON.stringify(keys(sfc(KEY_RESPACED), FILE_NAME))) fail("key: changes with spacing inside the expression");
  if (keys(sfc(KEY_OTHER), FILE_NAME).some((key) => here.includes(key))) fail("key: two different findings share a key");
  if (here.some((key) => key.includes(FILE_NAME))) fail("key: holds the file name");
  if (new Set(here).size !== KEY_COUNT) fail("key: two kinds share a key");
  for (const found of checkTemplate(LINES_SOURCE, FILE_NAME, compiler)) {
    if (found.line !== LINES[found.kind]) fail(`line: ${found.kind} at ${found.line}, want ${LINES[found.kind]}`);
  }
  if (checkTemplate(LINES_SOURCE, FILE_NAME, compiler).length !== KEY_COUNT) fail("line: want two findings");
} catch (error) {
  fail(`key and line checks: ${error.message.split(NEWLINE)[0]}`);
}
console.log(`${cases.length} template cases, ${failed} failures`);
process.exitCode = failed || !cases.length ? 1 : 0;
