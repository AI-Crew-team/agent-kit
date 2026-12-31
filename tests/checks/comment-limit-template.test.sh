#!/usr/bin/env bash
# kit/templates/project/lint/eslint/: the comment-limit rule a project copies and a README; the rule's RuleTester test
# lies in tests/fixtures/, as a copied folder holds no test file. The existing lint/ README points at the folder. Text checks on the files, then (when node is on PATH) the rule file is loaded
# and used. The part that lints code with the rule needs the ESLint that mise.toml pins; without it the suite is
# incomplete. The rule file must hold no home path.
source "$(dirname "$0")/../lib/lib.sh"
readonly SEARCH_DEPTH=7
d="$src/kit/templates/project/lint/eslint"
rule="$d/comment-limit.js"; rtest="$src/tests/fixtures/comment-limit/comment-limit.test.js"; readme="$d/README.md"
for f in "$rule" "$rtest" "$readme"; do
  [ -f "$f" ] || { echo "  ${f#"$src"/} does not exist"; fails=$((fails+1)); }
done
has() {   # has LABEL FILE ERE: the file matches the extended regex, case-insensitive
  [ -f "$2" ] || { echo "  $1: ${2#"$src"/} does not exist"; fails=$((fails+1)); return 0; }
  grep -Eiq -- "$3" "$2" || { echo "  $1: ${2#"$src"/} has no match for /$3/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt LABEL FILE ERE
  [ -f "$2" ] || { echo "  $1: ${2#"$src"/} does not exist"; fails=$((fails+1)); return 0; }
  ! grep -Eiq -- "$3" "$2" || { echo "  $1: ${2#"$src"/} matches /$3/"; fails=$((fails+1)); }
}

# --- the rule file ------------------------------------------------------------------------------------------------------------
has "rule exports a default rule object" "$rule" 'export default'
has "rule has a create function" "$rule" 'create[[:space:]]*\('
has "rule names the forbidden message id" "$rule" "FORBIDDEN = 'forbidden'"
has "rule reports with the forbidden message id" "$rule" "messageId: FORBIDDEN"
has "rule allows license headers" "$rule" 'license'
has "rule allows prettier-ignore" "$rule" 'prettier-ignore'
has "rule bans suppression comments" "$rule" 'eslint-disable'
for f in "$rule" "$rtest" "$readme"; do
  hasnt "no home path" "$f" '/Users/|/home/[a-z]|~/'
done

# --- the test file ---------------------------------------------------------------------------------------------------------
has "test uses RuleTester from eslint" "$rtest" "import[^;]*RuleTester[^;]*from 'eslint'"
has "test imports the template's rule" "$rtest" "from '[./]*/kit/templates/project/lint/eslint/comment-limit[.]js'"
has "test names the rule" "$rtest" "RULE_NAME = 'comment-limit'"
has "test runs the rule" "$rtest" "[.]run\\(RULE_NAME"
has "test has valid cases" "$rtest" 'valid:'
has "test has invalid cases" "$rtest" 'invalid:'

# --- the README ---------------------------------------------------------------------------------------------------------------
has "README gives the rule id" "$readme" 'local/comment-limit'
hasnt "README points at no test file that is not there" "$readme" 'comment-limit[.]test[.]js'
hasnt "the project check points at no test file that is not there" "$src/kit/project-checks/comment-limit.sh" 'comment-limit[.]test[.]js'
[ ! -e "$d/comment-limit.test.js" ] || { echo "  the template folder still holds the test file"; fails=$((fails+1)); }
has "README names the rule file" "$readme" 'comment-limit[.]js'
has "README mentions oxlint" "$readme" 'oxlint'
oxl="$(grep -i oxlint "$readme" 2>/dev/null || true)"
grep -Eiq '(wait|later|not yet|until|no oxlint)' <<<"$oxl" || { echo "  README says the oxlint version waits: no oxlint line says it waits"; fails=$((fails+1)); }
has "README says it is a flat config" "$readme" 'flat|eslint[.]config[.][cm]?[jt]s'
has "README says the rule is a local plugin rule" "$readme" 'plugins?'
has "README says what is allowed: licence" "$readme" 'licen[sc]e'
has "README says what is allowed: prettier-ignore" "$readme" 'prettier-ignore'
has "README says what is forbidden" "$readme" 'forbid|ban|not allowed|delete'
has "README says to set it to error" "$readme" "error"

# --- the existing lint/ README points at the new folder -----------------------------------------------------------------------
has "lint/README.md points at eslint/" "$src/kit/templates/project/lint/README.md" 'eslint/'
has "lint/README.md names the rule there" "$src/kit/templates/project/lint/README.md" 'comment-limit'

# --- the rule file runs (needs node) ---------------------------------------------------------------------------------------------
if [ -f "$rule" ] && command -v node >/dev/null 2>&1; then
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  cp "$rule" "$tmp/rule.mjs"   # a copy named .mjs: the folder has no package.json that says "type": "module"
  out="$(node --input-type=module -e "
    import rule from 'file://$tmp/rule.mjs'
    const ok = typeof rule === 'object' && typeof rule.create === 'function' && rule.meta && rule.meta.messages && typeof rule.meta.messages.forbidden === 'string'
    console.log(ok ? 'rule-shape-ok' : 'rule-shape-bad')
  " 2>&1)"
  contains "the rule file loads as an ESLint rule with a forbidden message" "rule-shape-ok" "$out"

  cat >"$tmp/lint.cjs" <<'NODE_EOF'
const { pathToFileURL } = require('node:url')
let Linter
try { ({ Linter } = require(process.argv[3])) } catch { console.log('eslint-missing'); process.exit(0) }
import(pathToFileURL(process.argv[2]).href).then(({ default: rule }) => {
  const linter = new Linter()
  const run = (code) => linter.verify(code, [{ plugins: { local: { rules: { 'comment-limit': rule } } }, rules: { 'local/comment-limit': 'error' } }])
  const bad = ['// set the value\nconst a = 1', '/* banner */\nconst a = 1', 'const a = 1 // trailing', '// eslint-disable-next-line no-console\nconst a = 1']
  const good = ['const a = 1', '/* @license MIT */\nconst a = 1', '// prettier-ignore\nconst a = [1,   2]', '// see https://example.com/spec\nconst a = 1']
  const wrong = []
  for (const c of bad) if (run(c).filter((m) => m.ruleId === 'local/comment-limit').length !== 1) wrong.push('should report: ' + JSON.stringify(c))
  for (const c of good) if (run(c).length !== 0) wrong.push('should allow: ' + JSON.stringify(c))
  console.log(wrong.length ? 'lint-bad ' + wrong.join(' | ') : 'lint-ok')
})
NODE_EOF
  eslint_root="$(mise -C "$src" where npm:eslint 2>/dev/null)" || eslint_root=""
  api=""; [ -z "$eslint_root" ] || api="$(find -L "$eslint_root" -maxdepth "$SEARCH_DEPTH" -type f -path "*/node_modules/eslint/lib/api.js" 2>/dev/null | head -n 1)"
  out="$(node "$tmp/lint.cjs" "$tmp/rule.mjs" "${api:-eslint}" 2>&1)"
  case "$out" in
    eslint-missing) incomplete "the ESLint that mise.toml pins is not here, so the rule did not run on sample code; run mise install" ;;
    lint-ok) ;;
    *) echo "  the rule on sample code: $out"; fails=$((fails+1)) ;;
  esac
else
  command -v node >/dev/null 2>&1 || incomplete "node is not on PATH, so the rule file was not loaded or run"
fi

end_suite "$fails"
