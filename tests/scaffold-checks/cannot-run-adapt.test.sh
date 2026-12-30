#!/usr/bin/env bash
# /scaffold, adapt mode: a check that is there and cannot run stops the run, at every place that runs one. The trial run and
# a rerun leave the project as it was, byte for byte; a check that fails after the first write leaves what the run wrote,
# uncommitted on its branch. A second run without the cause finishes. A missing tool only leaves the check out.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/standins.sh
source "$(dirname "$0")/lib/standins.sh"
readonly FULL_FOLDER=12
readonly VUE_PACKAGE='{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'

python_repo() { repo "$1"; put src/app.py "print($MAGIC)"; commit; adapt_answers committed '.profile = "python"'; }
# mend FILE LINE...: the cause is gone, and that is committed
mend() { put "$@"; git -C "$P" add -A; git -C "$P" commit -q -m mended; git -C "$P" branch -q -f develop; }
# stopped LABEL CHECK REASON BEFORE: the run in $out stopped and changed nothing
stopped() {
  exits "$1: the run stops" "$EXIT_STOPPED"
  matches "$1: it names the check" "$2" "$out"
  matches "$1: it gives the reason" "$3" "$out"
  no_ "$1: nothing is handed over as left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  is "$1: the project is as it was" "$4" "$(snapshot)"
}
# halted LABEL CHECK REASON: the run in $out stopped after its first write and undid nothing
halted() {
  exits "$1: the run stops" "$EXIT_STOPPED"
  matches "$1: it names the check" "$2" "$out"
  matches "$1: it gives the reason" "$3" "$out"
  no_ "$1: nothing is handed over as left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  is "$1: the branch stays checked out" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
  is "$1: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
  yes_ "$1: the kit's files stay" test -f "$P/agent-kit.json"
}
# finished LABEL CALL_PATTERN
finished() {
  adapt
  exits "$1: the run without the cause" "$EXIT_DONE"
  git -C "$P" checkout -q kit-setup 2>/dev/null || { fail "$1: no kit-setup branch"; return; }
  matches "$1: the check is in the check command" "$2" "$(check_line)"
  check_passes "$1"
}
# written LABEL CHECK STANDIN_DIR [REASON]: a tool that fails once the run has written
written() {
  python_repo "$1"
  PATH="$3:$PATH" adapt
  halted "$1" "$2" "${4:-$MARK}"
  finished "$1" "$LITERALS_CALL"
}
# tool LABEL CHECK STANDIN_DIR [REASON]: a tool that fails in the trial run of a Python project
tool() {
  local before
  python_repo "$1"; before="$(snapshot)"
  PATH="$3:$PATH" adapt
  stopped "$1" "$2" "${4:-$MARK}" "$before"
  finished "$1" "$LITERALS_CALL"
}
unparsable() {
  local before
  python_repo parse; put src/bad.py 'def (:'; git -C "$P" add -A; git -C "$P" commit -q -m bad; git -C "$P" branch -q -f develop
  before="$(snapshot)"
  adapt
  stopped "a script that does not parse" literals 'bad\.py' "$before"
  mend src/bad.py 'pass'
  finished "a script that does not parse" "$LITERALS_CALL"
}
unreadable_config() {
  local before
  repo config; put package.json '{"name":"proj","private":true}'; put src/app.js 'export {};'; put .oxlintrc.json '{'; commit
  adapt_answers committed '.profile = "js-service"'
  before="$(snapshot)"
  adapt
  stopped "a linter config that cannot be read" literals '\.oxlintrc\.json' "$before"
  mend .oxlintrc.json '{}'
  finished "a linter config that cannot be read" "$LITERALS_CALL"
}
# compiler CASE SOURCE REASON: the Vue compiler is there and cannot be used
compiler() {
  local before broken="$tmp/broken-$1"
  mkdir -p "$broken/vue"; printf '%s\n' "$2" >"$broken/vue/compiler-sfc.js"
  repo "$1"; put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'; commit; adapt_answers committed
  before="$(snapshot)"
  NODE_PATH="$broken" adapt
  stopped "$1: a Vue compiler that cannot be used" vue-template "$3" "$before"
  finished "$1: a Vue compiler that cannot be used" "$VUE_CALL"
}
# own files fill scripts/, so the kit's copies are listed for exclusion, and that listing fails
crowded() {
  local i
  repo crowded; put src/app.sh 'echo'; for ((i = 1; i <= FULL_FOLDER; i++)); do put "scripts/own$i.sh" 'echo own'; done
  commit; adapt_answers committed
  PATH="$(node_dies listed "$LISTED_STRUCTURE"):$PATH" adapt
  halted "the listing of a full scripts/" 'structure' 'structure'
  finished "the listing of a full scripts/" "$LITERALS_CALL"
}
rerun() {
  local before
  python_repo rerun; adapt
  exits "rerun: adapt" "$EXIT_DONE"
  before="$(snapshot)"
  PATH="$(node_dies again "$OPEN_LITERALS"):$PATH" adapt
  stopped "a rerun" literals "$MARK" "$before"
  adapt
  exits "rerun without the cause" "$EXIT_DONE"
}
no_python() {
  python_repo no-python
  PATH="$(path_without python3)" adapt
  exits "no python3: adapt" "$EXIT_DONE"
  matches "no python3: the hand-over says what to install" 'To add it: install python3' "$out"
  git -C "$P" checkout -q kit-setup 2>/dev/null || { fail "no python3: no kit-setup branch"; return; }
  no_ "no python3: no literals call" grep -q 'code-checks\.mjs literals' <<<"$(check_line)"
  check_passes "no python3"
}

