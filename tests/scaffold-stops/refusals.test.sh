#!/usr/bin/env bash
# /scaffold, adapt mode, refused before the first write: a symbolic link at a file the run writes or on the way to it, and
# an ignore rule that covers a file the kit would commit. No branch, no project file, nothing in the index.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly OUTSIDE_TEXT='kept outside the project'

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
gather
exit "$fails"
