#!/usr/bin/env bash
# /scaffold, adapt mode, a file where the run needs a folder or the other way round, in the way of any path it writes:
# refused before the first write. No branch, no project file, nothing in the index.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly OWN_TEXT='kept by the owner'
# project CASE [LAYOUT]: sets O, a folder outside the project
project() {
  repo "$1"; put src/app.sh 'echo hello'; O="$tmp/outside/$1"; mkdir -p "$O"; adapt_answers "${2:-committed}"
}
outside() { (cd "$O" && find . -type f -exec cksum {} + -o -print) | LC_ALL=C sort; }
# refused LABEL WORD: exit 2, WORD is named, nothing in the project or outside it changed
refused() {
  local before before_outside
  before="$(snapshot)" before_outside="$(outside)"
  adapt
  exits "$1: refused" "$EXIT_REFUSED"
  matches "$1: it names $2" "$2" "$out"
  is "$1: the project is as it was" "$before" "$(snapshot)"
  is "$1: nothing outside the project changed" "$before_outside" "$(outside)"
  no_ "$1: no private/scripts of the run" test -f "$P/private/scripts/structure/check-structure.sh"
}
# goes_through LABEL: the run finishes
goes_through() { adapt; exits "$1" "$EXIT_DONE"; }

# --- a file where a folder is needed, and the other way round ----------------------------------------------------------------
# file_at CASE PATH [LAYOUT]: PATH is a file of the owner's, committed
file_at() {
  project "$1" "${3:-committed}"; put "$2" "$OWN_TEXT"; commit
  refused "$2 is a file" "$2"
}
# folder_at CASE PATH [LAYOUT]: PATH is a folder of the owner's, with a file in it
folder_at() {
  project "$1" "${3:-committed}"; put "$2/own.txt" "$OWN_TEXT"; commit
  refused "$2 is a folder" "$2"
}
pipe_at() {
  project pipe; mkdir "$P/scripts"; put scripts/own.sh 'echo own'; commit; mkfifo "$P/scripts/land.sh"
  adapt
  exits "a named pipe where a script goes: refused" "$EXIT_REFUSED"
  matches "a named pipe: it is named" 'scripts/land\.sh' "$out"
  yes_ "a named pipe: it is still there" test -p "$P/scripts/land.sh"
  no_ "a named pipe: no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
}
own_script() {
  project own-script; put scripts/tracker.sh "$OWN_TEXT"; commit
  goes_through "a script of the owner's where the kit's would go"
  is "the owner's script keeps its text" "$OWN_TEXT" "$(git -C "$P" show kit-setup:scripts/tracker.sh 2>&1)"
}

later scripts-file file_at scripts-file scripts
later lint-file file_at lint-file scripts/lint
later lib-file file_at lib-file scripts/structure/lib
later private-file file_at private-file private/scripts private
later tracker-folder folder_at tracker-folder scripts/tracker.sh
later script-folder folder_at script-folder scripts/lint/code-checks.mjs
later adapter-folder folder_at adapter-folder agent-kit.json
later baseline-folder folder_at baseline-folder structure-baseline.json
later ignore-folder folder_at ignore-folder .gitignore
later pipe pipe_at
later own-script own_script
gather
exit "$fails"
