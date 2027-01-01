#!/usr/bin/env bash
# trackers/template.sh: a stub tracker adapter to fill in for your project's tracker. Copy it into your project, replace each
# command's body, and point the `tracker.*` keys in agent-kit.json at it (`bash scripts/tracker.sh show <N>`). The contract
# is `project-adapter.md`. Until a command is filled in, it exits 2 and says it is not set up. An example filled in over
# one tracker: `github.sh` next to this file. The kit's default, kept in files: `file.sh`.
#
# Commands (N is the item id: any string of letters, digits, `.`, `_` and `-`)
#   new [SIZE]        for the owner. stdin: the title on the first line, then the body. File an item with status backlog, and
#                     the size when SIZE (XS S M L XL) is given. Print the new id on the last line of stdout. Exit 2, creating
#                     nothing, for an empty title or a size outside the five.
#   show N            print the item: its title on the first line (one line, no newline inside it), header lines, a blank line,
#                     then the body. The last two header lines are `author: <name or unknown>` and
#                     `written-by: owner|other|unknown`. `owner` only when the tracker shows that the signed-in account wrote the
#                     current title and body; `unknown` when edits by others cannot be ruled out. Without the two lines the
#                     item counts as `unknown`. Exit non-zero when it is not found.
#   size N            print one of XS S M L XL. Exit 1, printing nothing, when the item has no size.
#   create-slice N    stdin: the slice's title on the first line, then its brief. Create it under item N as a sub-task where the
#                     tracker has sub-tasks, else as a separate item marked as a slice (a label where there are labels). Print
#                     the new slice's id on the last line of stdout.
#   create-slice N item  the same for a child item of an XL: not marked as a slice.
#   children N        print one line per subtask of N, as `create-slice` makes them, in the tracker's order:
#                     `<id>\t<open|closed>\t<blocker ids, comma separated, or ->\t<title>`. Every page, never a silent cut; a
#                     closed subtask stays in the list, a blocker that is no sibling is printed too, and tabs and newlines in
#                     a title become a space. Exit 0 and print nothing when there is none; exit 1 when N is not found.
#   file-bug SEV      SEV is Bug or Critical. stdin: the title on the first line, then the description. Print the new id on the
#                     last line of stdout.
#   move N STATUS [--close]
#                     STATUS is one of the tracker's own statuses, as `statuses` prints them. Exit 2, changing nothing and
#                     listing the known ones, for an unknown status. With `--close`, also close N on a tracker whose items are
#                     open or closed; without it, reopen a closed N, so status and state never disagree. A tracker without that
#                     state ignores `--close`. It may refuse `--close` (exit 1, naming the child, changing nothing) while a child
#                     of N is open.
#   statuses          print the tracker's own statuses, one per line.
#   search TEXT       optional. Print one `<id> <title>` line for each open item whose title or body holds TEXT. Nothing when
#                     there is none.
#   check [LAST]      optional. Print one line for each disagreement: an open item in LAST (the status that ends an item,
#                     default the last of `statuses`), an item closed as completed in another status, an open child under a
#                     closed parent, a slice out of step with its parent from review on. Exit 1 when it prints any, 0 and
#                     nothing otherwise.
#   write-spec N      optional. stdin: the spec. Store it on item N. Without it the spec stays in the file the project's
#                     `AGENTS.md` names.
#
# Exit codes
#   0  done.
#   1  `size`: the item has no size. Or the tracker refused or failed.
#   2  it could not decide: no command or an unknown one, or a command that is not filled in yet.
#
# Never
#   Deletes an item. Puts text from stdin or an argument into a shell command.
set -eu

readonly EXIT_USAGE=2
readonly CMD_NEW="new"
readonly CMD_SHOW="show"
readonly CMD_SIZE="size"
readonly CMD_CREATE_SLICE="create-slice"
readonly CMD_FILE_BUG="file-bug"
readonly CMD_CHILDREN="children"
readonly CMD_MOVE="move"
readonly CMD_STATUSES="statuses"
readonly CMD_SEARCH="search"
readonly CMD_CHECK="check"
readonly CMD_WRITE_SPEC="write-spec"

die() { echo "tracker template.sh: $1" >&2; exit "$EXIT_USAGE"; }

not_set_up() { die "$1 is not set up: fill it in in $0"; }

case "${1:-}" in
  "$CMD_NEW") not_set_up "$CMD_NEW" ;;
  "$CMD_SHOW") not_set_up "$CMD_SHOW" ;;
  "$CMD_SIZE") not_set_up "$CMD_SIZE" ;;
  "$CMD_CREATE_SLICE") not_set_up "$CMD_CREATE_SLICE" ;;
  "$CMD_CHILDREN") not_set_up "$CMD_CHILDREN" ;;
  "$CMD_FILE_BUG") not_set_up "$CMD_FILE_BUG" ;;
  "$CMD_MOVE") not_set_up "$CMD_MOVE" ;;
  "$CMD_STATUSES") not_set_up "$CMD_STATUSES" ;;
  "$CMD_SEARCH") not_set_up "$CMD_SEARCH" ;;
  "$CMD_CHECK") not_set_up "$CMD_CHECK" ;;
  "$CMD_WRITE_SPEC") not_set_up "$CMD_WRITE_SPEC" ;;
  '') die "usage: template.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | search TEXT | check [LAST] | write-spec N" ;;
  *) die "unknown command (usage: template.sh new | show | size | create-slice | children | file-bug | move | statuses | search | check | write-spec)" ;;
esac
