#!/usr/bin/env bash
# code-checks.mjs: the line "code-checks needs:" says what to install, so it is printed for a command that is not there and
# never for one that is there and fails: go, python3, the linter and the Vue compiler.
# reads: kit/templates/project/lint
# shellcheck source=../code-checks/lib/code-checks.sh
source "$(dirname "$0")/../code-checks/lib/code-checks.sh"
readonly NEEDS='code-checks needs: ' REASON='stand-in: this run failed' KILL='kill -9 $$'
readonly NO_SUCH=no-such-linter EXIT_LINTER_FAILED=70
# a stand-in of a tool that is there answers its version call, and does what its case says for every other run
readonly ANSWERS='case "$1" in version | --version) exit 0 ;; esac'

# script FILE BODY...: an executable shell script
script() { local file="$1"; shift; mkdir -p "$(dirname "$file")"; printf '%s\n' '#!/bin/sh' "$@" >"$file"; chmod +x "$file"; }
# missing LABEL NAME: it could not run, and says to install NAME
missing() {
  exits "$1" "$EXIT_BROKEN"
  grep -qF -- "$NEEDS$2" <<<"$all" || fail "$1: no '$NEEDS$2' line: $err"
}
# failing LABEL: it could not run, and names nothing to install
failing() {
  exits "$1" "$EXIT_BROKEN"
  ! grep -qF -- "$NEEDS" <<<"$all" || fail "$1: says to install something: $(grep -F -- "$NEEDS" <<<"$all")"
}
# with DIR: run with DIR first on PATH
with() { PATH="$1:$PATH" run; }

# --- go ----------------------------------------------------------------------------------------------------------------------
new_repo go
put go.mod 'module demo'
put main.go 'package main'
stage
run; missing "no go" 'the go command'
script "$tmp/go-env/go" "$ANSWERS" "echo '$REASON' >&2" 'exit 1'
with "$tmp/go-env"; failing "go env fails"
script "$tmp/go-killed/go" "$ANSWERS" "$KILL"
with "$tmp/go-killed"; failing "go env is killed"
script "$tmp/go-run/go" "echo $tmp/go-root"
script "$tmp/go-root/bin/go" "echo '$REASON' >&2" 'exit 1'
with "$tmp/go-run"; failing "go run fails"

# --- python3 -----------------------------------------------------------------------------------------------------------------
new_repo python
put main.py 'x = 0'
stage
mkdir -p "$tmp/no-python"
ln -s "$node_bin" "$tmp/no-python/node"
ln -s "$(command -v git)" "$tmp/no-python/git"
PATH="$tmp/no-python" run; missing "no python3" python3
script "$tmp/python-killed/python3" "$ANSWERS" "$KILL"
with "$tmp/python-killed"; failing "python3 is killed"
script "$tmp/python-fails/python3" "$ANSWERS" "echo '$REASON' >&2" 'exit 1'
with "$tmp/python-fails"; failing "python3 fails"

# --- the linter --------------------------------------------------------------------------------------------------------------
new_repo linter
put tool.js 'export {};'
stage
run; missing "no linter" 'oxlint or ESLint'
settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$NO_SUCH\"]}}}"
run; missing "a configured linter that is not found" "$NO_SUCH"
put not-a-program.txt 'no program'
settings '{"code_checks":{"literals":{"linter":["./not-a-program.txt"]}}}'
run; failing "a configured linter that is there and cannot be started"
script "$R/oxlint-fails" "echo '$REASON' >&2" "exit $EXIT_LINTER_FAILED"
settings '{"code_checks":{"literals":{"linter":["./oxlint-fails"]}}}'
run; failing "a linter that fails"
script "$R/oxlint-killed" "$KILL"
settings '{"code_checks":{"literals":{"linter":["./oxlint-killed"]}}}'
run; failing "a linter that is killed"

# only a bare name is looked up on PATH, so only that can be missing: a command with a path in it is the project's own
for command in ./tools/absent tools/absent "$R/tools/absent"; do
  settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$command\"]}}}"
  run; failing "a configured linter at a path that does not exist, $command"
  grep -qF -- "${command#./}" <<<"$all" || fail "a configured linter at a path, $command: it is not named: $err"
done

# --- the Vue compiler ----------------------------------------------------------------------------------------------------------
new_repo vue
put src/App.vue '<template>' '  <h1></h1>' '</template>'
stage
vue_run() { out="$(cd "$R" && node "$CHECK" vue-template . 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out$err"; }
vue_run; missing "no Vue compiler" 'the Vue compiler'
mkdir -p "$tmp/broken-vue/vue"
printf 'throw new Error("%s");\n' "$REASON" >"$tmp/broken-vue/vue/compiler-sfc.js"
NODE_PATH="$tmp/broken-vue" vue_run; failing "a Vue compiler that fails"
mkdir -p "$tmp/half-vue/vue"
printf 'exports.parse = () => ({});\n' >"$tmp/half-vue/vue/compiler-sfc.js"
NODE_PATH="$tmp/half-vue" vue_run; failing "a Vue compiler with parse and no babelParse"
exit $((fails > 0))
