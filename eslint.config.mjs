// Lint for this repo only (bin/lint-literals).
import noLiteralValues from "./bin/lint/no-literal-values.mjs";

const IGNORED = ["**/vendor/**", "kit/evals/*/fixture/**", "**/node_modules/**", "tests/fixtures/check-skill/**", "tests/fixtures/overview/greet.*"];
const JS_FILES = ["**/*.js", "**/*.mjs", "**/*.cjs"];
const ECMA_VERSION = "latest";
const SOURCE_TYPE = "module";
const PLUGIN = "owner";
const RULE = "no-literal-values";
const ERROR = "error";
const RULE_ID = `${PLUGIN}/${RULE}`;

export default [
  { ignores: IGNORED },
  {
    files: JS_FILES,
    languageOptions: { ecmaVersion: ECMA_VERSION, sourceType: SOURCE_TYPE },
    plugins: { [PLUGIN]: { rules: { [RULE]: noLiteralValues } } },
    rules: { [RULE_ID]: ERROR },
  },
];
