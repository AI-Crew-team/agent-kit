#!/usr/bin/env bash
# /scaffold, adapt mode: a command it prints can be pasted into a shell as it is, whatever characters the branch or the
# folder has in its name. A plain name is printed without quotes.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly BACK_BEFORE='go back with ' BACK_AFTER=', delete the branch' SEE='To see the whole change: ' DIFFERS=1
readonly OWN_SCRIPT='echo the owner script' OTHER_USER=somebody-else

# back_on CASE BRANCH: sets back to the command that a refused rerun prints to leave the kit's branch, from BRANCH
back_on() {
  repo "$1"; put src/app.sh 'echo hello'; commit
  git -C "$P" checkout -q -b "$2" 2>/dev/null || git -C "$P" checkout -q "$2"
  adapt_answers committed
  PATH="$(node_dies "$1" "$FIRST_LITERALS"):$PATH" adapt
  put AGENTS.md 'the owner changed it'
  adapt
  exits "$1: the rerun refuses" "$EXIT_REFUSED"
  back="${out#*"$BACK_BEFORE"}"; back="${back%%"$BACK_AFTER"*}"
}
# pasted CASE BRANCH: the printed command leads back to BRANCH
pasted() {
  local back
  back_on "$1" "$2"
  (cd "$P" && USER="$OTHER_USER" bash -c "$back") >/dev/null 2>&1 || fail "$1: the printed command fails: $back"
  is "$1: the printed command leads back to the branch" "$2" "$(git -C "$P" symbolic-ref --short HEAD)"
}
plain() {
  local back
  back_on plain main
  is "a plain branch name is not quoted" 'git checkout main' "$back"
}
# seen CASE LAYOUT: sets see to the diff command of the hand-over, for a script of the owner's that differs a lot
seen() {
  repo "$1"; put src/app.sh 'echo hello'; put scripts/land.sh "$OWN_SCRIPT"; commit
  adapt_answers "$2"
  [ "$2" = committed ] || put private/scripts/land.sh "$OWN_SCRIPT"
  adapt
  exits "$1: adapt" "$EXIT_DONE"
  see="$(grep -F -- "$SEE" <<<"$out")"; see="${see#*"$SEE"}"
}
# paste_diff CASE LAYOUT: the printed command compares the two files
paste_diff() {
  local see code=0
  seen "$1" "$2"
  (cd / && bash -c "$see") >/dev/null 2>&1 || code=$?
  is "$1: the printed diff command finds both files" "$DIFFERS" "$code"
}
plain_diff() {
  local see
  seen plain-diff committed
  case "$see" in "diff -u $P/scripts/land.sh "*) ;; *) fail "a plain path is not quoted: $see" ;; esac
}

# the names hold a dollar sign, which must stay as it is
# shellcheck disable=SC2016
later dollar pasted dollar 'feature/$USER'
later quotes pasted quotes "feature/a;b'c&d"
later plain plain
# shellcheck disable=SC2016
later spaced paste_diff 'a folder $HOME' committed
later spaced-private paste_diff "it's here" private
later plain-diff plain_diff
gather
exit "$fails"
