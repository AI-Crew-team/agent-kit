#!/usr/bin/env bash
# A tool is installed when it answers, not when a file of its name is on PATH. A version manager leaves a shim there with no
# version set, which exits 1 whatever it is asked: it counts as missing, for the linters, go and python3. A tool that
# answers its version call and then fails still stops the run, and so does a linter the project or its settings name.
# reads: kit/templates/project/lint
# shellcheck source=../code-checks/lib/code-checks.sh
source "$(dirname "$0")/../code-checks/lib/code-checks.sh"
readonly NEEDS='code-checks needs: ' NO_REPORT='no report' NO_VERSION='No version is set for shim'
readonly NEEDS_LINTER='oxlint or ESLint' NEEDS_GO='the go command' NEEDS_PYTHON=python3
readonly SHIM_EXIT=1 MARKER=.tool-version SCRIPT_LINE='export const f = (send) => send("open");'
readonly LINTED=2
# a made-up go.mod line, and one that asks for a go that cannot be fetched
readonly GO_DIRECTIVE='go 1.25' UNFETCHED_DIRECTIVE='go 1.999' UNFETCHED_GO=go1.999.0
eslint_root="$(PATH="$HOST_PATH" mise -C "$src" where npm:eslint)" || { echo "  eslint is not available (mise install)"; exit 1; }
eslint_bin="$eslint_root/node_modules/.bin/eslint"
[ -x "$eslint_bin" ] || { echo "  no eslint at $eslint_bin"; exit 1; }
go_root="$(PATH="$HOST_PATH" go env GOROOT)" && [ -x "$go_root/bin/go" ] || { echo "  go is not available"; exit 1; }
real_python="$(PATH="$HOST_PATH" python3 -c 'import sys; print(sys.executable)')"
readonly STARTS="$tmp/starts"

# script FILE BODY...: an executable shell script
script() { local file="$1"; shift; mkdir -p "$(dirname "$file")"; printf '%s\n' '#!/bin/sh' "$@" >"$file"; chmod +x "$file"; }
# shim FILE NAME: the version manager's shim of NAME with no version set
shim() { script "$1" "echo 'shim $2' >>\"$STARTS\"" "echo '$NO_VERSION: $2' >&2" "exit $SHIM_EXIT"; }
# recording FILE NAME REAL: notes each start, with its arguments and its folder, and runs REAL
recording() { script "$1" "echo \"$2 \$* @\$(pwd -P)/\" >>\"$STARTS\"" "exec \"$3\" \"\$@\""; }
shim "$tmp/no-eslint/eslint" eslint
shim "$tmp/no-oxlint/oxlint" oxlint
shim "$tmp/no-go/go" go
shim "$tmp/no-python/python3" python3
recording "$tmp/eslint/eslint" eslint "$eslint_bin"
# an oxlint that answers, finds nothing and reports every file it was given
recording "$tmp/oxlint/oxlint" oxlint "$src/tests/fixtures/scaffold/tools/oxlint"

# project CASE: a repository with the copied lint folder
project() { new_repo "$1"; cp -R "$tmp/lint" "$R/lint"; : >"$STARTS"; }
# own [DIR...]: the literals check of the copied folder, with each DIR first on PATH
own() {
  local dirs="" dir
  stage
  for dir in "$@"; do dirs="$dirs$dir:"; done
  out="$(cd "$R" && PATH="$dirs$PATH" TMPDIR="$tmp/tmpdir" node lint/code-checks.mjs literals . 2>"$tmp/stderr")"; rc=$?
  err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"
}
# missing LABEL NAME: exit 2, says to install NAME, and no report is spoken of
missing() {
  exits "$1" "$EXIT_BROKEN"
  grep -qF -- "$NEEDS$2" <<<"$all" || fail "$1: no '$NEEDS$2' line: $(shown)"
  ! grep -qF -- "$NO_REPORT" <<<"$all" || fail "$1: a run is taken to have failed: $(shown)"
}
# stops LABEL: exit 2, and nothing to install
stops() {
  exits "$1" "$EXIT_BROKEN"
  ! grep -qF -- "$NEEDS" <<<"$all" || fail "$1: says to install something: $(grep -F -- "$NEEDS" <<<"$all")"
}
# version_starts NAME: the folders, under the repository, in which NAME was started with --version
version_starts() { sed -n "s|^$1 --version @$R||p" "$STARTS" | LC_ALL=C sort | tr '\n' ' '; }
not_started() { ! grep -q "^$2 " "$STARTS" || fail "$1: $2 was started: $(grep "^$2 " "$STARTS" | head -c "$SHOWN_BYTES")"; }

# --- only the kit's own scripts --------------------------------------------------------------------------------------------
project only-go
put go.mod 'module demo' '' "$GO_DIRECTIVE"
put main.go 'package main' '' 'func main() {}'
own "$tmp/no-eslint" "$go_root/bin"; clean "only Go files, an eslint shim"
project only-swift
put Sources/App/App.swift 'struct App {}'
own "$tmp/no-eslint"; clean "only Swift files, an eslint shim"

# --- a script of the project's own -----------------------------------------------------------------------------------------
project own-script
put tool.js "$SCRIPT_LINE"
own "$tmp/no-eslint"; missing "a script and an eslint shim" "$NEEDS_LINTER"
grep -qF 'no oxlint or ESLint' <<<"$err" || fail "a script and an eslint shim: it does not say there is no linter: $err"
own "$tmp/no-oxlint" "$tmp/no-eslint"; missing "a script and two shims" "$NEEDS_LINTER"
own "$tmp/eslint"; finds "a linter that answers" "tool.js:1"
is "a linter that answers: asked once" "/ " "$(version_starts eslint)"

