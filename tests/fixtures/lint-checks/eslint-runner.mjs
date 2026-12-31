// Runs literal-cases.json through ESLint with the copied plugin.
//   node eslint-runner.mjs ESLINT_PACKAGE_DIR PLUGIN_FILE CASES_FILE
import { readFileSync, realpathSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { fill, mismatch } from "./match.mjs";

const ARGS_START = 2;
const PACKAGE_JSON = "package.json";
const PLUGIN = "house";
const RULE_ID = "house/no-literal-values";
const ERROR = "error";
const ECMA_VERSION = "latest";
const SOURCE_TYPE = "module";
const DEFAULT_EXT = "js";
const TS_EXT = "ts";
const VUE_EXT = "vue";
const SCRIPT_BLOCK = /(<script[^\n]*>)([\s\S]*?)<\/script>/;
const NOT_NEWLINE = /[^\n]/g;
const SPACE = " ";
const ESPREE = "espree";
const ENCODING = "utf8";
const ANY_FILE = "**/*.";
const CASE_NAME = "case.";
const NEWLINE = "\n";
const CASE_ERROR = "  {id}: {reason}";
const SUMMARY = "{ran} ESLint cases, {failed} failed";

const [eslintDir, pluginFile, casesFile] = process.argv.slice(ARGS_START);
const { Linter } = createRequire(join(eslintDir, PACKAGE_JSON))(eslintDir);
const plugin = (await import(pathToFileURL(pluginFile).href)).default;
const linter = new Linter();
// Stands in for a Vue parser: the script of the component where it stands, the rest blank. It reads no TypeScript.
const blank = (text) => text.replace(NOT_NEWLINE, SPACE);
const espree = createRequire(join(realpathSync(eslintDir), PACKAGE_JSON))(ESPREE);
const vueParser = {
  parse(text, options) {
    const [whole, tag, script] = text.match(SCRIPT_BLOCK);
    const start = text.indexOf(whole);
    const from = start + tag.length;
    return espree.parse(blank(text.slice(0, from)) + script + blank(text.slice(from + script.length)), options);
  },
};
let failed = 0;
let ran = 0;
for (const test of JSON.parse(readFileSync(casesFile, ENCODING))) {
  const ext = test.ext ?? DEFAULT_EXT;
  if (ext === TS_EXT || test.typed) continue;
  ran += 1;
  const rule = test.options ? [ERROR, test.options] : ERROR;
  const config = {
    files: [ANY_FILE + ext],
    plugins: { [PLUGIN]: plugin },
    languageOptions: { ecmaVersion: ECMA_VERSION, sourceType: SOURCE_TYPE, parserOptions: { ecmaFeatures: { jsx: true } } },
    rules: { [RULE_ID]: rule },
  };
  if (ext === VUE_EXT) config.languageOptions.parser = vueParser;
  let line;
  try {
    const messages = linter.verify(test.code, [config], { filename: CASE_NAME + ext }).map((m) => m.message);
    line = mismatch(test.id, test.findings, messages);
  } catch (error) {
    line = fill(CASE_ERROR, { id: test.id, reason: error.message.split(NEWLINE)[0] });
  }
  if (line) {
    failed += 1;
    console.log(line);
  }
}
console.log(fill(SUMMARY, { ran, failed }));
process.exitCode = failed || !ran ? 1 : 0;
