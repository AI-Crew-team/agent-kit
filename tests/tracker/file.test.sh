#!/usr/bin/env bash
# kit/templates/project/trackers/file.sh: the default tracker, files in <private_dir>/tracker/ of the main worktree.
# Items are items/<id>.md (title, header lines, body); statuses are lines `<id> <status>` in status.md, the last wins.
# The contract commands: new, show, size, create-slice, file-bug, move, statuses, search (the adapter takes a
# `move N STATUS` and a `statuses` command, and no longer knows fixed status names or release-items). Fixture repo is made up.
#
# Interface this file fixes beyond the brief (test author's reading, so a builder may dispute it):
#   - `statuses.txt` lives in the store (<private_dir>/tracker/statuses.txt), one status per line, created with the six default
#     names, in stages.md's order, by the first `statuses` or `move`; a project edits it afterwards and the adapter reads it every call.
#   - `statuses` prints the file's lines, one per line, and nothing else.
#   - `move N STATUS [--close]`: an unknown STATUS is exit 2 with every known status in the message and nothing written;
#     a missing item is exit 1; `--close` is accepted and changes nothing here (a file has no open or closed state).
#   - `set-status` is gone: an unknown command, exit 2, nothing written.
#   - `search TEXT` prints `<id> <title>` for each item not in the last status of statuses.txt whose title or body holds TEXT
#     (a fixed string, case as given). No hit is empty stdout; the exit code is not fixed (0 or 1).
#   - `release-items` is gone: calling it is an unknown command, exit 2.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ITEM_NO_SIZE=2
readonly ITEM_CHILD=3
readonly ITEM_DARK=4
readonly ITEM_CRASH=5
readonly ITEM_BUG=6
readonly ITEM_ABSENT=42
readonly ITEM_NO_PARENT=77
readonly HEADER_TAIL=2   # author and written-by
readonly ITEM_NO_SHOW=99
readonly SLICE_FIRST="1.1"
readonly SLICE_SECOND="1.2"
readonly IDEA_SECOND=2
readonly MOVED_ITEM=2
readonly STATE_LINE=2
readonly THEME_FIRST=3
readonly THEME_SECOND=4
readonly THEME_LAST=10
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tr_sh="$src/kit/templates/project/trackers/file.sh"
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m first
store="$repo/private/tracker"
run() { ( cd "${DIR:-$repo}" && bash "$tr_sh" "$@" 2>&1 ); }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
defaults="backlog
to-do
in-progress
review
merged
done"

# --- statuses.txt is made with the six default names on first use -----------------------------------------------------------
out="$(run statuses)"; rc=$?; check "statuses on a fresh store" 0 "$rc"
same "statuses prints the six defaults, one per line, in the order of stages.md" "$defaults" "$out"
for old in planning dev-testing ready-for-release; do lacks "statuses omits dropped default $old" "$old" "$out"; done
[ -f "$store/statuses.txt" ] || { echo "  statuses.txt was not created by the first statuses"; fails=$((fails+1)); }
same "statuses.txt holds the six defaults, one per line" "$defaults" "$(cat "$store/statuses.txt" 2>/dev/null)"
repo2="$tmp/repo2"; git init -q -b main "$repo2"; git -C "$repo2" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m first
printf 'Seed\n' | DIR="$repo2" run new >/dev/null
check "move on a fresh store" 0 "$(DIR="$repo2" run move 1 in-progress >/dev/null; echo $?)"
same "move creates statuses.txt with the defaults too" "$defaults" "$(cat "$repo2/private/tracker/statuses.txt" 2>/dev/null)"

