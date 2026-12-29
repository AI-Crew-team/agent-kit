#!/usr/bin/env bash
# kit/project-checks/comment-limit.sh: a project with an ESLint config at its root must set a rule whose id ends in
# `comment-limit` to error. Exit codes as kit/project-checks/README.md: 0 done, 1 missing, 2 does not apply (no ESLint config at
# the root). The search is text only (a config that builds its rules in code is not seen); the script's header says so.
# Folders and configs are made up. Also: the runner `kit/bin/checks/project-checks` reports `FAIL comment-limit`
# (doctor --project is covered in tests/doctor/live.test.sh) and the CHANGELOG convention (a changelog line the check quotes,
# one `By hand:` line that names the check).
source "$(dirname "$0")/../lib/lib.sh"
readonly CHECKSUM_BITS=256
readonly EXIT_NOT_APPLICABLE=2
readonly RULE_LEVEL_NUMERIC=2
readonly MIN_MESSAGE_LINES=4
readonly WANT_FIND_ENTRIES=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
chk="$src/kit/project-checks/comment-limit.sh"
[ -f "$chk" ] || { echo "  kit/project-checks/comment-limit.sh is missing"; fails=$((fails+1)); }

p="$tmp/p"
fresh() { rm -rf "$p"; mkdir -p "$p"; }
cfg() { printf '%s\n' "$2" >"$p/$1"; }      # cfg FILE TEXT: a config file at the project root
run() { out="$(bash "$chk" "$p" 2>/dev/null)"; rc=$?; }
flat() {   # flat LABEL EXPECTED_EXIT RULE_TEXT: an eslint.config.js whose rules block holds RULE_TEXT
  fresh; cfg eslint.config.js "export default [
  { rules: {
    'no-console': 'error',
    $3
  } },
]"
  run; check "$1" "$2" "$rc"
}

# --- exit 2: no ESLint config at the root, so the step does not apply ------------------------------------------------------------
fresh; run; check "an empty folder" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; cfg package.json '{"name": "x"}'; run; check "a package.json and no ESLint config" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; cfg biome.json '{}'; cfg .oxlintrc.json '{}'; run; check "a Biome or oxlint project" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; mkdir -p "$p/sub"; printf "export default [{ rules: { 'local/comment-limit': 'error' } }]\n" >"$p/sub/eslint.config.js"
run; check "a config in a sub-folder only" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; cfg eslint.config.jsx "export default []"; run; check "a file that only starts like a config name" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; cfg .eslintrc.toml ""; run; check "an .eslintrc.toml is not a config the check knows" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; cfg eslint.config.mjs "export default []"; mkdir -p "$p/kit/project-checks"; : >"$p/kit/project-checks/comment-limit.sh"; run; check "the kit's own repo" "$EXIT_NOT_APPLICABLE" "$rc"

# --- every config file name the brief lists counts as an ESLint config (a rule-less one is a missing step, not a skip) ----------------
for name in eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts eslint.config.mts .eslintrc.js .eslintrc.cjs .eslintrc.json .eslintrc.yaml .eslintrc.yml .eslintrc; do
  fresh; cfg "$name" "no comment rule in here"; run; check "$name with no comment rule" 1 "$rc"
done

# --- exit 0: the rule is set to error, in each form the brief lists -------------------------------------------------------------
flat "string error, single quotes"         0 "'local/comment-limit': 'error',"
flat "string error, last entry no comma"   0 "'local/comment-limit': 'error'"
flat "double quotes"                       0 "\"local/comment-limit\": \"error\","
flat "numeric $RULE_LEVEL_NUMERIC"                         0 "'local/comment-limit': $RULE_LEVEL_NUMERIC,"
flat "array on one line"                   0 "'local/comment-limit': ['error'],"
flat "array with options on one line"      0 "'local/comment-limit': ['error', { max: 1 }],"
flat "array across lines"                  0 "'local/comment-limit': ['error',
      { max: 1 },
    ],"
