#!/usr/bin/env bash
# code-checks.mjs literals on a JavaScript file with no linter config above it: it is linted by a linter found elsewhere in
# the project (oxlint before ESLint, then PATH) with only the runner's rule. With no linter at all the runner's own folder
# is skipped and any other such file is "cannot run", with the remedies. It never passes unread.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly STRAYS=30 TWO=2 FOUR=4
eslint_root="$(PATH="$HOST_PATH" mise -C "$src" where npm:eslint)" || { echo "  eslint is not available (mise install)"; exit 1; }
eslint_bin="$eslint_root/node_modules/.bin/eslint"
[ -x "$eslint_bin" ] || { echo "  no eslint at $eslint_bin"; exit 1; }
plain_path="$PATH"

# wrapper PATH MARK: an ESLint in the project that notes that it ran
wrapper() { put "$1" '#!/bin/sh' "echo $2 >>\"$tmp/used\"" "exec \"$eslint_bin\" \"\$@\""; chmod +x "$R/$1"; }
# cannot LABEL [TEXT]: a plain run and an adoption both exit 2 and write nothing
cannot() {
  run; broken "$1" "${2:-}"
  run --update-baseline; broken "$1, update" "${2:-}"
  [ ! -e "$R/$LITERALS_BASELINE" ] || fail "$1: wrote a baseline"
}
says_remedies() {
  local want
  for want in oxlint code_checks.literals.exclude agent-kit.json; do
    grep -qF -- "$want" <<<"$err" || fail "$1: stderr does not name $want: $err"
  done
}

# --- a linter elsewhere in the project lints the stray file ------------------------------------------------------------------
new_repo elsewhere
put .gitignore 'node_modules/'
put package.json '{"type":"module"}'
put web/eslint.config.mjs 'export default [{ rules: { "no-unused-vars": "error" } }];'
wrapper web/node_modules/.bin/eslint web
put web/src/a.js 'export const f = (send) => send("open");'
put tool.js 'const unused = 1;' 'export const f = (send) => send("stray"); // eslint-disable-line' '/* eslint-disable */' \
  'export const g = (send) => send("hush");'
put scripts/gen.cjs 'module.exports = (send) => send("common");'
stage
: >"$tmp/used"
run
exits "findings" "$EXIT_FINDINGS"
finds "the file below the config" "web/src/a.js:1"
finds "a stray file, disable comment and all" "tool.js:$TWO"
finds "a stray CommonJS file in a folder" "scripts/gen.cjs:1"
says "a block disable hides nothing" literal "tool.js:$FOUR:"
no_path "only the runner's rule: no finding for the unused variable" "tool.js:1"
[ -s "$tmp/used" ] || fail "the linter in web/node_modules/.bin was not used"
run --update-baseline; exits "adoption" "$EXIT_CLEAN"
run; clean "baselined"

# a clean stray file passes; no config anywhere is enough when a linter is there
new_repo noconfig
put .gitignore 'node_modules/'
wrapper app/node_modules/.bin/eslint app
put tool.js 'export const f = () => 0;'
stage
: >"$tmp/used"
run; clean "a clean stray file"
[ -s "$tmp/used" ] || fail "a clean stray file: no linter ran"
printf 'export const g = (send) => send("open");\n' >>"$R/tool.js"
run; finds "a case in it" "tool.js:$TWO"

# oxlint is preferred over ESLint, wherever each one is
new_repo preferred
put .gitignore 'node_modules/'
put a/node_modules/.bin/eslint '#!/bin/sh' "echo eslint >>\"$tmp/used\"" 'exit 1'
put b/node_modules/.bin/oxlint '#!/bin/sh' "echo oxlint >>\"$tmp/used\"" 'n=0; for a in "$@"; do case "$a" in *tool.js) n=1 ;; esac; done' \
  'printf "{\"diagnostics\":[],\"number_of_files\":%s}" "$n"'
chmod +x "$R/a/node_modules/.bin/eslint" "$R/b/node_modules/.bin/oxlint"
put tool.js 'export const f = () => 0;'
stage
: >"$tmp/used"
run; clean "oxlint elsewhere"
is "oxlint, not ESLint, was run" "oxlint" "$(sort -u "$tmp/used")"