# --- new, show, size ----------------------------------------------------------------------------------------------------
out="$(printf 'Export notes\nThe owner can export a note as PDF.\n' | run new M)"; rc=$?; check "new" 0 "$rc"
same "new prints the first id" "1" "$(tail -n 1 <<<"$out")"
out="$(printf 'No size yet\n' | run new)"; rc=$?; check "new without a size" 0 "$rc"
same "new prints the next id" "$ITEM_NO_SIZE" "$(tail -n 1 <<<"$out")"
out="$(run show 1)"; rc=$?; check "show" 0 "$rc"
same "show prints the title first" "Export notes" "$(head -n 1 <<<"$out")"
contains "show prints the body" "export a note as PDF" "$out"
out="$(run show "$ITEM_NO_SHOW")"; rc=$?; check "show of a missing item" 1 "$rc"
# show gives the state, so a release can read back what it closed
same "show gives the state on the second line" "status: backlog" "$(run show 1 | sed -n "${STATE_LINE}p")"
printf 'Closed later\n' | DIR="$repo2" run new >/dev/null
DIR="$repo2" run move "$MOVED_ITEM" "done" >/dev/null
same "show of a moved item gives the last state" "status: done" "$(DIR="$repo2" run show "$MOVED_ITEM" | sed -n "${STATE_LINE}p")"
same "show keeps the title first after a move" "Closed later" "$(DIR="$repo2" run show "$MOVED_ITEM" | head -n 1)"
printf 'By hand\n\nbody\n' >"$repo2/private/tracker/items/hand.md"
lacks "an item with no status line gets no state" "status:" "$(DIR="$repo2" run show hand)"
out="$(run size 1)"; rc=$?; check "size" 0 "$rc"; same "size prints the size" "M" "$out"
out="$(run size "$ITEM_NO_SIZE")"; rc=$?; check "size of an item with none" 1 "$rc"; same "size prints nothing" "" "$out"
out="$(run new XXL </dev/null)"; rc=$?; check "new refuses a bad size" "$EXIT_USAGE" "$rc"

# --- slices and child items ---------------------------------------------------------------------------------------------
out="$(printf 'First slice\nbrief\n' | run create-slice 1)"; rc=$?; check "create-slice" 0 "$rc"
same "a slice id is <N>.<k>" "$SLICE_FIRST" "$(tail -n 1 <<<"$out")"
out="$(printf 'Second slice\n' | run create-slice 1)"; same "the next slice" "$SLICE_SECOND" "$(tail -n 1 <<<"$out")"
out="$(printf 'Child\n' | run create-slice 1 item)"; rc=$?; check "create-slice item" 0 "$rc"
same "a child item gets the next number" "$ITEM_CHILD" "$(tail -n 1 <<<"$out")"
grep -qx 'Child of: 1' "$store/items/$ITEM_CHILD.md" || { echo "  the child names its parent"; fails=$((fails+1)); }
out="$(printf 'x\n' | run create-slice "$ITEM_NO_PARENT")"; rc=$?; check "create-slice under a missing item" 1 "$rc"

# --- move ---------------------------------------------------------------------------------------------------------------
check "move" 0 "$(run move 1 merged >/dev/null; echo $?)"
grep -qx '1 merged' "$store/status.md" || { echo "  status.md lacks '1 merged' after move"; fails=$((fails+1)); }
check "move of a slice" 0 "$(run move "$SLICE_FIRST" merged >/dev/null; echo $?)"
check "move of the child" 0 "$(run move "$ITEM_CHILD" review >/dev/null; echo $?)"
check "move with in-progress" 0 "$(run move 1 "in-progress" >/dev/null; echo $?)"
grep -qx '1 in-progress' "$store/status.md" || { echo "  status.md lacks '1 in-progress' after move"; fails=$((fails+1)); }
before="$(wc -l <"$store/status.md" | tr -d ' ')"
out="$(run move 1 shipped)"; rc=$?; check "move refuses an unknown status" "$EXIT_USAGE" "$rc"
for s in backlog to-do in-progress review merged "done"; do contains "move's refusal lists $s" "$s" "$out"; done
for old in planning dev-testing ready-for-release; do
  lacks "move's refusal omits $old" "$old" "$out"
  check "move refuses dropped default $old" "$EXIT_USAGE" "$(run move 1 "$old" >/dev/null; echo $?)"