# --- the next candidate ----------------------------------------------------------------------------------------------------
own "$tmp/no-oxlint" "$tmp/eslint"; finds "oxlint broken, eslint fine" "tool.js:1"
own "$tmp/no-eslint" "$tmp/oxlint"; clean "eslint broken, oxlint fine"
project both-configs
put .oxlintrc.json '{}'
put eslint.config.mjs 'export default [];'
put tool.js "$SCRIPT_LINE"
own "$tmp/no-oxlint" "$tmp/eslint"; finds "both configs, oxlint broken" "tool.js:1"
own "$tmp/no-eslint" "$tmp/oxlint"; clean "both configs, eslint broken"

# --- a config of the folder's own and no linter in node_modules ------------------------------------------------------------
project eslint-config
put eslint.config.mjs 'export default [];'
put tool.js "$SCRIPT_LINE"
own "$tmp/no-eslint"; missing "an ESLint config and a shim" "$NEEDS_LINTER"
project oxlint-config
put .oxlintrc.json '{}'
put tool.js "$SCRIPT_LINE"
own "$tmp/no-oxlint"; missing "an oxlint config and a shim" "$NEEDS_LINTER"

# --- it is asked in the folder it would lint in ----------------------------------------------------------------------------
# an eslint whose version is set only in a folder that holds the marker
script "$tmp/per-folder/eslint" "[ -f $MARKER ] || { echo '$NO_VERSION: eslint' >&2; exit $SHIM_EXIT; }" "exec \"$eslint_bin\" \"\$@\""
project set-below
put web/eslint.config.mjs 'export default [];'
put web/src/a.js "$SCRIPT_LINE"
put "web/$MARKER" 'set'
own "$tmp/per-folder"; finds "the version set in the linted folder" "web/src/a.js:1"
project set-above
put web/eslint.config.mjs 'export default [];'
put web/src/a.js "$SCRIPT_LINE"
put "$MARKER" 'set'
own "$tmp/per-folder"; missing "the version set only above the linted folder" "$NEEDS_LINTER"

# --- a linter the project or its settings name is not replaced -------------------------------------------------------------
project local
put .gitignore 'node_modules/'
put eslint.config.mjs 'export default [];'
put tool.js "$SCRIPT_LINE"
shim "$R/node_modules/.bin/eslint" local
own "$tmp/eslint" "$tmp/oxlint"; stops "a linter in node_modules that fails"
grep -qF "$NO_VERSION: local" <<<"$all" || fail "a linter in node_modules that fails: not its own message: $(shown)"
not_started "a linter in node_modules that fails" eslint
recording "$R/node_modules/.bin/eslint" local "$eslint_bin"
: >"$STARTS"
own "$tmp/no-eslint"; finds "a local linter serves" "tool.js:1"
not_started "a local linter serves" shim
! grep -q '^local --version ' "$STARTS" || fail "a local linter serves: it was asked for its version"

project named
put tool.js "$SCRIPT_LINE"
settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$tmp/no-eslint/eslint\"]}}}"
own "$tmp/eslint"; stops "a named linter that fails"
grep -qF "$NO_VERSION" <<<"$all" || fail "a named linter that fails: not its own message: $(shown)"
not_started "a named linter that fails" eslint
settings '{"code_checks":{"literals":{"linter":["eslint"]}}}'
own "$tmp/no-eslint" "$tmp/oxlint"; stops "a linter named by a bare name that fails"
not_started "a linter named by a bare name that fails" oxlint

# --- started with --version only when needed, once per folder --------------------------------------------------------------
project no-scripts
rm -r "${R:?}/lint"
put main.py 'x = 0'
stage
: >"$STARTS"
PATH="$tmp/eslint:$tmp/oxlint:$PATH" run; clean "no script file"
not_started "no script file" eslint
not_started "no script file" oxlint

project folders
rm -r "${R:?}/lint"
put .gitignore 'node_modules/'
for folder in api web; do
  put "$folder/eslint.config.mjs" 'export default [];'
  put "$folder/a.js" "$SCRIPT_LINE"
  put "$folder/deeper/b.js" "$SCRIPT_LINE"
done
put c.js "$SCRIPT_LINE"
stage
: >"$STARTS"
PATH="$tmp/eslint:$PATH" run
total "two config folders and one file outside them" "$((LINTED * LINTED + 1))"
is "asked once in each folder it lints in" "/ /api/ /web/ " "$(version_starts eslint)"

# --- go and python3 --------------------------------------------------------------------------------------------------------
project go-shim
rm -r "${R:?}/lint"
put go.mod 'module demo' '' "$GO_DIRECTIVE"
put main.go 'package main' '' 'func main() {}'
stage
PATH="$tmp/no-go:$PATH" run; missing "a go shim" "$NEEDS_GO"
recording "$tmp/go/go" go "$go_root/bin/go"
: >"$STARTS"
PATH="$tmp/go:$PATH" run; clean "a go that works"
! grep -q '^go version ' "$STARTS" || fail "a go that works: asked for its version"
put go.mod 'module demo' '' "$UNFETCHED_DIRECTIVE" '' "toolchain $UNFETCHED_GO"
stage
GOTOOLCHAIN=auto GOPROXY=off PATH="$tmp/go:$PATH" run; stops "a toolchain line that cannot be fetched"

project python-shim
rm -r "${R:?}/lint"
put main.py 'x = 0'
stage
PATH="$tmp/no-python:$PATH" run; missing "a python3 shim" "$NEEDS_PYTHON"
recording "$tmp/python/python3" python3 "$real_python"
: >"$STARTS"
PATH="$tmp/python:$PATH" run; clean "a python3 that works"
! grep -q '^python3 --version ' "$STARTS" || fail "a python3 that works: asked for its version"
exit $((fails > 0))
