#!/usr/bin/env bash
# /scaffold, adapt mode: a check that is there and cannot run stops the run and leaves the project as it was, byte for byte,
# at every place that runs one: the trial run, the first baselines, what is still open and a rerun. A second run without
# the cause finishes. A missing tool only leaves the check out.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/standins.sh
source "$(dirname "$0")/lib/standins.sh"
readonly FULL_FOLDER=12
readonly VUE_PACKAGE='{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'

# snapshot: the files outside .git and private/, the refs, the branch and the status
snapshot() {
  (cd "$P" && find . \( -path ./.git -o -path ./private \) -prune -o -type f -exec cksum {} + -o -print) | LC_ALL=C sort
  git -C "$P" for-each-ref
  git -C "$P" symbolic-ref HEAD
  git -C "$P" status --porcelain 2>&1
}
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
# finished LABEL CALL_PATTERN
finished() {
  adapt
  exits "$1: the run without the cause" "$EXIT_DONE"
  git -C "$P" checkout -q kit-setup 2>/dev/null || { fail "$1: no kit-setup branch"; return; }
  matches "$1: the check is in the check command" "$2" "$(check_line)"
  check_passes "$1"
}
# tool LABEL CHECK STANDIN_DIR [REASON]: a tool that fails in a Python project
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
# the Vue compiler is there and fails when it is loaded
template_check() {
  local before broken="$tmp/broken-vue"
  mkdir -p "$broken/vue"; printf 'throw new Error("%s");\n' "$MARK" >"$broken/vue/compiler-sfc.js"
  repo vue; put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'; commit; adapt_answers committed
  before="$(snapshot)"
  NODE_PATH="$broken" adapt
  stopped "a Vue compiler that fails" vue-template "$MARK" "$before"
  finished "a Vue compiler that fails" "$VUE_CALL"
}
# own files fill scripts/, so the kit's copies are listed for exclusion, and that listing fails
crowded() {
  local before i
  repo crowded; put src/app.sh 'echo'; for ((i = 1; i <= FULL_FOLDER; i++)); do put "scripts/own$i.sh" 'echo own'; done
  commit; adapt_answers committed
  before="$(snapshot)"
  PATH="$(node_dies listed "$LISTED_STRUCTURE"):$PATH" adapt
  stopped "the listing of a full scripts/" 'structure' 'structure' "$before"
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

later python tool python literals "$(python_killed)"
later parse unparsable
later config unreadable_config
later vue template_check
later first tool first literals "$(node_dies first-literals "$FIRST_LITERALS")"
later structure tool structure structure "$(node_dies first-structure "$FIRST_STRUCTURE")"
later open tool open literals "$(node_dies open "$OPEN_LITERALS")"
later crowded crowded
later rerun rerun
later no-python no_python
gather
exit "$fails"