flat "double-quoted array"                 0 "\"local/comment-limit\": [\"error\", { max: 1 }],"
flat "another plugin name"                 0 "'acme/comment-limit': 'error',"
flat "no plugin name"                      0 "'comment-limit': 'error',"
flat "set to error among warn and off"     0 "'local/other': 'warn', 'local/comment-limit': 'error', 'no-debugger': 'off',"
fresh; cfg eslint.config.mjs "export default [{ rules: { 'local/comment-limit': 'error' } }]"; run; check "eslint.config.mjs" 0 "$rc"
fresh; cfg eslint.config.cjs "module.exports = [{ rules: { 'local/comment-limit': 'error' } }]"; run; check "eslint.config.cjs" 0 "$rc"
fresh; cfg eslint.config.ts "export default [{ rules: { 'local/comment-limit': 'error' } }]"; run; check "eslint.config.ts" 0 "$rc"
fresh; cfg eslint.config.mts "export default [{ rules: { 'local/comment-limit': 'error' } }]"; run; check "eslint.config.mts" 0 "$rc"
fresh; cfg .eslintrc.js "module.exports = { rules: { 'local/comment-limit': 'error' } }"; run; check ".eslintrc.js (legacy)" 0 "$rc"
fresh; cfg .eslintrc.cjs "module.exports = { rules: { 'local/comment-limit': 'error' } }"; run; check ".eslintrc.cjs (legacy)" 0 "$rc"
fresh; cfg .eslintrc.json '{ "rules": { "local/comment-limit": "error" } }'; run; check ".eslintrc.json (legacy)" 0 "$rc"
fresh; cfg .eslintrc '{ "rules": { "local/comment-limit": "error" } }'; run; check ".eslintrc (legacy, JSON)" 0 "$rc"

# --- exit 1: the rule is not set to error --------------------------------------------------------------------------------------
flat "set to warn"                         1 "'local/comment-limit': 'warn',"
flat "set to off"                          1 "'local/comment-limit': 'off',"
flat "numeric 1 is warn"                   1 "'local/comment-limit': 1,"
flat "numeric 0 is off"                    1 "'local/comment-limit': 0,"
flat "array with warn"                     1 "'local/comment-limit': ['warn', { max: 1 }],"
flat "array with off"                      1 "'local/comment-limit': ['off'],"
flat "double-quoted warn"                  1 "\"local/comment-limit\": \"warn\","
flat "absent"                              1 ""
flat "an id that only starts like it"      1 "'local/comment-limits': 'error',"
flat "an id that ends in something else"   1 "'local/comment-limit-ban': 'error',"
fresh; cfg eslint.config.js "import commentLimit from './eslint-rules/comment-limit.js'
export default [
  { plugins: { local: { rules: { 'comment-limit': commentLimit } } } },
]"
run; check "the rule is registered but never set" 1 "$rc"
fresh; cfg eslint.config.js "export default [
  { rules: { 'local/comment-limit': 'warn' } },
  { files: ['**/*.ts'], rules: { 'no-console': 'error' } },
]"
run; check "warn, with error set on another rule elsewhere" 1 "$rc"

# --- exit 1: a rule line that is commented out does not count ----------------------------------------------------------------
flat "only rule line commented out with //"       1 "// 'local/comment-limit': 'error',"
flat "indented // comment holding the rule"       1 "    // 'local/comment-limit': ['error', { max: 1 }],"
flat "only rule line inside a /* */ block"        1 "/* 'local/comment-limit': 'error', */"
flat "rule inside a multi-line /* */ block"       1 "/*
    'local/comment-limit': 'error',
    */"
flat "commented-out error, then a live warn"      1 "// 'local/comment-limit': 'error',
    'local/comment-limit': 'warn',"
flat "commented-out warn, then a live error"      0 "// 'local/comment-limit': 'warn',
    'local/comment-limit': 'error',"
fresh; cfg .eslintrc.json '{ "rules": { "no-debugger": "error" } }'; run; check "a .eslintrc.json with no comment rule" 1 "$rc"