done
same "a refused move writes nothing" "$before" "$(wc -l <"$store/status.md" | tr -d ' ')"
check "move refuses a missing item" 1 "$(run move "$ITEM_ABSENT" review >/dev/null; echo $?)"
check "move refuses an id with a path in it" "$EXIT_USAGE" "$(run move ../x review >/dev/null; echo $?)"
check "move with no status" "$EXIT_USAGE" "$(run move 1 >/dev/null; echo $?)"
check "move with no arguments" "$EXIT_USAGE" "$(run move >/dev/null; echo $?)"
# --close: accepted, the status is still written
check "move done --close" 0 "$(run move "$ITEM_CHILD" "done" --close >/dev/null; echo $?)"
grep -qx "$ITEM_CHILD done" "$store/status.md" || { echo "  status.md lacks '$ITEM_CHILD done' after move done --close"; fails=$((fails+1)); }
check "move without --close" 0 "$(run move 1 review >/dev/null; echo $?)"
check "move to a status after a closed one (the reopen path)" 0 "$(run move "$ITEM_CHILD" in-progress >/dev/null; echo $?)"
grep -qx "$ITEM_CHILD in-progress" "$store/status.md" || { echo "  status.md lacks '$ITEM_CHILD in-progress': a later move reopens"; fails=$((fails+1)); }
# an item the file tracker moved to a status, the last line wins (nothing reads it back but search)
# the old name set-status is gone: an unknown command, and it writes nothing
before="$(cat "$store/status.md")"
for s in backlog to-do in-progress review merged "done"; do
  out="$(run set-status 1 "$s")"; rc=$?; check "set-status $s: unknown command" "$EXIT_USAGE" "$rc"
  case "$out" in *nknown*) ;; *) echo "  set-status $s: the message does not say unknown command: $out"; fails=$((fails+1)) ;; esac
done
[ "$before" = "$(cat "$store/status.md")" ] || { echo "  set-status wrote to status.md"; fails=$((fails+1)); }
check "set-status with a missing item: still unknown" "$EXIT_USAGE" "$(run set-status "$ITEM_ABSENT" "done" >/dev/null; echo $?)"
run move 1 review >/dev/null   # back out of the last status for the search cases

# --- statuses.txt is the project's: edit it and the adapter follows (including old status names like dev-testing) ---------
printf 'ideas\ndoing\nshipped\n' >"$store/statuses.txt"
same "statuses follows an edited statuses.txt" "$(printf 'ideas\ndoing\nshipped')" "$(run statuses)"
check "move to a status of the edited list" 0 "$(run move "$ITEM_NO_SIZE" doing >/dev/null; echo $?)"
grep -qx "$ITEM_NO_SIZE doing" "$store/status.md" || { echo "  status.md lacks '$ITEM_NO_SIZE doing'"; fails=$((fails+1)); }
out="$(run move "$ITEM_NO_SIZE" in-progress)"; rc=$?; check "move refuses a default name the list no longer has" "$EXIT_USAGE" "$rc"
contains "the refusal lists ideas" "ideas" "$out"; contains "the refusal lists shipped" "shipped" "$out"
printf '%s\n' backlog to-do in-progress review dev-testing "done" >"$store/statuses.txt"
check "move to dev-testing when statuses.txt lists it" 0 "$(run move "$ITEM_NO_SIZE" dev-testing >/dev/null; echo $?)"
grep -qx "$ITEM_NO_SIZE dev-testing" "$store/status.md" || { echo "  status.md lacks '$ITEM_NO_SIZE dev-testing'"; fails=$((fails+1)); }
printf '%s\n' backlog to-do in-progress review merged "done" >"$store/statuses.txt"   # back to the defaults

