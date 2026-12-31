#!/usr/bin/env bash
# /scaffold, adapt mode, a project whose code checks cannot all run: a JavaScript or Vue project with no oxlint and no
# ESLint, or without the Vue compiler. The check command gets only the calls that run, the hand-over says what to install
# and which command adds the rest, and the kit's project checks go on reporting it.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly EXIT_MISSING=1
readonly LITERALS_WORD='code-checks.mjs literals' VUE_WORD='code-checks.mjs vue-template'
readonly VUE_PACKAGE='{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'

# no linter: the fake one and any real one leave PATH
path=""
IFS=: read -r -a folders <<<"$PATH"
for folder in "${folders[@]}"; do [ -x "$folder/oxlint" ] || [ -x "$folder/eslint" ] || path="$path${path:+:}$folder"; done
export PATH="$path"
no_ "no oxlint on PATH" command -v oxlint
no_ "no eslint on PATH" command -v eslint

# reports LABEL CHECK: the kit's project check goes on reporting the project
reports() {
  out="$("$RUNNER" "$P" --only "$2" 2>&1)"; rc=$?
  exits "$1: $2 still reports the project" "$EXIT_MISSING"
}
# without_literals LABEL: no literals call, no baseline, the hand-over names the linter and the command, the check runs
without_literals() {
  local handover="$out"
  exits "$1: adapt" "$EXIT_DONE"
  matches "$1: the hand-over names the linter to install" 'oxlint' "$handover"
  matches "$1: the hand-over gives the command that adds the check" 'code-checks\.mjs literals' "$handover"
  matches "$1: the printed step wraps the command it goes in front of" \
    'code-checks\.mjs literals[^&]*&& \(\\n<the command that is there>\\n\)' "$handover"
  on_kit_branch "$1"
  is "$1: no literals call" 0 "$(times "$(check_line)" "$LITERALS_WORD")"
  no_ "$1: no literals baseline" test -e "$P/$LITERALS_BASELINE"
  starts "$1: the structure check is still called" "$(check_line)" "$STRUCTURE_CALL"
  check_passes "$1"
  reports "$1" code-literals
}

repo javascript; put package.json '{"name":"proj","private":true}'; put src/app.js 'export {};'; commit
adapt_answers committed '.profile = "js-service"'
adapt
without_literals javascript

# vue_repo CASE: an existing Vue project
vue_repo() { repo "$1"; put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'; commit; adapt_answers committed; }

# the Vue compiler is there: the template check is added as usual
vue_repo vue
adapt
without_literals vue
matches "vue: the template check is called" "$VUE_CALL" "$(check_line)"
yes_ "vue: the template baseline is in the kit's commit" in_head "$P" "$VUE_BASELINE"

# no compiler either: the template check is handled the same way
unset NODE_PATH
vue_repo bare-vue
adapt
matches "bare vue: the hand-over gives the command that adds the template check" 'code-checks\.mjs vue-template' "$out"
matches "bare vue: the hand-over names the Vue compiler" '@vue/compiler-sfc|compiler' "$out"
without_literals "bare-vue"
is "bare vue: no template call" 0 "$(times "$(check_line)" "$VUE_WORD")"
no_ "bare vue: no template baseline" test -e "$P/$VUE_BASELINE"
reports "bare vue" vue-template
exit "$fails"
