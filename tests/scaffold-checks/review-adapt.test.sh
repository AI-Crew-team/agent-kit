#!/usr/bin/env bash
# Faults a review found in /scaffold: a private adapt started in a linked worktree writes into the wrong folder; an own check
# that ends in a comment breaks the check command; and a run that leaves findings no baseline can hold says "Done".
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly LAST_LINES=20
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

# --- findings no baseline can hold --------------------------------------------------------------------------------------------
# unsolved LABEL TEXT...: the adapt does not say "Done"; its last lines name each finding and say that the check fails
unsolved() {
  local label="$1" last text; shift
  last="$(tail -n "$LAST_LINES" <<<"$out")"
  no_ "$label: it does not say Done" grep -qE -- "$DONE_WORD" <<<"$out"
  for text in "$@"; do matches "$label: the last lines name $text" "$text" "$last"; done
  matches "$label: the last lines say the check fails" '[Ff]ail' "$last"
}
repo go-tools; put go.mod 'module demo'; put main.go 'package main'; put tools/package.json '{"name":"tools"}'
put tools/gen.py 'pass'; commit; adapt_answers committed '.profile = "go-server"'
adapt
unsolved "a Go project with Python tools" 'tools/package\.json' 'python'

repo outside; put web/package.json '{"name":"web","private":true}'; put web/src/main.js 'export {};'
put server/pyproject.toml '[project]'; put server/src/demo/app.py 'pass'; put tools/gen.py 'pass'
put agent-kit.json '{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'; commit; adapt_answers committed
adapt
unsolved "source outside the parts" 'tools' 'outside'
exit "$fails"
