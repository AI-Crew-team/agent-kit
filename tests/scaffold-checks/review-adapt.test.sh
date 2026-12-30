#!/usr/bin/env bash
# Faults a review found in /scaffold: a private adapt started in a linked worktree writes into the wrong folder; an own check
# that ends in a comment breaks the check command, and one that only mentions a call counts as making it; and a run that
# leaves findings no baseline can hold says "Done", and a second run leaves them out.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly LAST_LINES=20
readonly MERGE_ADVICE='git merge |[Mm]erge it'
readonly DONE_WORD='(^|[^A-Za-z])Done([^A-Za-z]|$)'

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

# --- findings no baseline can hold --------------------------------------------------------------------------------------------
# unsolved LABEL TEXT...: the adapt does not say "Done"; its last lines name each finding and say that the check fails
unsolved() {
  local label="$1" last text; shift
  last="$(tail -n "$LAST_LINES" <<<"$out")"
  no_ "$label: it does not say Done" grep -qE -- "$DONE_WORD" <<<"$out"
  for text in "$@"; do matches "$label: the last lines name $text" "$text" "$last"; done
  matches "$label: the last lines say the check fails" '[Ff]ail' "$last"
}
# again LABEL TEXT...: a second run of an adapted project says them again, and advises the merge only behind them
again() {
  local label="$1" text before; shift
  adapt
  exits "$label, second run" "$EXIT_DONE"
  for text in "$@"; do matches "$label, second run: it names $text" "$text" "$out"; done
  matches "$label, second run: it says the check fails" '[Ff]ail' "$out"
  before="${out%%"$1"*}"
  no_ "$label, second run: no merge is advised before the findings" grep -qE -- "$MERGE_ADVICE" <<<"$before"
}
repo go-tools; put go.mod 'module demo'; put main.go 'package main'; put tools/package.json '{"name":"tools"}'
put tools/gen.py 'pass'; commit; adapt_answers committed '.profile = "go-server"'
adapt
unsolved "a Go project with Python tools" 'tools/package\.json' 'python'
again "a Go project with Python tools" 'tools/package.json' 'python'
# the findings are read from the project, not from a stored text: once solved on the kit's branch, they are gone
on_kit_branch "solved findings"
git -C "$P" rm -q -r tools; git -C "$P" commit -q -m 'chore: remove the tools'
adapt
exits "solved findings, second run" "$EXIT_DONE"
no_ "solved findings, second run: the removed tools are not named" grep -qF 'tools/package.json' <<<"$out"
no_ "solved findings, second run: it does not say the check fails" grep -qE -- 'check fails' <<<"$out"

repo go-private; put go.mod 'module demo'; put main.go 'package main'; put tools/package.json '{"name":"tools"}'
put tools/gen.py 'pass'; commit; adapt_answers private '.profile = "go-server"'
adapt
unsolved "private, a Go project with Python tools" 'tools/package\.json' 'python'
again "private, a Go project with Python tools" 'tools/package.json' 'python'

# --- the request that adopts the checks ---------------------------------------------------------------------------------------
# it changes agent-kit.json, so a person merges it, also where the hourly merge is on
readonly PERSON_MERGES='[Pp]erson[a-z ]* merges|[Mm]erged by a person'
for merge in on off; do
  repo "adopting-$merge"; put src/app.sh 'echo hello'; commit
  adapt_answers committed ".code_host = \"github\" | .auto_merge = \"$merge\""
  adapt
  exits "adopting, hourly merge $merge: adapt" "$EXIT_DONE"
  matches "adopting, hourly merge $merge: the hand-over says a person merges it" "$PERSON_MERGES" "$out"
done

repo outside; put web/package.json '{"name":"web","private":true}'; put web/src/main.js 'export {};'
put server/pyproject.toml '[project]'; put server/src/demo/app.py 'pass'; put tools/gen.py 'pass'
put agent-kit.json '{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'; commit; adapt_answers committed
adapt
unsolved "source outside the parts" 'tools' 'outside'
exit "$fails"