# --- YAML configs: an unquoted key counts, a `#` comment does not ---------------------------------------------------------------
for name in .eslintrc.yml .eslintrc.yaml; do
  fresh; cfg "$name" "rules:
  no-debugger: error
  local/comment-limit: error"
  run; check "$name with an unquoted key set to error" 0 "$rc"
  fresh; cfg "$name" "rules:
  no-debugger: error
  local/comment-limit: warn"
  run; check "$name with an unquoted key set to warn" 1 "$rc"
  fresh; cfg "$name" "rules:
  no-debugger: error
  # local/comment-limit: error"
  run; check "$name with the rule only in a # comment" 1 "$rc"
  fresh; cfg "$name" "rules:
  no-debugger: error
  # 'local/comment-limit': error"
  run; check "$name with a quoted key only in a # comment" 1 "$rc"
  fresh; cfg "$name" "rules:
  'local/comment-limit': error"
  run; check "$name with a quoted key set to error" 0 "$rc"
done

# --- the message: line 1 names the problem, the lines after give the steps -----------------------------------------------------
flat "message case: absent" 1 "'no-debugger': 'error',"
first="$(head -n 1 <<<"$out")"
contains "line 1 names the rule" "comment-limit" "$first"
contains "line 1 says error" "error" "$first"
grep -qi "eslint" <<<"$first" || { echo "  line 1 names the ESLint config: line 1 lacks 'eslint' (the config's file name or the word): $first"; fails=$((fails+1)); }
[ "$(grep -c . <<<"$out")" -ge "$MIN_MESSAGE_LINES" ] || { echo "  the fix has fewer than three lines after line 1"; fails=$((fails+1)); }
contains "the fix names the template file" "templates/project/lint/eslint/comment-limit.js" "$out"
contains "the fix names the template README" "templates/project/lint/eslint/README.md" "$out"
contains "the fix names the rule id" "local/comment-limit" "$out"

flat "message case: warn" 1 "'local/comment-limit': 'warn',"
first="$(head -n 1 <<<"$out")"
contains "line 1 for warn names the rule" "comment-limit" "$first"
contains "line 1 for warn says warn" "warn" "$first"
contains "the fix for warn names the template" "templates/project/lint/eslint/comment-limit.js" "$out"

flat "message case: off" 1 "'local/comment-limit': 'off',"
first="$(head -n 1 <<<"$out")"
contains "line 1 for off names the rule" "comment-limit" "$first"
contains "line 1 for off says off" "off" "$first"

# --- the check reads and never writes; script shape ---------------------------------------------------------------------------
flat "read-only case" 1 "'no-debugger': 'error',"
before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"; run
[ "$before" = "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)" ] || { echo "  the check changed a file"; fails=$((fails+1)); }
[ "$(find "$p" | wc -l | tr -d ' ')" = "$WANT_FIND_ENTRIES" ] || { echo "  the check wrote a file or folder"; fails=$((fails+1)); }
[ "$(sed -n 1p "$chk")" = '#!/usr/bin/env bash' ] || { echo "  line 1 of comment-limit.sh is not '#!/usr/bin/env bash'"; fails=$((fails+1)); }
line2="$(sed -n 2p "$chk")"
case "$line2" in "# changelog: "?*) ;; *) echo "  line 2 of comment-limit.sh is not a '# changelog: <first words>' comment: '$line2'"; fails=$((fails+1)) ;; esac
header="$(awk 'NR > 1 && /^#/ { print; next } NR > 1 { exit }' "$chk")"
contains "the header documents the text search as a limit" "text search" "$(tr 'A-Z' 'a-z' <<<"$header")"
contains "the header says a config built in code is not seen" "code" "$header"

# --- the runner: kit/bin/checks/project-checks sees the failure and the pass ---------------------------------------------------------
runner="$src/kit/bin/checks/project-checks"
fresh; cfg eslint.config.js "export default [{ rules: { 'no-debugger': 'error' } }]"
rout="$("$runner" "$p" 2>&1)"; rrc=$?
check "project-checks on a project with no comment rule" 1 "$rrc"
contains "project-checks prints FAIL comment-limit" "FAIL comment-limit" "$rout"
fresh; cfg eslint.config.js "export default [{ rules: { 'local/comment-limit': 'error' } }]"
rout="$("$runner" "$p" --all 2>&1)"; rrc=$?
check "project-checks on a project that sets the rule" 0 "$rrc"
contains "project-checks prints ok comment-limit" "ok   comment-limit" "$rout"
fresh
rout="$("$runner" "$p" --all 2>&1)"
contains "project-checks prints skip comment-limit without an ESLint config" "skip comment-limit" "$rout"

exit "$fails"