readonly SWIFT_MANIFEST='// swift-tools-version: 6.0'
swift_no_python() {
  repo swift; put Package.swift "$SWIFT_MANIFEST"; put Sources/App/App.swift 'struct App {}'; commit
  adapt_answers committed '.profile = "swift-macos"'
  PATH="$(path_without python3)" adapt
  exits "Swift without python3: adapt" "$EXIT_DONE"
  matches "Swift without python3: the check is named as left out" "literals check $LEFT_OUT_WORDS" "$out"
  matches "Swift without python3: it says what to install" 'To add it: install python3' "$out"
  git -C "$P" checkout -q kit-setup 2>/dev/null || { fail "Swift without python3: no kit-setup branch"; return; }
  no_ "Swift without python3: no literals call" grep -q 'code-checks\.mjs literals' <<<"$(check_line)"
  check_passes "Swift without python3"
}

# a version manager's shim, with no version set: it is on PATH and exits 1 whatever it is asked
# shimmed CASE TOOL REPO_FUNCTION PROFILE CHECK NEED: the check that needs TOOL is left out, and the run finishes
shimmed() {
  local dir="$tmp/shim-$1"
  script "$dir/$2" <<EOF2
echo "No version is set for shim: $2" >&2
exit 1
EOF2
  "$3" "$1"; adapt_answers committed ".profile = \"$4\""
  # no linter but the shim: the fixtures' oxlint would otherwise serve
  PATH="$dir:$(path_without oxlint eslint "$2")" adapt
  exits "$1: adapt" "$EXIT_DONE"
  if [ -n "$5" ]; then
    matches "$1: the check is named as left out" "$5 check $LEFT_OUT_WORDS" "$out"
    matches "$1: it says what to install" "To add it: install $6" "$out"
  else
    no_ "$1: nothing is left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  fi
}
go_project() { repo "$1"; put go.mod 'module demo' '' "$GO_LINE"; put main.go 'package main' '' 'func main() {}'; commit; }
py_project() { repo "$1"; put src/app.py "print($MAGIC)"; commit; }
readonly GO_LINE='go 1.25'

# named CASE LINTER: a JavaScript project whose settings name LINTER, which does not exist
named() {
  repo "$1"; put package.json '{"name":"proj","private":true}'; put src/app.js 'export {};'
  put agent-kit.json "{\"code_checks\":{\"literals\":{\"linter\":[\"$2\"]}}}"; commit
  adapt_answers committed '.profile = "js-service"'
  adapt
}
named_path() {
  named named-path ./tools/absent
  exits "a named linter at a path: the run stops" "$EXIT_STOPPED"
  matches "a named linter at a path: it is named" 'tools/absent' "$out"
  no_ "a named linter at a path: nothing is left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  no_ "a named linter at a path: no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
}
named_bare() {
  named named-bare no-such-linter
  exits "a named linter looked up on PATH: the run finishes" "$EXIT_DONE"
  matches "a named linter looked up on PATH: the check is left out" "literals check $LEFT_OUT_WORDS" "$out"
}

later named-path named_path
later named-bare named_bare
later python tool python literals "$(python_killed)"
later parse unparsable
later config unreadable_config
later vue compiler vue "throw new Error(\"$MARK\");" "$MARK"
later half-vue compiler half-vue 'exports.parse = () => ({});' 'compiler'
later swift swift_no_python
later eslint-shim shimmed eslint-shim eslint go_project go-server '' ''
later go-shim shimmed go-shim go go_project go-server literals 'the go command'
later python-shim shimmed python-shim python3 py_project python literals python3
later first written first literals "$(node_dies first-literals "$FIRST_LITERALS")"
later structure written structure structure "$(node_dies first-structure "$FIRST_STRUCTURE")"
later open written open literals "$(node_dies open "$OPEN_LITERALS")"
later crowded crowded
later rerun rerun
later no-python no_python
gather
exit "$fails"
