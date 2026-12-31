#!/usr/bin/env bash
# /scaffold, new mode, each row of references/stacks.md and a monorepo of a Go server, a Vue app and a Mac app: the project
# carries scripts/lint/, `check` calls the literals check, every kit project check passes with no exception list, and what
# the kit wrote has no finding without a baseline. A project with only a language the check cannot read is wired all the
# same, and the run names the language. The GTK 4 row writes Rust.
# reads: kit/skills/scaffold kit/templates/project kit/templates/analytics kit/project-checks
# shellcheck source=lib/stacks.sh
source "$(dirname "$0")/lib/stacks.sh"

# the real oxlint and Vue compiler see the values in .ts and .vue files; the fakes do not
real="${AGENT_KIT_TEST_NODE_MODULES:-}"
if [ -n "$real" ] && [ -x "$real/.bin/oxlint" ] && [ -d "$real/vue" ]; then export PATH="$real/.bin:$PATH" NODE_PATH="$real"
else incomplete "no real oxlint and Vue compiler, so no value in a .ts or .vue file is seen; set AGENT_KIT_TEST_NODE_MODULES"; fi

# wired LABEL: the lint folder, the call, every project check, and no exception list
wired() {
  same_folder "$1" lint "$P/scripts/lint"
  matches "$1: the check runs the literals check" "$LITERALS_CALL" "$(check_line)"
  yes_ "$1: the literals baseline is in the first commit" in_head "$P" "$LITERALS_BASELINE"
  is "$1: no exception list for the code checks" null "$(key .code_checks)"
  is "$1: nothing excluded from the structure check" null "$(key .layout.exclude)"
  check_passes "$1"
  all_checks_pass "$1" "$P"
  is "$1: clean tree" "" "$(git -C "$P" status --porcelain 2>&1)"
}
# kit_clean LABEL FOLDER=GENERATOR...: the files no generator wrote, alone and with no baseline, have no finding. What
# GENERATOR writes in an empty folder is what it wrote in FOLDER of the project
kit_clean() {
  local label="$1" entry folder made file generated="$tmp/gen/$1.files" alone="$tmp/kit-only/$1"; shift
  : >"$generated"
  for entry in "$@"; do
    folder="${entry%%=*}"
    made="$tmp/made/$label/$folder/$NAME"; mkdir -p "$made"
    (cd "$made" && bash -c "${entry#*=}") >"$tmp/gen/made.log" 2>&1 || fail "$label: the generator failed alone"
    (cd "$made" && find . -type f) | sed "s|^\./|${folder#.}/|; s|^/||" >>"$generated"
  done
  mkdir -p "$alone"
  while IFS= read -r file; do
    # a file of the generator stays out, also where the analytics wiring added its lines to it (imports and one call)
    if grep -qxF -- "$file" "$generated"; then continue; fi
    mkdir -p "$(dirname "$alone/$file")"; cp "$P/$file" "$alone/$file"
  done < <(git -C "$P" ls-files)
  git -C "$alone" init -q; git -C "$alone" add -A
  out="$(cd "$alone" && node scripts/lint/code-checks.mjs literals . --baseline "$tmp/no-baseline.json" 2>&1)"; rc=$?
  exits "$label: what the kit wrote has no finding" "$EXIT_DONE"
}
# refused LABEL FILE LINE: a value written after the adoption fails the check
refused() {
  put "$2" "$3"; git -C "$P" add -A
  run_check
  [ "$rc" != "$EXIT_DONE" ] || fail "$1: a value written in $2 passes the check"
  git -C "$P" rm -q -f "$2"
}
# named LABEL LANGUAGE: the run names the language it cannot read, and passes
named() {
  out="$(cd "$P" && node scripts/lint/code-checks.mjs literals . 2>&1)"; rc=$?
  exits "$1: the literals check passes" "$EXIT_DONE"
  matches "$1: the run names $2" "not covered:.*$2 \([0-9]+ files?\)" "$out"
}
# stack CASE ROW PLATFORM [JQ]: a new project of the row, wired and with clean kit files; 1 when it was not built
stack() {
  row_answers "$@"
  built "$1"
  [ "$rc" = "$EXIT_DONE" ] || return 1
  wired "$1"
  kit_clean "$1" ".=$G"
}

if stack go "$ROW_GO" server; then
  refused go extra.go "package main
func extra() int { return $MAGIC }"
fi
if stack mac "$ROW_SWIFT" desktop; then refused mac Sources/App/Extra.swift "func extra() -> Int { $MAGIC }"; fi
if stack ios "$ROW_IOS" mobile; then refused ios Sources/AppCore/Extra.swift "func extra() -> Int { $MAGIC }"; fi
if stack android "$ROW_ANDROID" mobile; then named android Kotlin; fi
if stack winui "$ROW_WINUI" desktop; then named winui 'C#'; fi
if stack gtk "$ROW_GTK" desktop; then named gtk Rust; fi
stack vue "$ROW_VUE" web '.analytics = "on"'

# --- a monorepo of a Go server, a Vue app and a Mac app ------------------------------------------------------------------------
part() {   # ROW: the part's stack fields
  local row="$1"
  jq -cn --arg g "$(row_generator "$row")" --argjson needs "$(val "$row" needs)" --arg c "$(val "$row" check)" \
    --arg tf "$(val "$row" test_file)" --argjson tp "$(val "$row" test_paths)" --argjson rp "$(val "$row" runtime_paths)" \
    --arg p "$(val "$row" profile)" \
    '{generator: $g, needs: $needs, check: $c, test_file: $tf, test_paths: $tp, runtime_paths: $rp, profile: $p}'
}
server="$(part "$ROW_GO")" web="$(part "$ROW_VUE")" mac="$(part "$ROW_SWIFT")"
answers mono "" 'del(.generator, .needs, .check, .test_file, .test_paths, .runtime_paths, .preview, .preview_stop)'
jq --argjson s "$server" --argjson w "$web" --argjson m "$mac" \
  '.parts = ["server", "web", "macos"] | .part_stacks = {server: $s, web: $w, macos: $m}' "$A" >"$A.new" && mv "$A.new" "$A"
built monorepo
if [ "$rc" = "$EXIT_DONE" ]; then
  wired monorepo
  kit_clean monorepo "server=$(jq -r .generator <<<"$server")" "web=$(jq -r .generator <<<"$web")" \
    "clients/macos=$(jq -r .generator <<<"$mac")"
  refused "monorepo, the server" server/extra.go "package main
func extra() int { return $MAGIC }"
  refused "monorepo, the Mac app" clients/macos/Sources/App/Extra.swift "func extra() -> Int { $MAGIC }"
fi

# --- an existing project with only Kotlin --------------------------------------------------------------------------------------
repo kotlin; put app/src/main/java/Main.kt "class Main { val answer = $MAGIC }"; commit
adapt_answers committed '.profile = "android"'
adapt
exits "Kotlin only: adapt" "$EXIT_DONE"
on_kit_branch "Kotlin only"
same_folder "Kotlin only" lint "$P/scripts/lint"
matches "Kotlin only: the check runs the literals check" "$LITERALS_CALL" "$(check_line)"
check_passes "Kotlin only"
named "Kotlin only" Kotlin
out="$("$RUNNER" "$P" --only code-literals --all 2>&1)"; rc=$?
matches "Kotlin only: the project check applies and passes" '^ok +code-literals$' "$out"
end_suite "$fails"