# the linter found elsewhere fails: never a pass
put b/node_modules/.bin/oxlint '#!/bin/sh' 'exit 0'
cannot "a silent linter found elsewhere"

# PATH is the last resort
new_repo onpath
put tool.js 'export const f = (send) => send("open");'
stage
PATH="$(dirname "$eslint_bin"):$PATH" run
finds "the linter on PATH" "tool.js:1"
put tool.js 'export const = ;'
stage
PATH="$(dirname "$eslint_bin"):$plain_path" cannot "a stray file that does not parse" tool.js

# --- no linter at all --------------------------------------------------------------------------------------------------------
# the runner's own folder, copied into the project, does not block a project that has no JavaScript of its own
new_repo own
cp -R "$tmp/lint" "$R/lint"
put main.py 'x = 0'
stage
own() { out="$(cd "$R" && TMPDIR="$tmp/tmpdir" node lint/code-checks.mjs literals . "$@" 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"; }
own; clean "only the runner's own JavaScript"
own --update-baseline; exits "only the runner's own JavaScript, adoption" "$EXIT_CLEAN"
rm -f "${R:?}/$LITERALS_BASELINE"
# the rest of the folder is still read
put main.py 'send("open")'
own; finds "a Python case beside it" "main.py:1"

# a stray file beside it cannot be read, and so does a file elsewhere called like the runner's
put tool.js 'export const f = () => 0;'
put other/lint/code-checks.js 'export const f = () => 0;'
stage
own
broken "a stray file and no linter" tool.js
says_remedies "a stray file"
grep -qF other/lint/code-checks.js <<<"$err" || fail "a folder that only shares the name lint is not skipped: $err"
! grep -qF 'lint/baseline.mjs' <<<"$err" || fail "the runner's own files are named: $err"
own --update-baseline; broken "a stray file, update"
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "a stray file: wrote a baseline"
# excluding them is a remedy that works
settings '{"code_checks":{"literals":{"exclude":["tool.js","other/**"]}}}'
stage
own; finds "after the exclude the check runs" "main.py:1"
no_path "the excluded file" tool.js

# many stray files: the first few and how many
new_repo many
for ((i = 1; i <= STRAYS; i++)); do put "stray/s$(printf '%02d' "$i").js" 'export const f = () => 0;'; done
stage
PATH="$plain_path" cannot "many stray files" stray/s01.js
says_remedies "many stray files"
grep -qw "$STRAYS" <<<"$err" || fail "many stray files: stderr does not say how many ($STRAYS): $err"
! grep -qF "stray/s$STRAYS.js" <<<"$err" || fail "many stray files: every file is listed"
# --- the kit's copies, and the project's own files beside them ----------------------------------------------------------------
# without a linter only the files the kit ships in scripts/lint/ and scripts/structure/ are skipped. The files come from the
# template folders, so the program's list of them cannot go stale
readonly COPIED=(lint structure) OWN_SOURCE='export const run = () => 4242;'
new_repo shipped
mkdir -p "$R/scripts"
for folder in "${COPIED[@]}"; do cp -R "$src/kit/templates/project/$folder" "$R/scripts/$folder"; done
put main.py 'x = 0'
stage
shipped() { out="$(cd "$R" && TMPDIR="$tmp/tmpdir" node scripts/lint/code-checks.mjs literals . 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"; }
shipped; clean "every file of both template folders is skipped"
# own_file PATH: a file of the project's own there cannot be read without a linter
own_file() {
  put "$1" "$OWN_SOURCE"; stage
  shipped; broken "own file $1" "$1"
  git -C "$R" rm -q -f "$1"
}
while IFS= read -r folder; do own_file "$folder/own.js"; done < <(
  cd "$R" && find scripts/lint scripts/structure -type d | LC_ALL=C sort
)
own_file scripts/lint/own.ts
own_file scripts/structure/own.mjs
own_file scripts/structure/own/nested.js
# a name the kit ships in one folder is the project's own in another
own_file scripts/structure/baseline.mjs
own_file scripts/lint/check-structure.mjs
own_file scripts/own.js

exit $((fails > 0))
