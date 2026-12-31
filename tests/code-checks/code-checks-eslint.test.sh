#!/usr/bin/env bash
# code-checks.mjs literals on JavaScript with a real ESLint: the runner finds the linter and supplies the rule itself, the
# project's config is not edited, nothing is left behind, and a linter that fails or says nothing never passes.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly THREE=3 FIVE=5 FOUR=4 TWO=2
readonly MAGIC=42 CRASH_STATUS=2
readonly MANY_FILES=20 MANY_PER_FILE=600 MANY=12000 MANY_LIMIT_SECONDS=60
eslint_root="$(PATH="$HOST_PATH" mise -C "$src" where npm:eslint)" || { echo "  eslint is not available (mise install)"; exit 1; }
eslint_bin="$eslint_root/node_modules/.bin/eslint"
[ -x "$eslint_bin" ] || { echo "  no eslint at $eslint_bin"; exit 1; }
plain_path="$PATH"
PATH="$(dirname "$eslint_bin"):$PATH"

# project NAME: a repository with a flat config that has a rule and an ignored folder of its own
project() {
  new_repo "$1"
  put package.json '{"type":"module"}'
  put eslint.config.mjs 'const IGNORED = ["generated/**"];' 'const RULES = { "no-unused-vars": "error" };' \
    'export default [{ ignores: IGNORED }, { rules: RULES }];'
}
listing() { (cd "$R" && find . -path ./.git -prune -o -print | LC_ALL=C sort; git status --porcelain --ignored); }
# snapshot, then untouched LABEL: nothing was added, removed or edited, and no temporary file is left
snapshot() { before="$(listing)"; cp "$R/eslint.config.mjs" "$tmp/config"; }
untouched() {
  is "$1: the repository is as before" "$before" "$(listing)"
  is "$1: no temporary files" "" "$(ls -A "$tmp/tmpdir")"
  cmp -s "$tmp/config" "$R/eslint.config.mjs" || fail "$1: the project's config changed"
}

project basic
put a.js 'export const f = (send) => send("open");' 'const unused = 0;' \
  "export const g = (send) => send($MAGIC); // eslint-disable-line" '/* eslint-disable */' 'export const h = (send) => send("hush");'
put generated/x.js 'export const f = (send) => send("generated");'
put types.d.ts 'declare const a: "b";'
put lib.min.js 'x("minified");'
put build.mjs 'export const f = (t) => [t("menu title"), "Sample data reset"];'
stage
snapshot
run
exits "findings" "$EXIT_FINDINGS"
finds "a string" "a.js:1"
finds "an eslint-disable comment does not hide it" "a.js:$THREE"
finds "nor a block disable" "a.js:$FIVE"
finds "text in an .mjs file" "build.mjs:1"
total "only this rule's findings, and the project's ignores hold" "$FOUR"
untouched "a run"
run --update-baseline
exits "adoption" "$EXIT_CLEAN"
is "the key is the value as written" "a.js:1" "$(entries '"open"')"
run; clean "baselined"
git -C "$R" mv a.js renamed.js
run; clean "a renamed file"
printf 'export const i = (send) => send("open");\n' >>"$R/build.mjs"
run
finds "one more of a baselined value" "build.mjs:$TWO"
no_path "not where nothing grew" renamed.js

project options
put a.js 'export const f = (tr) => [tr("menu title"), "Sample data reset"];'
settings '{"code_checks":{"literals":{"text":false,"keyFunctions":["tr"]}}}'
stage
run; clean "text and keyFunctions reach the rule"

# discovery: the nearest ancestor with a config, its node_modules/.bin before PATH
new_repo nearest
put package.json '{"type":"module"}'
put web/eslint.config.mjs 'const IGNORED = ["skipped/**"];' 'export default [{ ignores: IGNORED }];'
put web/src/a.js 'export const f = (send) => send("open");'
put web/skipped/a.js 'export const f = (send) => send("skipped");'
put tools/eslint.config.mjs 'export default [];'
put tools/b.mjs 'export const f = (send) => send("tool");'
put web/node_modules/.bin/eslint '#!/bin/sh' "echo local >>\"$tmp/used\"" "exec \"$eslint_bin\" \"\$@\""
chmod +x "$R/web/node_modules/.bin/eslint"
put .gitignore 'node_modules/'
stage
: >"$tmp/used"
run
finds "a file below a config" "web/src/a.js:1"
finds "a second project folder" "tools/b.mjs:1"
total "each folder's own config" "$TWO"
[ -s "$tmp/used" ] || fail "node_modules/.bin/eslint of the folder was not used"

# the settings name the command
project override
put a.js 'export const f = (send) => send("open");'
mkdir -p "$tmp/override"
printf '#!/bin/sh\necho override >>"%s"\nexec "%s" "$@"\n' "$tmp/used-override" "$eslint_bin" >"$tmp/override/eslint"
chmod +x "$tmp/override/eslint"
settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$tmp/override/eslint\"]}}}"
stage
PATH="$plain_path" run
finds "the command from the settings" "a.js:1"
[ -s "$tmp/used-override" ] || fail "settings linter: it was not run"

