#!/usr/bin/env bash
# /scaffold, adapt mode, refused before the first write: a symbolic link at a path the run writes, a temporary one too, or on
# the way to it, a file where it needs a folder or the other way round, a file of the owner's where the run keeps its own,
# and an ignore rule that covers a file the kit would commit. No branch, no project file, nothing in the index.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly OUTSIDE_TEXT='kept outside the project' OWN_TEXT='kept by the owner'
readonly ANSWERS_FILE=private/scaffold-answers.json STATE_TMP=private/scaffold-state.json.tmp EXCLUDE=.git/info/exclude
readonly EXCLUDE_LINES=(private/ .worktrees/ CLAUDE.local.md)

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
linked_folder() { project folder; ln -s "$O" "$P/scripts"; commit; refused "scripts/ is a link" 'scripts'; }
dangling() { project dangling; mkdir "$P/scripts"; ln -s "$O/land.sh" "$P/scripts/land.sh"; commit; refused "a link at a script" 'scripts/land\.sh'; }
instructions() {
  project instructions; printf '%s\n' "$OUTSIDE_TEXT" >"$O/rules.md"; ln -sf "$O/rules.md" "$P/AGENTS.md"; commit
  refused "AGENTS.md is a link" 'AGENTS\.md'
}
adapter() {
  project adapter; printf '{}\n' >"$O/agent-kit.json"; ln -s "$O/agent-kit.json" "$P/agent-kit.json"; commit
  refused "agent-kit.json is a link" 'agent-kit\.json'
}
below_private() {
  project below private; commit; mkdir -p "$P/private"; ln -s "$O" "$P/private/scripts"
  refused "private/scripts is a link" 'private/scripts'
}
local_instructions() {
  project local private; printf '%s\n' "$OUTSIDE_TEXT" >"$O/local.md"; commit; ln -s "$O/local.md" "$P/CLAUDE.local.md"
  refused "CLAUDE.local.md is a link" 'CLAUDE\.local\.md'
}
private_is_a_link() {
  project whole private; commit; ln -s "$O" "$P/private"
  adapt
  exits "private itself a link: adapt" "$EXIT_DONE"
  yes_ "private itself a link: the kit's files are there" test -f "$O/agent-kit.json"
}
ignored_scripts() {
  project ignored; put .gitignore 'scripts/'; commit
  refused "scripts/ is ignored" 'scripts/'
  matches "scripts/ is ignored: it names the rule's file" '\.gitignore' "$out"
  matches "scripts/ is ignored: it names the other way" '[Pp]rivate' "$out"
}
ignored_baseline() {
  project baseline; put .gitignore '*-baseline.json'; commit
  refused "a baseline is ignored" '[a-z-]+-baseline\.json'
  matches "a baseline is ignored: it names the rule" '\*-baseline\.json' "$out"
}
ignored_private() {
  project ignored-private private; put .gitignore 'scripts/'; commit
  adapt
  exits "scripts/ is ignored, private layout: adapt" "$EXIT_DONE"
}

# --- the temporary files and the state folder --------------------------------------------------------------------------------
# ignoring CASE [LAYOUT]: a project whose private/ git ignores, so that what lies there is no uncommitted change
ignoring() { project "$1" "${2:-committed}"; put .gitignore 'private/'; commit; mkdir -p "$P/private"; }
state_tmp_link() {
  ignoring "tmp-$1" "$1"; printf '%s\n' "$OUTSIDE_TEXT" >"$O/kept"; ln -s "$O/kept" "$P/$STATE_TMP"
  refused "the state's temporary file is a link, $1" 'scaffold-state\.json\.tmp'
}
# owned LABEL CASE FILE: FILE is the owner's and there is no state file: refused, and it keeps its text
owned() {
  ignoring "$2" private; printf '%s\n' "$OWN_TEXT" >"$P/$3"
  refused "$1" "$(basename "$3")"
  is "$1: it keeps its text" "$OWN_TEXT" "$(cat "$P/$3" 2>&1)"
}
# goes_through LABEL: the run finishes
goes_through() { adapt; exits "$1" "$EXIT_DONE"; }
answers_itself() {
  ignoring itself private; cp "$A" "$P/$ANSWERS_FILE"; A="$P/$ANSWERS_FILE"
  goes_through "the answers file passed as answers"
}
answers_same() { ignoring same private; cp "$A" "$P/$ANSWERS_FILE"; goes_through "an answers file with the same content"; }
resumed_tmp() {
  ignoring resumed private
  export SCAFFOLD_FAIL_AFTER=kit-files
  adapt
  unset SCAFFOLD_FAIL_AFTER
  printf '%s\n' "$OWN_TEXT" >"$P/$STATE_TMP"
  goes_through "a resumed run with a left-over temporary file"
}
# --- git's exclude file ------------------------------------------------------------------------------------------------------
# linked_exclude CASE LAYOUT LINE...: the exclude file is a link to a file outside that holds the LINEs
linked_exclude() {
  local name="$1" layout="$2"
  shift; shift
  project "$name" "$layout"; commit
  printf '%s\n' "$OUTSIDE_TEXT" "$@" >"$O/exclude"; ln -sf "$O/exclude" "$P/$EXCLUDE"
}
exclude_link() {
  linked_exclude "exclude-$1" "$1"
  refused "the exclude file is a link, $1" 'exclude'
}
exclude_folder_link() {
  project info-link; commit
  mv "$P/.git/info" "$O/info"; ln -s "$O/info" "$P/.git/info"
  refused "the folder of the exclude file is a link" 'info'
}
exclude_complete() {
  local before
  linked_exclude "full-$1" "$1" "${EXCLUDE_LINES[@]}"; before="$(outside)"
  goes_through "a linked exclude file that needs no line, $1"
  is "a linked exclude file that needs no line, $1: it is as it was" "$before" "$(outside)"
}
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

later folder linked_folder
later dangling dangling
later instructions instructions
later adapter adapter
later below below_private
later local local_instructions
later whole private_is_a_link
later ignored ignored_scripts
later baseline ignored_baseline
later ignored-private ignored_private
later tmp-committed state_tmp_link committed
later tmp-private state_tmp_link private
later owned-answers owned "an answers file of the owner's" owned-answers "$ANSWERS_FILE"
later owned-tmp owned "a temporary state file of the owner's" owned-tmp "$STATE_TMP"
later itself answers_itself
later same answers_same
later resumed resumed_tmp
later exclude-committed exclude_link committed
later exclude-private exclude_link private
later info-link exclude_folder_link
later full-committed exclude_complete committed
later full-private exclude_complete private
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
