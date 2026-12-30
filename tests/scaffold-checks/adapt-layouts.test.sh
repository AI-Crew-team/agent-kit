#!/usr/bin/env bash
# /scaffold, adapt mode, where the files end up matters. Private layout: private/ is only in the main worktree, and the
# check still runs from a linked worktree, on that worktree. Committed layout: a scripts/ folder that the kit's copies
# push over the limit gets those copies, and nothing else, excluded from the structure check.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"

readonly LIMIT=12 VENDORED=vendored COPIED_REASON='copied from agent-kit'
# of the kit's own files, three land in scripts/ itself: land.sh, tracker.sh and code-host.sh
readonly OWN_AT_LIMIT=9 OWN_PAST=10
readonly UTIL=src/shared/util CODE_PROJECT_CHECKS='code-literals vue-template folder-structure'

# numbered FOLDER COUNT STEM SUFFIX LINE: the files STEM1SUFFIX..STEM<COUNT>SUFFIX, each holding LINE
numbered() { local i; for ((i = 1; i <= $2; i++)); do put "$1/$3$i$4" "$5"; done; }
# link_worktree CASE: a linked worktree W of the project
link_worktree() { W="$tmp/ws/$1/linked"; git -C "$P" worktree add -q -b linked "$W" develop >/dev/null 2>&1 || fail "$1: no linked worktree"; }
# check_in DIR: the private adapter's check command, run in DIR; sets out and rc
check_in() { out="$(cd "$1" && bash -c "$(key .check "$P/private/agent-kit.json")" 2>&1)"; rc=$?; }
refuses() { [ "$rc" != "$EXIT_DONE" ] || fail "$1: the check passes; output: $(shown)"; }

# --- private layout: a linked worktree ----------------------------------------------------------------------------------------
repo linked; put package.json '{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'
put src/App.vue '<template>' '  <h1></h1>' '</template>'
numbered "$UTIL" "$LIMIT" part .ts 'export {};'
commit; adapt_answers private
adapt
exits "linked: adapt" "$EXIT_DONE"
link_worktree linked
no_ "linked: the worktree has no private/" test -e "$W/private"
check_in "$P"; exits "linked: the check passes in the main worktree" "$EXIT_DONE"
check_in "$W"; exits "linked: the check passes on a clean linked worktree" "$EXIT_DONE"
no_ "linked: the check wrote no private/ into the worktree" test -e "$W/private"
is "linked: the worktree stays clean" "" "$(git -C "$W" status --porcelain 2>&1)"
printf 'export {};\n' >"$W/$UTIL/extra.ts"; git -C "$W" add -A
check_in "$W"
refuses "linked: a file past the limit in the worktree"
matches "linked: the finding is the worktree's folder" "folder-size.*$UTIL" "$out"
check_in "$P"; exits "linked: the main worktree is not judged by the other one's file" "$EXIT_DONE"
for name in $CODE_PROJECT_CHECKS; do
  out="$("$RUNNER" "$P" --only "$name" --all 2>&1)"; rc=$?
  matches "linked: the project check $name passes" "^ok +$name\$" "$out"
done

# the literals check too: its program and baseline are found, and the worktree's own files are read
repo linked-values; put src/app.py "print($MAGIC)"; put requirements.txt 'requests'; commit; adapt_answers private
adapt
exits "linked values: adapt" "$EXIT_DONE"
link_worktree linked-values
check_in "$W"; exits "linked values: the baselined value passes in the worktree" "$EXIT_DONE"
printf 'print(%s)\n' "$((MAGIC + 1))" >>"$W/src/app.py"
check_in "$W"
refuses "linked values: a new value in the worktree"
matches "linked values: the finding names the file" 'literal.*src/app\.py' "$out"

# --- committed layout: scripts/ and the limit ---------------------------------------------------------------------------------
# added: the files the run copied into scripts/, one per line
added() { git -C "$P" diff --name-only --diff-filter=A main kit-setup -- scripts; }
excluded() { key '.layout.exclude // [] | .[].path'; }
# only_copies LABEL: every exclusion is the kit's copy, and says so
only_copies() {
  local path copied; copied="$(added)"
  is "$1: each exclusion is vendored, copied from the kit" "" \
    "$(key ".layout.exclude // [] | .[] | select(.kind != \"$VENDORED\" or .reason != \"$COPIED_REASON\") | .path")"
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    # a folder counts when the run copied every file in it
    if [ -d "$P/$path" ]; then
      is "$1: every file in the excluded $path was copied" "" "$(git -C "$P" ls-files -- "$path" | grep -vxF -f <(printf '%s\n' "$copied"))"
    else
      grep -qxF -- "$path" <<<"$copied" || fail "$1: the excluded $path is not a file the run copied"
    fi
  done <<<"$(excluded)"
}
own_cases() { cases "$P/$STRUCTURE_BASELINE" | grep -E '^folder-size[a-z-]* scripts ' ; }
# past_limit LABEL COUNT: COUNT more files of the project's own in scripts/ fail the check
past_limit() {
  numbered scripts "$2" more .sh 'echo more'; git -C "$P" add -A
  run_check
  refuses "$1: the project's own files past the limit"
  matches "$1: the finding is scripts/" 'folder-size scripts[: ]' "$out"
}
# filled CASE COUNT: adapt a project whose scripts/ holds COUNT files of its own
filled() {
  repo "$1"; put src/app.sh 'echo hello'; numbered scripts "$2" own .sh 'echo own'; commit; adapt_answers committed
  adapt
  exits "$1: adapt" "$EXIT_DONE"
  on_kit_branch "$1"
}

filled crowded "$OWN_PAST"
[ -n "$(excluded)" ] || fail "crowded: the kit's copies are not excluded"
only_copies crowded
is "crowded: no baseline case for scripts/" "" "$(own_cases)"
check_passes crowded
all_checks_pass crowded "$P"
# own files count as before: up to the limit passes, one more does not
numbered scripts "$((LIMIT - OWN_PAST))" room .sh 'echo room'; git -C "$P" add -A
run_check; exits "crowded: the project's own files up to the limit pass" "$EXIT_DONE"
past_limit crowded 1

# a script of the project under a name the kit also uses is the project's own, not a copy
repo same-name; put src/app.sh 'echo hello'; put scripts/land.sh 'echo our own landing'
numbered scripts "$OWN_PAST" own .sh 'echo own'; commit; adapt_answers committed
adapt
exits "same name: adapt" "$EXIT_DONE"
on_kit_branch "same name"
only_copies "same name"
no_ "same name: the project's own land.sh is not excluded" grep -qxF scripts/land.sh <<<"$(excluded)"
is "same name: no baseline case for scripts/" "" "$(own_cases)"
check_passes "same name"

filled roomy "$OWN_AT_LIMIT"
is "roomy: nothing needs an exclusion" "" "$(excluded)"
check_passes roomy
past_limit roomy 1
exit "$fails"