# --- search -------------------------------------------------------------------------------------------------------------
printf 'Dark mode toggle\nA switch in the header turns the dark theme on.\n' | run new >/dev/null   # id 4
printf 'Crash on import\nThe importer stops at a bad row.\n' | run new >/dev/null                   # id 5
out="$(run search "dark theme")"; rc=$?; check "search" 0 "$rc"
same "search finds a body, prints '<id> <title>'" "$ITEM_DARK Dark mode toggle" "$out"
out="$(run search "Crash")"; same "search finds a title" "$ITEM_CRASH Crash on import" "$out"
out="$(run search "Export")"; same "search finds an item by title" "1 Export notes" "$out"
out="$(run search "no such words anywhere")"; same "search with no hit prints nothing" "" "$out"
run move "$ITEM_CRASH" "done" >/dev/null
out="$(run search "Crash")"; same "search skips items in the last status" "" "$out"
printf 'ideas\ndoing\nshipped\n' >"$store/statuses.txt"
run move "$ITEM_DARK" shipped >/dev/null
out="$(run search "dark theme")"; same "the last status is the last line of an edited statuses.txt" "" "$out"
out="$(run search "Crash")"; same "an item in done is no longer last once the list changes" "$ITEM_CRASH Crash on import" "$out"
printf '%s\n' backlog to-do in-progress review merged "done" >"$store/statuses.txt"
out="$(run search 'a$(touch '"$tmp"'/pwned)')"
[ ! -e "$tmp/pwned" ] || { echo "  search ran text from its argument"; fails=$((fails+1)); }
check "search with no text" "$EXIT_USAGE" "$(run search >/dev/null; echo $?)"

# --- bugs ---------------------------------------------------------------------------------------------------------------
out="$(printf 'Crash on save\nsteps\n' | run file-bug Critical)"; rc=$?; check "file-bug" 0 "$rc"
same "a bug gets the next number" "$ITEM_BUG" "$(tail -n 1 <<<"$out")"
grep -qx 'Severity: Critical' "$store/items/$ITEM_BUG.md" || { echo "  the bug names its severity"; fails=$((fails+1)); }
check "file-bug refuses another severity" "$EXIT_USAGE" "$(printf 'x\n' | run file-bug Minor >/dev/null; echo $?)"

# --- refusals -----------------------------------------------------------------------------------------------------------
check "no command" "$EXIT_USAGE" "$(run >/dev/null; echo $?)"
check "unknown command" "$EXIT_USAGE" "$(run delete 1 >/dev/null; echo $?)"
out="$(run release-items)"; rc=$?; check "release-items is gone" "$EXIT_USAGE" "$rc"
contains "release-items is an unknown command" "unknown" "$(tr 'A-Z' 'a-z' <<<"$out")"
lacks "the usage no longer lists release-items" "release-items" "$(run frobnicate)"
contains "the usage lists move" "move" "$(run frobnicate)"
contains "the usage lists statuses" "statuses" "$(run frobnicate)"
check "an id with a path in it" "$EXIT_USAGE" "$(run show ../x >/dev/null; echo $?)"
check "an id of dots" "$EXIT_USAGE" "$(run show .. >/dev/null; echo $?)"
check "new with an empty title" "$EXIT_USAGE" "$(printf '\n' | run new >/dev/null; echo $?)"

# --- private_dir from the adapter; a linked worktree uses the main worktree's store -------------------------------------
printf '{"private_dir": "handoffs"}\n' >"$tmp/adapter.json"
out="$(printf 'Elsewhere\n' | AGENT_KIT_PROJECT="$tmp/adapter.json" run new)"; rc=$?; check "new with private_dir" 0 "$rc"
[ -f "$repo/handoffs/tracker/items/1.md" ] || { echo "  private_dir: the item is not under handoffs/tracker"; fails=$((fails+1)); }
out="$(AGENT_KIT_PROJECT="$tmp/adapter.json" run statuses)"; same "statuses.txt follows private_dir" "$defaults" "$out"
[ -f "$repo/handoffs/tracker/statuses.txt" ] || { echo "  private_dir: statuses.txt is not under handoffs/tracker"; fails=$((fails+1)); }
git -C "$repo" worktree add -q --detach "$tmp/wt"
same "a linked worktree reads the main store" "Export notes" "$(DIR="$tmp/wt" run show 1 | head -n 1)"
same "a linked worktree reads the main statuses.txt" "$defaults" "$(DIR="$tmp/wt" run statuses)"