# more findings than a default process buffer holds
project many
for ((f = 1; f <= MANY_FILES; f++)); do
  {
    echo 'export const f = (send) => {'
    for ((i = 1; i <= MANY_PER_FILE; i++)); do echo "  send(\"value-$f-$i\");"; done
    echo '};'
  } >"$R/f$f.js"
done
stage
began=$SECONDS
run --update-baseline
exits "$MANY findings: adoption" "$EXIT_CLEAN"
is "$MANY findings: all written" "$MANY" "$(grep -c '"rule"' "$R/$LITERALS_BASELINE")"
run; clean "$MANY findings: baselined"
rm -f "${R:?}/${LITERALS_BASELINE:?}"
run
exits "$MANY findings: reported" "$EXIT_FINDINGS"
total "$MANY findings: every one printed, also through a pipe" "$MANY"
[ $((SECONDS - began)) -le "$MANY_LIMIT_SECONDS" ] || fail "$MANY findings took $((SECONDS - began))s"

# --- cannot run: never a pass ---------------------------------------------------------------------------------------------
# cannot LABEL [TEXT]: a plain run and an adoption both exit 2 and write nothing
cannot() {
  run; broken "$1" "${2:-}"
  run --update-baseline; broken "$1, update" "${2:-}"
  [ ! -e "$R/$LITERALS_BASELINE" ] || fail "$1: wrote a baseline"
}

project none
put a.js 'export const f = () => 0;'
stage
PATH="$plain_path" cannot "no linter anywhere" eslint

# no config above the file: the linter on PATH still lints it (code-checks-stray.test.sh holds the rest)
new_repo noconfig
put a.js 'export const f = (send) => send("open");'
stage
run; finds "no linter config, a linter on PATH" "a.js:1"

project syntax
put a.js 'export const = ;'
stage
snapshot
cannot "a file that does not parse" a.js
untouched "a parse error"

project config-error
put eslint.config.mjs 'throw new Error("broken config");'
put a.js 'export const f = () => 0;'
stage
snapshot
cannot "a linter that crashes"
untouched "a crash"

project fake
put a.js 'export const f = (send) => send("open");'
mkdir -p "$tmp/fake"
# fake LABEL LINE...: a linter with these lines, named in the settings
fake() {
  local label="$1"; shift
  printf '%s\n' '#!/bin/sh' "$@" >"$tmp/fake/eslint"; chmod +x "$tmp/fake/eslint"
  settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$tmp/fake/eslint\"]}}}"
  stage
  snapshot
  cannot "$label"
  untouched "$label"
}
fake "silent, success" 'exit 0'
fake "silent, failure" 'exit 1'
fake "garbage, success" 'echo "all good"'
fake "garbage, failure" 'echo "Oops"; exit 1'
fake "half a report" 'printf "[{"'
fake "a crash after an empty report" "echo '[]'; exit $CRASH_STATUS"
fake "another JSON shape" 'echo "{}"'
fake "killed" 'kill -KILL $$'
settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$tmp/fake/no-such-eslint\"]}}}"
cannot "a command that is not there" no-such-eslint

# files the project's config ignores are named, never silently passed
readonly IGNORED_FILES=7
ignored_note() { grep -E "^$NOTE_PREFIX .*ignored by the linter config were not checked" <<<"$out"; }
project ignored-note
put a.js 'export const f = () => 0;'
stage
run; clean "nothing ignored"
[ -z "$(ignored_note)" ] || fail "nothing ignored: a note: $(ignored_note)"
for ((i = 1; i <= IGNORED_FILES; i++)); do put "generated/g$i.js" 'export const f = (send) => send("generated");'; done
stage
run; clean "ignored files do not fail"
contains "the note counts and names them" "note: $IGNORED_FILES file(s) ignored by the linter config were not checked: generated/g1.js" "$out"
lacks "only the first few are named" "generated/g$IGNORED_FILES.js" "$(ignored_note)"

# a formatter changes no key: quoting of a string is not part of it, the spelling of a number is
readonly HEX=0x10 SAME_IN_DECIMAL=16
project keys
put a.js "export const f = (send) => send('open');" "export const g = (send) => send('it\\'s');" "export const h = (send) => send($HEX);"
put b.py "send('open')"
stage
run --update-baseline; exits "keys: adoption" "$EXIT_CLEAN"
put a.js 'export const f = (send) => send("open");' 'export const g = (send) => send("it'\''s");' "export const h = (send) => send($HEX);"
put b.py 'send("open")'
run; clean "single to double quotes"
put a.js 'export const f = (send) => send(`open`);' 'export const g = (send) => send(`it'\''s`);' "export const h = (send) => send($HEX);"
run; clean "quotes to a template without placeholders"
put a.js 'export const f = (send) => send(`open`);' 'export const g = (send) => send(`it'\''s`);' "export const h = (send) => send($SAME_IN_DECIMAL);"
run; finds "a number is kept as written" "a.js:$THREE"
exit $((fails > 0))
