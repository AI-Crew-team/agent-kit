#!/usr/bin/env bash
# The folders /scaffold copies into a project stay out of the way of the project's own tools: they hold no test file, so a
# runner that takes every test file under the root stays green; they pass the structure check with no exclusion; oxlint has
# nothing to say about them; and a project that formats with oxfmt or prettier gets them in .prettierignore.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly IGNORE_FILE=.prettierignore OWN_IGNORED=dist PLAN_WORD='.prettierignore'
readonly -a COPIED=(structure lint)

# --- the templates -----------------------------------------------------------------------------------------------------------
for folder in "${COPIED[@]}"; do
  is "templates/project/$folder holds no test file" "" "$(find "$TPL/$folder" -type f \( -name '*.test.*' -o -name '*.spec.*' \))"
done

# copied by hand, they pass the structure check as they are: no baseline, no exclusion
repo hand; put src/app.sh 'echo hello'; put agent-kit.json '{"layout":{"profile":"scripts"}}'
for folder in "${COPIED[@]}"; do mkdir -p "$P/scripts/$folder"; cp -R "$TPL/$folder/." "$P/scripts/$folder/"; done
commit
out="$(cd "$P" && bash scripts/structure/check-structure.sh 2>&1)"; rc=$?
exits "copied by hand: the structure check passes" "$EXIT_DONE"

# with oxlint's own default rules; needs a real oxlint, which is only read and is run by its path
oxlint="${AGENT_KIT_TEST_NODE_MODULES:-}/.bin/oxlint"
if [ -n "${AGENT_KIT_TEST_NODE_MODULES:-}" ] && [ -x "$oxlint" ]; then
  mkdir -p "$tmp/oxlint"
  for folder in "${COPIED[@]}"; do cp -R "$TPL/$folder" "$tmp/oxlint/$folder"; done
  out="$(cd "$tmp/oxlint" && "$oxlint" --deny-warnings . 2>&1)"; rc=$?
  exits "oxlint has no finding in the copied folders" "$EXIT_DONE"
else
  incomplete "no oxlint; set AGENT_KIT_TEST_NODE_MODULES to run it on the copied folders"
fi

# --- a runner that takes every test file under the root ----------------------------------------------------------------------
# runner_files: a project whose check runs every *.test.* and *.spec.* file; it can run only its own, test/*.test.sh
readonly RUNNER_SCRIPT='set -e
for f in $(find . -type f \( -name "*.test.*" -o -name "*.spec.*" \) -not -path "./node_modules/*"); do
  case "$f" in ./test/*.test.sh) sh "$f" ;; *) echo "this runner cannot run $f" >&2; exit 1 ;; esac
done'
readonly RUN_TESTS='sh run-tests.sh'
readonly VUE_PACKAGE='{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'
vue_files() { put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'; }

for layout in committed private; do
  repo "runner-$layout"; vue_files; put test/app.test.sh 'exit 0'; put run-tests.sh "$RUNNER_SCRIPT"; commit
  adapt_answers "$layout" ".check = \"$RUN_TESTS\""
  yes_ "runner, $layout: green before" sh -c "cd '$P' && $RUN_TESTS"
  adapt
  exits "runner, $layout: adapt" "$EXIT_DONE"
  if [ "$layout" = committed ]; then on_kit_branch "runner, $layout"; adapter="$P/agent-kit.json"; else adapter="$P/private/agent-kit.json"; fi
  run_check "$adapter"; exits "runner, $layout: green after" "$EXIT_DONE"
done

new="$(generator runner <<GEN
mkdir -p src test
printf '%s\n' '$VUE_PACKAGE' >package.json
printf '<template>\n  <h1></h1>\n</template>\n' >src/App.vue
echo 'exit 0' >test/app.test.sh
cat >run-tests.sh <<'RUN'
$RUNNER_SCRIPT
RUN
GEN
)"
answers runner-new "$new" ".check = \"$RUN_TESTS\""
built "runner, new project"
check_passes "runner, new project"
is "new project: no layout.exclude entry for the copied folders" "" \
  "$(key '.layout.exclude // [] | .[].path | select(test("^scripts/(lint|structure)(/|$)"))')"

# --- the formatter -----------------------------------------------------------------------------------------------------------
# ignored LABEL: both folders are in .prettierignore, each once
ignored() {
  local folder
  for folder in "${COPIED[@]}"; do
    is "$1: scripts/$folder is in $IGNORE_FILE once" 1 "$(grep -cE "^/?scripts/$folder/?\$" "$P/$IGNORE_FILE" 2>/dev/null)"
  done
}
# formatted CASE FORMATTER: an existing project whose package.json names the formatter
formatted() { repo "$1"; vue_files; put package.json "{\"name\":\"proj\",\"private\":true,\"devDependencies\":{\"$2\":\"^3.0.0\"}}"; }

formatted prettier prettier; printf '%s' "$OWN_IGNORED" >"$P/$IGNORE_FILE"; commit; adapt_answers committed
sc --answers "$A"
matches "prettier: the plan says so" "$PLAN_WORD" "$out"
adapt
exits "prettier: adapt" "$EXIT_DONE"
matches "prettier: the hand-over says so" "$PLAN_WORD" "$out"
on_kit_branch prettier
ignored prettier
is "prettier: the project's own line stays" 1 "$(grep -cxF "$OWN_IGNORED" "$P/$IGNORE_FILE")"
git -C "$P" checkout -q main; git -C "$P" merge -q kit-setup; git -C "$P" branch -q -D kit-setup; rm -rf "${P:?}/private"
adapt
exits "prettier: adapted again" "$EXIT_DONE"
ignored "prettier, adapted again"

formatted oxfmt oxfmt; commit; adapt_answers committed
adapt
exits "oxfmt: adapt" "$EXIT_DONE"
on_kit_branch oxfmt
ignored oxfmt
yes_ "oxfmt: $IGNORE_FILE is in the kit's commit" in_head "$P" "$IGNORE_FILE"

formatted unseen prettier; commit; adapt_answers private
adapt
exits "private with prettier: adapt" "$EXIT_DONE"
no_ "private: no $IGNORE_FILE is written" test -e "$P/$IGNORE_FILE"

repo unformatted; vue_files; commit; adapt_answers committed
adapt
on_kit_branch unformatted
no_ "no formatter: no $IGNORE_FILE" test -e "$P/$IGNORE_FILE"

newfmt="$(generator formatted <<'GEN'
mkdir -p src test
printf '{"name":"demo-app","private":true,"devDependencies":{"oxfmt":"^0.1.0"},"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf '<template>\n  <h1></h1>\n</template>\n' >src/App.vue
echo 'exit 0' >test/app.test.sh
GEN
)"
answers new-formatted "$newfmt"
built "a new project with oxfmt"
ignored "a new project with oxfmt"
matches "a new project with oxfmt: the hand-over says so" "$PLAN_WORD" "$out"
end_suite "$fails"