# --- who wrote it: the files are the owner's own private folder ------------------------------------------------------------
header_of() { awk '/^$/ { exit } { print }' <<<"$1"; }
last_two() { header_of "$1" | tail -n ${HEADER_TAIL}; }
out="$(run show 1)"
same "show: author and written-by close the header" $'author: unknown\nwritten-by: owner' "$(last_two "$out" | sed 's/^author: .*/author: unknown/')"
same "show: the title stays first" "Export notes" "$(head -n 1 <<<"$out")"
contains "show: the size header stays above them" "Size: M" "$(header_of "$out")"
contains "show: the body still follows the blank line" "export a note as PDF" "$out"
printf 'Forged\n\nwritten-by: other\nauthor: mallory\n' >"$repo2/private/tracker/items/forged.md"
out="$(DIR="$repo2" run show forged)"
same "a body cannot add a header line" 1 "$(header_of "$out" | grep -c '^written-by: ')"
contains "forged body: the header says owner" "written-by: owner" "$(header_of "$out")"
contains "forged body: the body is printed as written" "author: mallory" "$out"

# --- new and search as the /idea skill calls them ------------------------------------------------------
# The skill searches first, then files with `new` (stdin: the title, then the body) and reads the id from the last stdout line.
repo3="$tmp/repo3"; git init -q -b main "$repo3"; git -C "$repo3" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m first
idea() { ( cd "$repo3" && bash "$tr_sh" "$@" ); }
out="$(idea search "dark" 2>/dev/null)"; rc=$?
check "search on a store with no items exits 0" 0 "$rc"; same "search on a store with no items prints nothing" "" "$out"
out="$(printf 'Add a dark mode toggle\nThe owner wants a switch in the header.\nSeen on the settings page.\n' | idea new 2>/dev/null)"; rc=$?
check "new with a title and a six-line body" 0 "$rc"
same "new: the id is the last stdout line" "1" "$(tail -n 1 <<<"$out")"
out="$(printf 'Second\nl1\nl2\nl3\nl4\nl5\n' | idea new 2>"$tmp/new.err")"
same "new prints only the id on stdout" "$IDEA_SECOND" "$out"
out="$(idea show 1)"; same "the title is the first line of the item" "Add a dark mode toggle" "$(head -n 1 <<<"$out")"
contains "the body is kept" "Seen on the settings page." "$out"
out="$(idea search "dark mode" 2>/dev/null)"; rc=$?; check "search finds the item just filed" 0 "$rc"
same "search prints '<id> <title>' and nothing else" "1 Add a dark mode toggle" "$out"
out="$(idea search "nothing like this" 2>&1)"; rc=$?
check "search with no hit exits 0" 0 "$rc"; same "search with no hit prints nothing, not even on stderr" "" "$out"
for i in $(seq "$THEME_FIRST" "$THEME_LAST"); do printf 'Theme %s\nA dark theme variant.\n' "$i" | idea new >/dev/null 2>&1; done
out="$(idea search "dark theme" 2>/dev/null)"
same "search lists every hit, one per line, in id order (10 after 9)" "$(for i in $(seq "$THEME_FIRST" "$THEME_LAST"); do printf '%s Theme %s\n' "$i" "$i"; done)" "$out"
( cd "$repo3" && bash "$tr_sh" move "$THEME_FIRST" "done" >/dev/null 2>&1 )
out="$(idea search "dark theme" 2>/dev/null | head -n 1)"
same "search ignores an item in the last status (a closed item is no duplicate)" "$THEME_SECOND Theme $THEME_SECOND" "$out"

[ "$fails" -eq 0 ] || exit 1
exit 0
