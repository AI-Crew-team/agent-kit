#!/usr/bin/env bash
# /scaffold, new mode: a code check is left out only when a tool it needs is missing. A tool that is there and fails or is
# killed stops the run before the first commit, naming the check and the reason, and the same command finishes once the
# cause is gone. A slow tool is not a failed one.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/standins.sh
source "$(dirname "$0")/lib/standins.sh"

python_project="$(generator python <<GEN
mkdir -p src/demo test
printf '[project]\nname = "demo-app"\nversion = "0.0.0"\n' >pyproject.toml
printf 'print($MAGIC)\n' >src/demo/app.py
echo 'exit 0' >test/app.test.sh
GEN
)"
go_project="$(generator go <<GEN
mkdir -p test
printf 'module demo-app\n\ngo 1.25\n' >go.mod
printf 'package main\n\nvar port = $MAGIC\n\nfunc main() {}\n' >main.go
echo 'exit 0' >test/app.test.sh
GEN
)"
readonly PYTHON_ANSWERS='.profile = "python"' GO_ANSWERS='.profile = "go-server"'

# generated CASE GENERATOR FILTER: the answers, and the first of the two calls
generated() {
  answers "$1" "$2" "$3"
  sc --answers "$A" --yes --stage generate
  exits "$1: the generator stage" "$EXIT_DONE"
  jq '[.generator_paths[] | {key: ., value: "A generated path"}] | from_entries' "$P/private/scaffold-state.json" >"$A.files"
}
second_call() { sc --answers "$A" --generator-files "$A.files" --yes; }
# finished CASE: the check is in, and everything passes
finished() {
  exits "$1: the run without the cause" "$EXIT_DONE"
  [ "$rc" = "$EXIT_DONE" ] || return 0
  matches "$1: the check runs the literals check" "$LITERALS_CALL" "$(check_line)"
  no_ "$1: nothing is said to be left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  yes_ "$1: the literals baseline is in the first commit" in_head "$P" "$LITERALS_BASELINE"
  check_passes "$1"
  all_checks_pass "$1" "$P"
}
# stops CASE GENERATOR FILTER STANDIN_DIR
stops() {
  generated "$1" "$2" "$3"
  PATH="$4:$PATH" second_call
  exits "$1: the run stops" "$EXIT_STOPPED"
  matches "$1: it names the check" 'literals' "$out"
  matches "$1: it gives the reason" "$MARK" "$out"
  no_ "$1: nothing is handed over as left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  no_ "$1: no first commit" git -C "$P" rev-parse -q --verify HEAD
  second_call
  finished "$1"
}
# left_out CASE GENERATOR FILTER TOOL_PATTERN PATH_VALUE: a tool is missing, so the run finishes without the check
left_out() {
  generated "$1" "$2" "$3"
  PATH="$5" second_call
  exits "$1: the run finishes" "$EXIT_DONE"
  matches "$1: the hand-over says the check is left out" "literals check $LEFT_OUT_WORDS" "$out"
  matches "$1: it says what to install" "To add it: install $4" "$out"
  no_ "$1: no literals call" grep -q 'code-checks\.mjs literals' <<<"$(check_line)"
}
# slow CASE GENERATOR FILTER STANDIN_DIR
slow() {
  generated "$1" "$2" "$3"
  PATH="$4:$PATH" second_call
  finished "$1"
}

later node stops node "$python_project" "$PYTHON_ANSWERS" "$(node_dies trial "$TRIAL_LITERALS")"
later python stops python "$python_project" "$PYTHON_ANSWERS" "$(python_killed)"
later go-run stops go-run "$go_project" "$GO_ANSWERS" "$(go_run_fails)"
later go-env stops go-env "$go_project" "$GO_ANSWERS" "$(go_env_fails)"
later baseline stops baseline "$python_project" "$PYTHON_ANSWERS" "$(node_dies first "$FIRST_LITERALS")"
later slow-go slow slow-go "$go_project" "$GO_ANSWERS" "$(go_slow)"
later no-python left_out no-python "$python_project" "$PYTHON_ANSWERS" 'python3' "$(path_without python3)"
swift_project="$(generator swift <<'GEN'
mkdir -p Sources/App test
printf '// swift-tools-version: 6.0\n' >Package.swift
printf 'struct App {}\n' >Sources/App/App.swift
echo 'exit 0' >test/app.test.sh
GEN
)"
later swift left_out swift "$swift_project" '.profile = "swift-macos"' 'python3' "$(path_without python3)"
# a Vue compiler that is there, with `parse` and no `babelParse`
half_compiler() {
  local broken="$tmp/half-compiler"
  mkdir -p "$broken/vue"; printf 'exports.parse = () => ({});\n' >"$broken/vue/compiler-sfc.js"
  generated half-vue "$vue_project" '.profile = "vue"'
  NODE_PATH="$broken" second_call
  exits "a Vue compiler without babelParse: the run stops" "$EXIT_STOPPED"
  matches "a Vue compiler without babelParse: it names the check" 'vue-template' "$out"
  no_ "a Vue compiler without babelParse: nothing is left out" grep -qF "$LEFT_OUT_WORDS" <<<"$out"
  no_ "a Vue compiler without babelParse: no first commit" git -C "$P" rev-parse -q --verify HEAD
}
vue_project="$(generator vue <<'GEN'
mkdir -p src test
printf '{"name":"demo-app","private":true,"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf '<template>\n  <h1></h1>\n</template>\n' >src/App.vue
echo 'exit 0' >test/app.test.sh
GEN
)"
later half-vue half_compiler
js_project="$(generator js <<'GEN'
mkdir -p src test
printf '{"name":"demo-app","private":true}\n' >package.json
printf 'export {};\n' >src/app.js
echo 'exit 0' >test/app.test.sh
GEN
)"
later no-linter left_out no-linter "$js_project" '.profile = "js-service"' 'oxlint' "$(path_without oxlint eslint)"
gather
exit "$fails"
