#!/usr/bin/env bash
# Faults a review found in /scaffold: a private adapt started in a linked worktree writes into the wrong folder, an own check
# that ends in a comment breaks the check command, and one that only mentions a call counts as making it.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"

# --- private layout, started in a linked worktree ----------------------------------------------------------------------------
repo linked; put src/app.sh 'echo hello'; commit
main="$P" wt="$tmp/ws/linked/linked"
git -C "$main" worktree add -q -b linked "$wt" develop >/dev/null 2>&1 || fail "linked: no linked worktree"
P="$wt"; adapt_answers private
adapt
exits "private adapt in a linked worktree" "$EXIT_REFUSED"
matches "it names the main worktree" "$main([^A-Za-z0-9/_-]|\$)" "$out"
for folder in "$main" "$wt"; do
  no_ "nothing written: no $folder/private" test -e "$folder/private"
  no_ "nothing written: no $folder/CLAUDE.local.md" test -e "$folder/CLAUDE.local.md"
  is "nothing written: $folder is clean" "" "$(git -C "$folder" status --porcelain 2>&1)"
done
no_ "nothing written: private/ is not ignored yet" grep -qxF private/ "$main/.git/info/exclude"

# --- an own check that ends in a comment -------------------------------------------------------------------------------------
readonly NEEDS_OK='test -f ok.txt # the project needs this file'
for layout in committed private; do
  repo "comment-$layout"; put src/app.sh 'echo hello'; put ok.txt 'ok'; commit
  adapt_answers "$layout" ".check = \"$NEEDS_OK\""
  adapt
  exits "comment, $layout: adapt" "$EXIT_DONE"
  if [ "$layout" = committed ]; then on_kit_branch "comment, $layout"; adapter="$P/agent-kit.json"; else adapter="$P/private/agent-kit.json"; fi
  run_check "$adapter"; exits "comment, $layout: the check passes" "$EXIT_DONE"
  rm "$P/ok.txt"
  run_check "$adapter"
  [ "$rc" != "$EXIT_DONE" ] || fail "comment, $layout: the own check's failure is lost"
done
new="$(generator comment <<'GEN'
mkdir -p src test
echo 'echo hello' >src/app.sh
echo 'exit 0' >test/app.test.sh
GEN
)"
answers comment-new "$new" '.check = "sh test/app.test.sh # the suite"'
built "comment, new project"
check_passes "comment, new project"

# --- an own check that only mentions a call ----------------------------------------------------------------------------------
# mentioned LABEL OWN_CHECK pile|literal WANTED: adapt adds the call itself (WANTED is in the check command), so a later
# finding fails the check
mentioned() {
  local i
  repo "$1"; put src/app.sh 'echo hello'; put src/app.py 'pass'; commit
  adapt_answers committed ".check = $(jq -n --arg c "$2" '$c')"
  adapt
  exits "$1: adapt" "$EXIT_DONE"
  on_kit_branch "$1"
  matches "$1: adapt adds the call" "$4" "$(check_line)"
  run_check; exits "$1: the check passes before the finding" "$EXIT_DONE"
  if [ "$3" = pile ]; then for ((i = 1; i <= PILE; i++)); do put "src/pile/f$i.py" 'pass'; done
  else put src/app.py "send(\"$MAGIC\")"; fi
  git -C "$P" add -A
  run_check
  [ "$rc" != "$EXIT_DONE" ] || fail "$1: the check passes with a finding; it is: $(check_line)"
}
readonly ADDED_STRUCTURE="^$STRUCTURE_CALL && " ADDED_LITERALS='code-checks\.mjs literals \. && '
mentioned in-a-comment "true # $STRUCTURE_CALL" pile "$ADDED_STRUCTURE"
mentioned echoed "echo $STRUCTURE_CALL" pile "$ADDED_STRUCTURE"
mentioned updating "$STRUCTURE_CALL --update-baseline" pile "$ADDED_STRUCTURE"
mentioned failure-lost "$STRUCTURE_CALL || true" pile "$ADDED_STRUCTURE"
mentioned not-reached "true || $STRUCTURE_CALL" pile "$ADDED_STRUCTURE"
mentioned literals-not-reached 'true || node scripts/lint/code-checks.mjs literals .' literal "$ADDED_LITERALS"
mentioned literals-comment 'true # node scripts/lint/code-checks.mjs literals .' literal "$ADDED_LITERALS"
mentioned literals-echoed 'echo node scripts/lint/code-checks.mjs literals .' literal "$ADDED_LITERALS"

exit "$fails"
