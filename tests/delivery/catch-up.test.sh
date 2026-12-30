#!/usr/bin/env bash
# kit/bin/landing/catch-up TARGET: lands a work branch in one step: merge TARGET in (never a rebase), lock, run only the checks the
# ledger lacks, land, then clean up the session's worktree and processes. Fixture repos, branches, items and processes
# are made up; the processes are `sleep 4242`, started here and stopped here by PID; the background catch-ups are
# started here and waited for by PID.
source "$(dirname "$0")/../lib/lib.sh"
readonly HASH='#'
readonly EXIT_USAGE=2 EXIT_CONFLICT=3 EXIT_LOCK_BUSY=4 MAC_BASH_MAJOR=3 SLEEP_SECONDS=4242 ARGS_SKIP=2
readonly WAIT_TRIES=60 WAIT_POLL=0.1 WAIT_POLLS_PER_SECOND=10 FINISH_POLL=0.2 FINISH_POLLS_PER_SECOND=5 POLL_TRIES=100 FINISH_SECONDS=60
readonly LOCK_WAIT_SHORT=2 LOCK_WAIT_LONG=5 MOVES_UNLIMITED=99 INDEX_LOCK_PAUSE=1.5
readonly WANT_MERGE_WORDS=3 ONE_PARENT_WORDS=2 WANT_CHECK_RUNS_AFTER_MOVE=2 WANT_ATTEMPTS=3 MAIN_FILE_LINES=12 BULK_FILES=30
readonly SYNC_POLLS=600 SYNC_POLL=0.02 EXIT_WAIT_SECONDS=60 LOCK_EXIT_WAIT_SECONDS=20 GROUP_GONE_SECONDS=30 SHOWN_PIDS=3 SHOWN_LINES=5
readonly MODE_PLAIN=100644 MODE_EXEC=100755 MODE_LINK=120000 MODE_GITLINK=160000
readonly ITEM_MAIN=7 ITEM_OTHER=8 ITEM_KEEP=9 ITEM_RELEASED_A=5 ITEM_RELEASED_B=6 ITEM_SECOND=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
pids="$tmp/pids"; : >"$pids"
cleanup() {
  local p cmd
  for p in $(cat "$pids" 2>/dev/null); do
    cmd="$(ps -o command= -p "$p" 2>/dev/null)"
    case "$cmd" in *"sleep $SLEEP_SECONDS"* | *catch-up*) kill -KILL "$p" 2>/dev/null ;; esac
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
# This machine lets every scan remove finished worktrees; without the setting they are only listed (docs/new-machine.md).
export AGENT_KIT_SETTINGS="$tmp/settings.json"; echo '{"remove_finished_worktrees": "all"}' >"$AGENT_KIT_SETTINGS"
# What a removal could lose is held (kit/bin/stages/held), in a made-up folder here, never in the owner's.
export AGENT_KIT_HELD="$tmp/held"
source "$src/tests/lib/held-lib.sh"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LAND_LOCK_WAIT AGENT_KIT_CATCH_UP AGENT_KIT_LEDGER_NOW
export AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl"
cuc="$src/kit/bin/landing/catch-up"; clc="$src/kit/bin/checks/check-ledger"; lrc="$src/kit/bin/landing/landed-refs"
# The kit must work with macOS bash 3.2 (empty arrays under set -u): make "env bash" mean /bin/bash when it is 3.2.
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo=""
g() { git -C "$repo" "$@"; }
cu() { ( cd "${DIR:-$repo}" && "$cuc" "$@" 2>&1 ); }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || { echo "  $1: $2 is missing"; fails=$((fails+1)); }; }
absent() { [ ! -e "$2" ] || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
isanc() { g merge-base --is-ancestor "$2" "$3" 2>/dev/null || { echo "  $1: $2 is not in $3"; fails=$((fails+1)); }; }
notanc() { ! g merge-base --is-ancestor "$2" "$3" 2>/dev/null || { echo "  $1: $2 is in $3"; fails=$((fails+1)); }; }
branch_kept() { g show-ref -q --verify "refs/heads/$2" || { echo "  $1: branch $2 is gone"; fails=$((fails+1)); }; }
lock() { echo "$repo/.git/agent-kit/land.lock"; }
nowt() { same "$1: only the main folder is left" 1 "$(g worktree list | wc -l | tr -d ' ')"; }
adapter() { printf '%s\n' "$1" >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"; }
noadapter() { unset AGENT_KIT_PROJECT; }
# In `<main folder>.worktrees/`, where sessions make them: sweep takes no other.
wt() { echo "$repo.worktrees/wt$1"; }
# mkrepo NAME: develop is the target, checked out in the main folder.
mkrepo() {
  repo="$tmp/$1"; git init -q -b develop "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  printf 'a1\na2\na3\na4\na5\n' >"$repo/a.txt"; echo b >"$repo/b.txt"
  g add -A; g commit -q -m C0
}
# work ID: branch feature/ID-x from develop, a worktree for it and one commit of work-ID.txt.
work() {
  local id="$1" b="feature/$1-x" w; w="$(wt "$1")"
  g branch "$b" develop; g worktree add -q "$w" "$b"
  echo "work $id" >"$w/work-$id.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "work $id"
}
advance() { echo "$2" >"$repo/$1"; g add -A; g commit -q -m "advance $1"; }   # a commit on develop, from the main folder
spawn() { local p; p="$(sh -c "sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; echo "$p" >>"$pids"; echo "$p"; }
alive() { kill -0 "$1" 2>/dev/null; }
wait_gone() { local i; for i in $(seq 1 "$WAIT_TRIES"); do alive "$1" || return 0; sleep "$WAIT_POLL"; done; return 1; }
lstart_of() { LC_ALL=C ps -o lstart= -p "$1" | sed 's/^ *//; s/ *$//'; }
record() {   # record ITEM PID LABEL: a row of started.tsv, written by hand
  mkdir -p "$repo/.git/agent-kit"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$(lstart_of "$2")" "$3" "$(date +%s)" >>"$repo/.git/agent-kit/started.tsv"
}
hold_lock() {   # a lock held by a live process; its PID is in $holder
  holder="$(spawn)"; mkdir -p "$(lock)"
  printf '%s\t%s\n' "$holder" "$(lstart_of "$holder")" >"$(lock)/holder"
}
running() { local s; s="$(ps -o stat= -p "$1" 2>/dev/null)"; [ -n "$s" ] && [ "${s#Z}" = "$s" ]; }
# bg OUTFILE DIR ARGS...: starts catch-up in DIR in the background (its own PID, so it can be waited for and, when hung, killed).
bg() {
  local o="$1" d="$2"; shift "$ARGS_SKIP"
  ( cd "$d" && exec "$cuc" "$@" ) >"$o" 2>&1 &
  bgpid=$!; echo "$bgpid" >>"$pids"
}
# finish PID SECS: waits up to SECS for the background tool; a hung one is killed by PID and counted. Sets bgrc.
finish() {
  local i
  for i in $(seq 1 $(( $2 * FINISH_POLLS_PER_SECOND ))); do running "$1" || break; sleep "$FINISH_POLL"; done
  if running "$1"; then kill -KILL "$1" 2>/dev/null; echo "  background catch-up $1 hung"; fails=$((fails+1)); fi
  wait "$1" 2>/dev/null; bgrc=$?
}
poll() { local i; for i in $(seq 1 "$POLL_TRIES"); do eval "$1" && return 0; sleep "$FINISH_POLL"; done; echo "  gave up waiting for: $1"; fails=$((fails+1)); return 1; }
mkland() {   # mkland FILE: the project's land command: logs what it was given, then merges --no-ff with a Refs trailer in the main folder
  cat >"$1" <<EOF
echo "catchup=\${AGENT_KIT_CATCH_UP:-unset} cwd=\$(pwd)" >>"$tmp/land-log"
[ ! -f "$tmp/land-block" ] || { echo LAND-NOT-YET; exit 1; }
b=\$(git rev-parse --abbrev-ref HEAD); n=\${b#*/}; n=\${n%%-*}
git -C "$repo" merge --no-ff -q -m "Merge \$b into develop (item \$n)" -m "Refs: #\$n" "\$b"
EOF
}
trailer() { g log -1 --format='%(trailers:key=Refs,valueonly)' "$1" | sed '/^$/d'; }
tree_of() { g rev-parse "$1^{tree}"; }
# msgfile ITEM: a landing message for the item (title, body, Refs trailer) in a file; prints its path.
idsuffix() { case "$1" in *[!0-9]*) echo "($1)" ;; *) echo "(#$1)" ;; esac; }   # the landing title ends with the task id
msgfile() {
  local f="$tmp/msg-$1" r
  case "$1" in *[!0-9]*) r="Refs: $1" ;; *) r="Refs: #$1" ;; esac
  printf 'feat: item %s %s\n\nWhat was done for item %s.\n\n%s\n' "$1" "$(idsuffix "$1")" "$1" "$r" >"$f"; echo "$f"
}
sq_args() { SQ=(--item "$1" --land squash --message-file "$(msgfile "$1")"); }   # sq_args ITEM: sets the array SQ
# landed MODE TAG BRANCH: BRANCH landed in develop. ff: its head is in develop. squash: develop's tip has one parent and BRANCH's tree.
landed() {
  if [ "$1" = ff ]; then isanc "$2" "$3" develop; return; fi
  same "$2: develop's tip has one parent" "$ONE_PARENT_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
  same "$2: develop's tip has the branch's tree" "$(tree_of "$3")" "$(tree_of develop)"
}

# --- help, usage errors and refusals ------------------------------------------------------------------------------------------
mkrepo r0; work 1; advance d1.txt one
out="$(cu --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help names the tool" "catch-up" "$out"
out="$(cu -h)"; rc=$?; check "-h" 0 "$rc"
w="$(wt 1)"; before_dev="$(g rev-parse develop)"; before_wt="$(git -C "$w" rev-parse HEAD)"
out="$(DIR="$w" cu)"; rc=$?; check "no target" "$EXIT_USAGE" "$rc"
out="$(DIR="$w" cu develop --bogus)"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"
out="$(DIR="$w" cu develop --land bogus)"; rc=$?; check "unknown --land mode" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" cu develop)"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
out="$(DIR="$w" cu no-such-branch)"; rc=$?; check "TARGET is not a branch" "$EXIT_USAGE" "$rc"
out="$(DIR="$w" cu "$(g rev-parse develop)")"; rc=$?; check "TARGET is a sha, not a local branch" "$EXIT_USAGE" "$rc"
out="$(cu develop)"; rc=$?; check "run on TARGET itself" "$EXIT_USAGE" "$rc"
echo scratch >"$w/scratch.txt"
out="$(DIR="$w" cu develop)"; rc=$?; check "dirty work worktree (untracked file)" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  dirty work worktree: no reason printed"; fails=$((fails+1)); }
rm "$w/scratch.txt"
echo more >>"$w/work-1.txt"
out="$(DIR="$w" cu develop)"; rc=$?; check "dirty work worktree (modified file)" "$EXIT_USAGE" "$rc"
git -C "$w" checkout -q -- work-1.txt
same "refusals left develop alone" "$before_dev" "$(g rev-parse develop)"
same "refusals left the work branch alone" "$before_wt" "$(git -C "$w" rev-parse HEAD)"
! git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || { echo "  a refusal started a merge"; fails=$((fails+1)); }
git -C "$w" checkout -q --detach
out="$(DIR="$w" cu develop)"; rc=$?; check "detached HEAD, no branch" "$EXIT_USAGE" "$rc"
absent "no lock left by the refusals" "$(lock)"

# --- clean catch-up: merge, fast-forward land, no agent-kit.json ----------------------------------------------------------------
noadapter
mkrepo r1; work "$ITEM_MAIN"; advance d1.txt one
w="$(wt $ITEM_MAIN)"; orig="$(git -C "$w" rev-parse HEAD)"
out="$(DIR="$w" cu develop)"; rc=$?; check "clean catch-up" 0 "$rc"
contains "landed line" "catch-up: landed feature/${ITEM_MAIN}-x into develop at " "$out"
same "develop is the work branch's head" "$(g rev-parse feature/${ITEM_MAIN}-x)" "$(g rev-parse develop)"
isanc "the work commit is kept, not rebased" "$orig" develop
same "develop's head is a merge of the target into the branch" "$WANT_MERGE_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
exists "main folder: the landed file" "$repo/work-${ITEM_MAIN}.txt"; exists "main folder: the target's file" "$repo/d1.txt"
same "main folder is clean" "" "$(g status --porcelain)"
absent "the work worktree is removed" "$w"; branch_kept "after the landing" feature/${ITEM_MAIN}-x; nowt "after the landing"
contains "Cleaned line" "Cleaned:" "$out"
absent "the lock is released" "$(lock)"
# the target has not moved: nothing to merge
work "$ITEM_OTHER"
out="$(DIR="$(wt $ITEM_OTHER)" cu develop)"; rc=$?; check "target not moved" 0 "$rc"
contains "says the branch already has the target" "catch-up: feature/${ITEM_OTHER}-x already contains develop" "$out"
isanc "landed without a merge commit" feature/${ITEM_OTHER}-x develop
same "ff: develop is the branch head" "$(g rev-parse feature/${ITEM_OTHER}-x)" "$(g rev-parse develop)"
# --keep-worktree
work "$ITEM_KEEP"; advance d2.txt two
out="$(DIR="$(wt $ITEM_KEEP)" cu develop --keep-worktree)"; rc=$?; check "--keep-worktree" 0 "$rc"
exists "the worktree stays" "$(wt $ITEM_KEEP)"; isanc "landed" feature/${ITEM_KEEP}-x develop

# --- the target is not checked out anywhere / in another clean worktree -------------------------------------------------------------
mkrepo r1b; g checkout -q -b trunk; g branch -q -f develop trunk; work "$ITEM_MAIN"; g worktree add -q "$tmp/r1b-int" develop
# main folder is on trunk; develop is checked out in the integration worktree, which is clean
advance_int() { echo "$2" >"$tmp/r1b-int/$1"; git -C "$tmp/r1b-int" add -A; git -C "$tmp/r1b-int" commit -q -m "advance $1"; }
advance_int d1.txt one
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "target checked out in another clean worktree" 0 "$rc"
same "develop moved" "$(g rev-parse feature/${ITEM_MAIN}-x)" "$(g rev-parse develop)"
exists "the other worktree follows: landed file" "$tmp/r1b-int/work-${ITEM_MAIN}.txt"
same "the other worktree is clean" "" "$(git -C "$tmp/r1b-int" status --porcelain)"
same "the main folder (on trunk) is untouched" "" "$(g status --porcelain)"
mkrepo r1c; g checkout -q -b trunk; work "$ITEM_MAIN"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "target checked out nowhere" 0 "$rc"
same "develop moved" "$(g rev-parse feature/${ITEM_MAIN}-x)" "$(g rev-parse develop)"
same "the main folder (on trunk) is untouched" "" "$(g status --porcelain)"; same "trunk did not move" "$(g rev-parse HEAD)" "$(g rev-parse trunk)"

# --- conflict: the merge stays in progress, exit 3; test files are marked -----------------------------------------------------------------
mkrepo r2
mkdir -p "$repo/tests"; printf 'one\ntwo\nthree\n' >"$repo/tests/x.test.js"
printf '{"test_paths": ["tests/**", "**/*.test.*"]}\n' >"$repo/agent-kit.json"
g add -A; g commit -q -m "C1: a test file and the adapter"
work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
perl -pi -e 's/^a2$/a2-work/' "$w/a.txt"; perl -pi -e 's/^two$/two-work/' "$w/tests/x.test.js"; git -C "$w" commit -q -am "work edits"
perl -pi -e 's/^a2$/a2-dev/' "$repo/a.txt"; perl -pi -e 's/^two$/two-dev/' "$repo/tests/x.test.js"; g commit -q -am "dev edits"
dev_before="$(g rev-parse develop)"
out="$(DIR="$w" cu develop)"; rc=$?; check "conflict" "$EXIT_CONFLICT" "$rc"
contains "conflict line for a source file" "conflict: a.txt" "$out"
contains "conflict line for a test file, marked" "conflict: tests/x.test.js (test file)" "$out"
lacks "a source file is not marked as a test file" "a.txt (test file)" "$out"
git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || { echo "  conflict: no merge in progress"; fails=$((fails+1)); }
same "develop did not move" "$dev_before" "$(g rev-parse develop)"
absent "no lock is held while the session resolves" "$(lock)"
exists "the worktree stays" "$w"
out="$(DIR="$w" cu develop)"; rc=$?; check "rerun with the merge unresolved" "$EXIT_CONFLICT" "$rc"
contains "same conflict line again" "conflict: a.txt" "$out"; contains "and the test file again" "conflict: tests/x.test.js (test file)" "$out"
printf 'a1\nresolved\na3\na4\na5\n' >"$w/a.txt"; printf 'one\nresolved\nthree\n' >"$w/tests/x.test.js"
git -C "$w" add -A; git -C "$w" commit -q --no-edit
out="$(DIR="$w" cu develop)"; rc=$?; check "rerun after the conflict is resolved" 0 "$rc"
same "the resolution landed" "resolved" "$(g show develop:a.txt | sed -n 2p)"
absent "the worktree is removed after the landing" "$w"

# --- two lands at once: both land, whatever the order ---------------------------------------------------------------------------------
mkrepo r3; work 1; work "$ITEM_SECOND"; advance d1.txt one
export AGENT_KIT_LAND_LOCK_WAIT=60
bg "$tmp/o1" "$(wt 1)" develop; p1="$bgpid"; bg "$tmp/o2" "$(wt $ITEM_SECOND)" develop; p2="$bgpid"
finish "$p1" "$FINISH_SECONDS"; rc1=$bgrc; finish "$p2" "$FINISH_SECONDS"; rc2=$bgrc
check "concurrent land 1" 0 "$rc1"; check "concurrent land 2" 0 "$rc2"
isanc "both landed: branch 1" feature/1-x develop; isanc "both landed: branch 2" feature/${ITEM_SECOND}-x develop
same "main folder is clean after two lands" "" "$(g status --porcelain)"
exists "main folder: file of 1" "$repo/work-1.txt"; exists "main folder: file of 2" "$repo/work-2.txt"
absent "the lock is released" "$(lock)"
unset AGENT_KIT_LAND_LOCK_WAIT

# the same, deterministic: a live holder keeps the lock; the target moves meanwhile; the lock is released
mkrepo r3b; work 1; advance d1.txt one
export AGENT_KIT_LAND_LOCK_WAIT=60
hold_lock
bg "$tmp/o1" "$(wt 1)" develop
poll "[ \"\$(git -C '$(wt 1)' rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')\" = $WANT_MERGE_WORDS ]"   # the merge is done; catch-up waits for the lock
advance d2.txt two
kill "$holder" 2>/dev/null; rm -rf "$(lock)"
finish "$bgpid" "$FINISH_SECONDS"; check "land after the target moved while waiting" 0 "$bgrc"
contains "says the target moved" "catch-up: develop moved; attempt 2 of 3" "$(cat "$tmp/o1")"
isanc "landed" feature/1-x develop; exists "the moved target's file reached the main folder" "$repo/d2.txt"
isanc "the second target commit is in the landed head" "$(g log -1 --format=%H --grep='advance d2.txt' develop)" feature/1-x
absent "the lock is released" "$(lock)"
unset AGENT_KIT_LAND_LOCK_WAIT

# a dead holder: its process is gone
mkrepo r3c; work 1; advance d1.txt one
gone="$(spawn)"; gone_start="$(lstart_of "$gone")"; kill -KILL "$gone"; wait_gone "$gone"
mkdir -p "$(lock)"; printf '%s\t%s\n' "$gone" "$gone_start" >"$(lock)/holder"
export AGENT_KIT_LAND_LOCK_WAIT=3
out="$(DIR="$(wt 1)" cu develop)"; rc=$?; check "dead lock holder is taken over" 0 "$rc"
isanc "landed" feature/1-x develop; absent "the lock is released" "$(lock)"
# a holder PID that runs with another start time is not the holder
mkrepo r3d; work 1; advance d1.txt one
other="$(spawn)"; mkdir -p "$(lock)"; printf '%s\t%s\n' "$other" "Mon Jan  1 00:00:00 2001" >"$(lock)/holder"
out="$(DIR="$(wt 1)" cu develop)"; rc=$?; check "holder with a reused PID is taken over" 0 "$rc"
isanc "landed" feature/1-x develop; alive "$other" || { echo "  catch-up killed the process with the reused PID"; fails=$((fails+1)); }
# a live holder: wait, then exit 4 naming the holder
mkrepo r3e; work 1; advance d1.txt one
hold_lock; export AGENT_KIT_LAND_LOCK_WAIT=$LOCK_WAIT_SHORT
dev_before="$(g rev-parse develop)"
out="$(DIR="$(wt 1)" cu develop)"; rc=$?; check "lock held by a live process" "$EXIT_LOCK_BUSY" "$rc"
contains "names the holder" "$holder" "$out"
same "nothing landed" "$dev_before" "$(g rev-parse develop)"
exists "the other session's lock is not removed" "$(lock)/holder"; alive "$holder" || { echo "  the holder was killed"; fails=$((fails+1)); }
exists "the worktree stays" "$(wt 1)"
unset AGENT_KIT_LAND_LOCK_WAIT

# a lock folder with no holder yet is fresh on GNU stat too: the BSD form `stat -f %m` must not feed junk into the age
mkrepo r3gnu; work 1; advance d1.txt one
mkdir -p "$tmp/gnubin"
cat >"$tmp/gnubin/stat" <<'GNU_EOF'
#!/bin/bash
# GNU stat: -c FORMAT FILE prints the value; -f means file system status, so `-f %m DIR` prints a block of text and exits 1.
case "$1" in
  -c) /usr/bin/stat -c %Y "$3" 2>/dev/null || exec /usr/bin/stat -f %m "$3" ;;   # the first form where this system has GNU stat
  -f) printf '  File: "%s"\n    ID: 0 Namelen: 255 Type: apfs\nBlock size: 4096\n' "$3"; exit 1 ;;
  *) exit 2 ;;
esac
GNU_EOF
chmod +x "$tmp/gnubin/stat"
mkdir -p "$(lock)"
export AGENT_KIT_LAND_LOCK_WAIT=$LOCK_WAIT_SHORT
dev_before="$(g rev-parse develop)"
out="$(PATH="$tmp/gnubin:$PATH" DIR="$(wt 1)" cu develop)"; rc=$?; check "GNU stat: a fresh lock folder with no holder is respected" "$EXIT_LOCK_BUSY" "$rc"
same "GNU stat: nothing landed" "$dev_before" "$(g rev-parse develop)"
exists "GNU stat: the fresh lock folder is not removed" "$(lock)"
rm -rf "$(lock)"
unset AGENT_KIT_LAND_LOCK_WAIT

# --- a target that moves again and again: three attempts at most ---------------------------------------------------------------------------
mkrepo r3f; work 1; rm -f "$tmp/counter"
cat >"$tmp/mover.sh" <<EOF
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
n=\$(( \$(cat "$tmp/counter" 2>/dev/null || echo 0) + 1 )); echo "\$n" >"$tmp/counter"
if [ "\$n" -le "\$(cat "$tmp/moves-limit")" ]; then
  echo "mv\$n" >"$repo/mv\$n.txt"; git -C "$repo" add "mv\$n.txt"; git -C "$repo" commit -q -m "mv\$n"
fi
exit 0
EOF
echo "$MOVES_UNLIMITED" >"$tmp/moves-limit"
export AGENT_KIT_LAND_LOCK_WAIT=$LOCK_WAIT_LONG
out="$(DIR="$(wt 1)" cu develop --check "sh $tmp/mover.sh")"; rc=$?; check "the target moves during every check" "$EXIT_LOCK_BUSY" "$rc"
contains "says why it stopped" "gave up after 3 attempts" "$out"
same "three attempts, three checks" "$WANT_ATTEMPTS" "$(cat "$tmp/counter")"
notanc "nothing was landed" feature/1-x develop
absent "the lock is released" "$(lock)"; exists "the worktree stays" "$(wt 1)"
# it moves once, then lands on the second attempt
mkrepo r3g; work 1; rm -f "$tmp/counter"; echo 1 >"$tmp/moves-limit"
cat >"$tmp/mover.sh" <<EOF
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
n=\$(( \$(cat "$tmp/counter" 2>/dev/null || echo 0) + 1 )); echo "\$n" >"$tmp/counter"
if [ "\$n" -le "\$(cat "$tmp/moves-limit")" ]; then
  echo "mv\$n" >"$repo/mv\$n.txt"; git -C "$repo" add "mv\$n.txt"; git -C "$repo" commit -q -m "mv\$n"
fi
exit 0
EOF
out="$(DIR="$(wt 1)" cu develop --check "sh $tmp/mover.sh")"; rc=$?; check "the target moves once during the check" 0 "$rc"
same "the check ran again on the merged tree" "$WANT_CHECK_RUNS_AFTER_MOVE" "$(cat "$tmp/counter")"
isanc "landed" feature/1-x develop; exists "the moved commit's file is in the main folder" "$repo/mv1.txt"
unset AGENT_KIT_LAND_LOCK_WAIT

# --- checks: --check, --no-check, a red check ------------------------------------------------------------------------------------------------
noadapter
mkrepo r4; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
dev_before="$(g rev-parse develop)"
out="$(DIR="$w" cu develop --check 'exit 1')"; rc=$?; check "red check" 1 "$rc"
contains "says the check is red" "catch-up: check red on" "$out"; contains "and that nothing landed" "nothing landed" "$out"
same "develop did not move" "$dev_before" "$(g rev-parse develop)"
same "the merge commit stays on the work branch" "$WANT_MERGE_WORDS" "$(git -C "$w" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')"
exists "the worktree stays" "$w"; absent "the lock is released" "$(lock)"
out="$(DIR="$w" cu develop --check "pwd >$tmp/cwd; echo run >>$tmp/runs")"; rc=$?; check "--check green" 0 "$rc"
same "--check runs in the work worktree" "$w" "$(cat "$tmp/cwd")"
isanc "landed" feature/${ITEM_MAIN}-x develop
mkrepo r4b; work "$ITEM_MAIN"; advance d1.txt one
adapter '{"check": "exit 1"}'
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "red check from the adapter" 1 "$rc"; contains "says the check is red" "catch-up: check red on" "$out"
notanc "nothing landed" feature/${ITEM_MAIN}-x develop
out="$(DIR="$(wt $ITEM_MAIN)" cu develop --no-check)"; rc=$?; check "--no-check lands past a red check" 0 "$rc"
isanc "landed" feature/${ITEM_MAIN}-x develop
noadapter

# --- a ledger pass follows the contents: amend, rebase, an empty commit (project mode, one run of the check) ------------------------------------------
rm -f "$tmp/counter" "$tmp/land-log" "$tmp/land-block"
mkrepo r5; work "$ITEM_MAIN"; work "$ITEM_OTHER"; advance d1.txt one
mkland "$tmp/land.sh"
adapter "$(jq -nc --arg c "echo run >>$tmp/counter" --arg l "sh $tmp/land.sh" '{check: $c, land: $l}')"
touch "$tmp/land-block"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "the project's land command fails" 1 "$rc"
contains "its output is shown" "LAND-NOT-YET" "$out"
same "the check ran once" 1 "$(wc -l <"$tmp/counter" | tr -d ' ')"
notanc "nothing landed" feature/${ITEM_MAIN}-x develop; exists "the worktree stays" "$(wt $ITEM_MAIN)"; absent "the lock is released" "$(lock)"
git -C "$(wt $ITEM_MAIN)" commit -q --amend -m "the merge, reworded"
rm "$tmp/land-block"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "rerun after an amend" 0 "$rc"
same "the amend kept the pass: the check did not run again" 1 "$(wc -l <"$tmp/counter" | tr -d ' ')"
isanc "landed" feature/${ITEM_MAIN}-x develop
# a rebase onto the target: a new sha and the same tree
touch "$tmp/land-block"; w8="$(wt $ITEM_OTHER)"
out="$(DIR="$w8" cu develop)"; rc=$?; check "item 8: first run, land fails" 1 "$rc"
same "item 8: the check ran" "$WANT_CHECK_RUNS_AFTER_MOVE" "$(wc -l <"$tmp/counter" | tr -d ' ')"
tree_before="$(git -C "$w8" rev-parse 'HEAD^{tree}')"
git -C "$w8" rebase -q develop
same "the rebase kept the tree" "$tree_before" "$(git -C "$w8" rev-parse 'HEAD^{tree}')"
rm "$tmp/land-block"
out="$(DIR="$w8" cu develop)"; rc=$?; check "rerun after a rebase" 0 "$rc"
same "the rebase kept the pass: the check did not run again" "$WANT_CHECK_RUNS_AFTER_MOVE" "$(wc -l <"$tmp/counter" | tr -d ' ')"
isanc "landed" feature/${ITEM_OTHER}-x develop
noadapter

# project mode: one run, and none for a later catch-up with an equal tree
rm -f "$tmp/counter"
mkrepo r5b; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
adapter "$(jq -nc --arg c "echo run >>$tmp/counter" '{check: $c}')"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "project mode catch-up" 0 "$rc"
same "the adapter's check ran once" 1 "$(wc -l <"$tmp/counter" | tr -d ' ')"
check "the tree pass is in the ledger" 0 "$( ( cd "$w" && "$clc" has --tree ) >/dev/null 2>&1; echo $?)"
git -C "$w" commit -q --allow-empty -m "a commit with the same tree"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "second catch-up, equal tree" 0 "$rc"
same "no second run" 1 "$(wc -l <"$tmp/counter" | tr -d ' ')"
same "the empty commit landed" "$(git -C "$w" rev-parse HEAD)" "$(g rev-parse develop)"
echo changed >"$w/work-${ITEM_MAIN}.txt"; git -C "$w" commit -q -am "a change"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "third catch-up, a new tree" 0 "$rc"
same "a new tree runs the check" "$WANT_CHECK_RUNS_AFTER_MOVE" "$(wc -l <"$tmp/counter" | tr -d ' ')"
noadapter

# --- suite mode: only the suites whose inputs changed run again ----------------------------------------------------------------------------------
rm -f "$tmp/suite-runs" "$tmp/runner-args"
mkrepo r6; mkdir -p "$repo/tests" "$repo/kit/bin"
cat >"$repo/tests/run.sh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/runner-args"
[ \$# -gt 0 ] || set -- \$(git ls-files 'tests/*.test.sh')
for t in "\$@"; do if bash "\$t" >/dev/null 2>&1; then echo "pass \$t 3s"; else echo "FAIL \$t 3s"; echo "  pass tests/live/c.test.sh 1s"; fi; done
EOF
chmod +x "$repo/tests/run.sh"
printf 'echo dep >>"%s"   %s kit/bin/tool\n' "$tmp/suite-runs" "$HASH" >"$repo/tests/dep.test.sh"
printf 'echo other >>"%s"   %s kit/bin/other\n' "$tmp/suite-runs" "$HASH" >"$repo/tests/other.test.sh"
mkdir -p "$repo/tests/live"; printf 'echo live >>"%s"\n' "$tmp/suite-runs" >"$repo/tests/live/net.test.sh"   # real services: tag push only
printf 'source "$(dirname "$0")/lib.sh"\n' >"$repo/kit/bin/tool"; echo 'lib v1' >"$repo/kit/bin/lib.sh"; echo 'echo other' >"$repo/kit/bin/other"
g add -A; g commit -q -m "C1: a runner and two suites"
work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "suite mode, first catch-up" 0 "$rc"
same "every suite ran, none had a pass" "dep other" "$(sort "$tmp/suite-runs" | tr '\n' ' ' | sed 's/ $//')"
lacks "catch-up leaves tests/live/ out" "tests/live/" "$(cat "$tmp/runner-args")"
check "dep has a pass in the ledger" 0 "$( ( cd "$w" && "$clc" has tests/dep.test.sh ) >/dev/null 2>&1; echo $?)"
check "other has a pass in the ledger" 0 "$( ( cd "$w" && "$clc" has tests/other.test.sh ) >/dev/null 2>&1; echo $?)"
same "the ledger holds suite names only, no time field" 0 "$( ( cd "$w" && "$clc" has 3s ) >/dev/null 2>&1 && echo 1 || echo 0)"
isanc "landed" feature/${ITEM_MAIN}-x develop
# develop changes lib.sh, the branch adds unrelated work: only the suite that reaches lib.sh through `source` runs
: >"$tmp/suite-runs"; : >"$tmp/runner-args"
echo 'lib v2' >"$repo/kit/bin/lib.sh"; g commit -q -am "lib.sh changes"
echo more >"$w/work-7b.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "more work"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "suite mode, lib.sh changed on the target" 0 "$rc"
same "only the suite that sources lib.sh ran again" "dep" "$(tr '\n' ' ' <"$tmp/suite-runs" | sed 's/ $//')"
lacks "the runner was not given the unaffected suite" "other.test.sh" "$(cat "$tmp/runner-args")"
contains "the runner was given the affected suite" "tests/dep.test.sh" "$(cat "$tmp/runner-args")"
check "dep has a pass again" 0 "$( ( cd "$w" && "$clc" has tests/dep.test.sh ) >/dev/null 2>&1; echo $?)"
isanc "landed" feature/${ITEM_MAIN}-x develop
# a red suite: nothing lands, the passes of the others stay, and only the red one runs next time
: >"$tmp/suite-runs"
printf 'echo c\n' >"$w/tests/live/c.test.sh"   # named only by an indented line in the red suite's log
printf 'echo bad >>"%s"\nexit 1\n' "$tmp/suite-runs" >"$w/tests/bad.test.sh"; git -C "$w" add -A; git -C "$w" commit -q -m "a red suite"
out="$(DIR="$w" cu develop --keep-worktree)"; rc=$?; check "suite mode, a red suite" 1 "$rc"
contains "red check" "catch-up: check red on" "$out"
same "only the new suite ran" "bad" "$(tr '\n' ' ' <"$tmp/suite-runs" | sed 's/ $//')"
notanc "nothing landed" feature/${ITEM_MAIN}-x develop
check "the red suite has no pass" 1 "$( ( cd "$w" && "$clc" has tests/bad.test.sh ) >/dev/null 2>&1; echo $?)"
check "an indented pass line in a red suite's log has no ledger row" 1 "$( ( cd "$w" && "$clc" has tests/live/c.test.sh ) >/dev/null 2>&1; echo $?)"
: >"$tmp/suite-runs"
printf 'echo bad >>"%s"\nexit 0\n' "$tmp/suite-runs" >"$w/tests/bad.test.sh"; git -C "$w" commit -q -am "the suite is fixed"
out="$(DIR="$w" cu develop)"; rc=$?; check "suite mode, the suite is fixed" 0 "$rc"
same "only the fixed suite ran" "bad" "$(tr '\n' ' ' <"$tmp/suite-runs" | sed 's/ $//')"
isanc "landed" feature/${ITEM_MAIN}-x develop

# --- --land project: the adapter's land command, with AGENT_KIT_CATCH_UP=1 -----------------------------------------------------------------------------
rm -f "$tmp/land-log" "$tmp/land-block"
mkrepo r8; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
mkland "$tmp/land.sh"
adapter "$(jq -nc --arg l "sh $tmp/land.sh" '{land: $l}')"
out="$(DIR="$w" cu develop)"; rc=$?; check "land command from the adapter (the default)" 0 "$rc"
contains "the land command saw AGENT_KIT_CATCH_UP=1" "catchup=1" "$(cat "$tmp/land-log" 2>/dev/null)"
contains "and ran in the work worktree" "cwd=$w" "$(cat "$tmp/land-log" 2>/dev/null)"
check "landed-refs finds the item on the target" 0 "$( ( cd "$repo" && "$lrc" "$ITEM_MAIN" develop ) >/dev/null 2>&1; echo $?)"
same "the land command made a no-ff merge" "$WANT_MERGE_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
absent "the work worktree is removed after the landing" "$w"
# AGENT_KIT_CATCH_UP already set: the default is not the project's land command
rm -f "$tmp/land-log"
mkrepo r8b; work "$ITEM_MAIN"; advance d1.txt one
out="$( cd "$(wt $ITEM_MAIN)" && AGENT_KIT_CATCH_UP=1 "$cuc" develop 2>&1 )"; rc=$?; check "AGENT_KIT_CATCH_UP already set" 0 "$rc"
[ ! -e "$tmp/land-log" ] || { echo "  the land command ran although AGENT_KIT_CATCH_UP was set"; fails=$((fails+1)); }
same "fast-forwarded instead" "$(g rev-parse feature/${ITEM_MAIN}-x)" "$(g rev-parse develop)"
# --land project given on the command line, a failing command
mkrepo r8c; work "$ITEM_MAIN"; advance d1.txt one
adapter "$(jq -nc '{land: "echo LAND-FAIL-LINE; exit 1"}')"
dev_before="$(g rev-parse develop)"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop --land project)"; rc=$?; check "the land command fails" 1 "$rc"
contains "its output is shown" "LAND-FAIL-LINE" "$out"
same "nothing landed" "$dev_before" "$(g rev-parse develop)"; exists "the worktree stays" "$(wt $ITEM_MAIN)"; absent "the lock is released" "$(lock)"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop --land ff)"; rc=$?; check "--land ff overrides the adapter" 0 "$rc"
isanc "landed" feature/${ITEM_MAIN}-x develop
noadapter

# --- --land project with a land command that squashes ----------------------------------------------------------------------------------------------
# mksquash FILE MODE: the project's land command, squashing the branch into develop in the main folder. MODE: trailer (Refs: #N),
# notrailer (no Refs), othertree (Refs, but one more file in the commit than the branch holds).
mksquash() {
  cat >"$1" <<EOF
b=\$(git rev-parse --abbrev-ref HEAD); n=\${b#*/}; n=\${n%%-*}
git -C "$repo" merge --squash -q "\$b" || exit 1
[ "$2" != othertree ] || { echo extra >"$repo/extra.txt"; git -C "$repo" add extra.txt; }
if [ "$2" = notrailer ]; then git -C "$repo" commit -q -m "feat: item \$n"
else git -C "$repo" commit -q -m "feat: item \$n" -m "Refs: #\$n"; fi
EOF
}
for mode in trailer notrailer othertree; do
  mkrepo "sq-$mode"; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
  mksquash "$tmp/squash-$mode.sh" "$mode"
  adapter "$(jq -nc --arg l "sh $tmp/squash-$mode.sh" '{land: $l}')"
  out="$(DIR="$w" cu develop)"; rc=$?
  case "$mode" in
    trailer)
      check "a land command that squashes, with the trailer" 0 "$rc"
      same "the squash commit has one parent" "$ONE_PARENT_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
      same "the squash commit carries the item" "#$ITEM_MAIN" "$(trailer develop)"
      absent "the work worktree is removed after the squash landing" "$w"; branch_kept "the branch stays" "feature/${ITEM_MAIN}-x" ;;
    notrailer)
      check "a land command that squashes without the trailer" 1 "$rc"
      contains "it says the branch is not in the target" "is not in develop" "$out"
      contains "and what it looked for" "Refs" "$out"; exists "the worktree stays" "$w" ;;
    othertree)
      check "a land command that lands a different tree" 1 "$rc"
      contains "it says the branch is not in the target" "is not in develop" "$out"; exists "the worktree stays" "$w" ;;
  esac
  noadapter
done

# --- --land squash: one commit with the message of the file, the item in its Refs trailer ---------------------------------------------------------------
mkrepo r9; work "$ITEM_MAIN"; advance d1.txt one; dev_before="$(g rev-parse develop)"
sq_args "$ITEM_MAIN"; out="$(DIR="$(wt $ITEM_MAIN)" cu develop "${SQ[@]}")"; rc=$?; check "--land squash" 0 "$rc"
same "the subject is the file's first line" "feat: item $ITEM_MAIN (#$ITEM_MAIN)" "$(g log -1 --format=%s develop)"
same "the whole message is the file's content" "$(cat "$(msgfile $ITEM_MAIN)")" "$(g log -1 --format=%B develop)"
same "Refs trailer" "#$ITEM_MAIN" "$(trailer develop)"
check "landed-refs finds item 7 on develop" 0 "$( ( cd "$repo" && "$lrc" "$ITEM_MAIN" develop ) >/dev/null 2>&1; echo $?)"
same "one parent: the old target" "$ONE_PARENT_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
same "the parent is the old target" "$dev_before" "$(g rev-parse develop^)"
same "the tree is the checked head's tree" "$(tree_of feature/${ITEM_MAIN}-x)" "$(tree_of develop)"
notanc "the branch head is not in develop (a squash)" feature/${ITEM_MAIN}-x develop
check "the landing passes landing-message --check" 0 "$( ( cd "$repo" && "$src/kit/bin/landing/landing-message" --check develop --item $ITEM_MAIN ) >/dev/null 2>&1; echo $?)"
contains "the landed line names the squash commit" "catch-up: landed feature/${ITEM_MAIN}-x into develop at $(g rev-parse --short develop)" "$out"
exists "main folder: landed file" "$repo/work-${ITEM_MAIN}.txt"; same "main folder is clean" "" "$(g status --porcelain)"
nowt "after the squash landing"; branch_kept "the branch stays" "feature/${ITEM_MAIN}-x"
same "sweep has nothing left to remove for the branch" "" "$( cd "$repo" && "$src/kit/bin/landing/sweep" 2>&1 )"
# revert --item undoes a one-parent landing
adapter '{"environments": {"dev": {"branch": "develop"}}}'
( cd "$repo" && "$src/kit/bin/outcomes/revert" --item "$ITEM_MAIN" >/dev/null 2>&1 ); rcrev=$?
noadapter
check "revert --item undoes the squash landing" 0 "$rcrev"
absent "revert: the landed file is gone" "$repo/work-${ITEM_MAIN}.txt"
# an id that is not a number
mkrepo r9b; g worktree add -q "$tmp/r9b-abc" -b feature/ABC-12-x develop; echo x >"$tmp/r9b-abc/abc.txt"; git -C "$tmp/r9b-abc" add -A; git -C "$tmp/r9b-abc" commit -q -m abc
sq_args "ABC-12"; out="$(DIR="$tmp/r9b-abc" cu develop "${SQ[@]}")"; rc=$?; check "--land squash, item ABC-12" 0 "$rc"
same "subject" "feat: item ABC-12 (ABC-12)" "$(g log -1 --format=%s develop)"
same "Refs trailer without a hash sign" "ABC-12" "$(trailer develop)"
check "landed-refs finds ABC-12" 0 "$( ( cd "$repo" && "$lrc" ABC-12 develop ) >/dev/null 2>&1; echo $?)"
# a branch of several commits, one a merge of the target, lands as one commit
mkrepo r9d; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; echo more >"$w/more.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "more work"
advance d1.txt one; git -C "$w" merge -q --no-edit develop; echo again >"$w/again.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "again"
dev_before="$(g rev-parse develop)"
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "a branch of several commits with a merge in it" 0 "$rc"
same "develop gained exactly one commit" 1 "$(g rev-list --count "$dev_before..develop")"
same "and it has one parent" "$ONE_PARENT_WORDS" "$(g rev-list --parents -n 1 develop | wc -w | tr -d ' ')"
same "it holds all three files" "again.txt more.txt work-$ITEM_MAIN.txt" "$(g diff --name-only "$dev_before" develop | /usr/bin/grep -v d1.txt | tr '\n' ' ' | sed 's/ $//')"
# no item and no id in the branch name: refused
mkrepo r9c; g branch scratch develop; g worktree add -q "$tmp/r9c-scratch" scratch; echo x >"$tmp/r9c-scratch/s.txt"; git -C "$tmp/r9c-scratch" add -A; git -C "$tmp/r9c-scratch" commit -q -m s
dev_before="$(g rev-parse develop)"
out="$(DIR="$tmp/r9c-scratch" cu develop --land squash --message-file "$(msgfile 1)")"; rc=$?; check "--land squash without an item" "$EXIT_USAGE" "$rc"
contains "it names landing-message" "kit-bin/landing/landing-message" "$out"
same "develop did not move" "$dev_before" "$(g rev-parse develop)"; exists "the worktree stays" "$tmp/r9c-scratch"
# no message file, an unreadable one, an empty one: refused, nothing landed
mkrepo r9e; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; dev_before="$(g rev-parse develop)"; : >"$tmp/empty-msg"
for mf in "" "$tmp/no-such-msg" "$tmp/empty-msg"; do
  if [ -z "$mf" ]; then out="$(DIR="$w" cu develop --land squash --item $ITEM_MAIN)"; else out="$(DIR="$w" cu develop --land squash --item $ITEM_MAIN --message-file "$mf")"; fi; rc=$?
  check "--land squash with message file [$mf]" "$EXIT_USAGE" "$rc"
  contains "[$mf] names landing-message" "kit-bin/landing/landing-message" "$out"
  same "[$mf] develop did not move" "$dev_before" "$(g rev-parse develop)"; exists "[$mf] the worktree stays" "$w"; absent "[$mf] the lock is released" "$(lock)"
done
# a message the rule refuses: no trailer, an empty body, a trailer for another item. Nothing lands, the check's lines are shown.
printf 'feat: item %s (#%s)\n\nSomething was done.\n' "$ITEM_MAIN" "$ITEM_MAIN" >"$tmp/msg-notrailer"
printf 'feat: item %s (#%s)\n\nRefs: #%s\n' "$ITEM_MAIN" "$ITEM_MAIN" "$ITEM_MAIN" >"$tmp/msg-nobody"
printf 'feat: item %s (#%s)\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM_MAIN" "$ITEM_MAIN" "$ITEM_OTHER" >"$tmp/msg-otheritem"
printf 'WIP stuff\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM_MAIN" >"$tmp/msg-badsubject"
printf 'feat: item %s\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM_MAIN" "$ITEM_MAIN" >"$tmp/msg-nosuffix"
printf 'feat: item %s (#%s)\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM_MAIN" "$ITEM_OTHER" "$ITEM_MAIN" >"$tmp/msg-othersuffix"
for m in notrailer nobody otheritem badsubject nosuffix othersuffix; do
  out="$(DIR="$w" cu develop --land squash --item $ITEM_MAIN --message-file "$tmp/msg-$m")"; rc=$?
  check "a message refused: $m" "$EXIT_USAGE" "$rc"
  contains "$m: the check's own line is shown" "landing-message:" "$out"
  same "$m: develop is unmoved" "$dev_before" "$(g rev-parse develop)"; exists "$m: the worktree stays" "$w"; absent "$m: the lock is released" "$(lock)"
done
# --land noff is gone
out="$(DIR="$w" cu develop --item $ITEM_MAIN --land noff)"; rc=$?; check "--land noff is refused" "$EXIT_USAGE" "$rc"
contains "it says merge-commit landings are gone" "merge-commit landings are gone" "$out"
contains "it names the replacement" "--land squash --message-file" "$out"
contains "it says to take land.sh again from the template" "template" "$out"
same "noff: develop is unmoved" "$dev_before" "$(g rev-parse develop)"; exists "noff: the worktree stays" "$w"
# the project's commit-msg hook runs on the landing message before develop moves; pre-commit and pre-merge-commit do not
readonly HOOK_REFUSED=1
hook_repo() {   # hook_repo NAME HOOKBODY [HOOKSDIR]: a repo with a commit-msg hook (and logging pre-commit and pre-merge-commit hooks)
  local hd="${3:-$tmp/$1/.git/hooks}" h
  mkrepo "$1"; work "$ITEM_MAIN"; mkdir -p "$hd"
  printf '#!/bin/sh\n%s\n' "$2" >"$hd/commit-msg"; chmod +x "$hd/commit-msg"
  for h in pre-commit pre-merge-commit; do printf '#!/bin/sh\necho %s >>"%s"\n' "$h" "$tmp/$1.other" >"$hd/$h"; chmod +x "$hd/$h"; done
  [ -z "${3:-}" ] || g config core.hooksPath "$hd"
  dev_before="$(g rev-parse develop)"; w="$(wt $ITEM_MAIN)"
}
hook_repo r9h "echo \"ran:\$(head -n 1 \"\$1\")\" >>\"$tmp/r9h.log\""
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "a commit-msg hook that accepts: lands" 0 "$rc"
same "the hook ran once, on the message" "ran:feat: item $ITEM_MAIN (#$ITEM_MAIN)" "$(cat "$tmp/r9h.log")"
same "the landed message is the file's" "$(cat "$(msgfile $ITEM_MAIN)")" "$(g log -1 --format=%B develop)"
absent "pre-commit and pre-merge-commit did not run" "$tmp/r9h.other"
hook_repo r9i "echo 'hook says no' >&2; exit $HOOK_REFUSED"
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "a commit-msg hook that refuses: exit 1" "$HOOK_REFUSED" "$rc"
contains "the hook's output is shown" "hook says no" "$out"
same "hook refused: develop is unmoved" "$dev_before" "$(g rev-parse develop)"; exists "hook refused: the worktree stays" "$w"; absent "hook refused: the lock is released" "$(lock)"
hook_repo r9j "printf 'Reviewed-by: Hook <h@example.org>\\n' >>\"\$1\""
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "a commit-msg hook that edits the message: lands" 0 "$rc"
contains "the edit is in the landed message" "Reviewed-by: Hook <h@example.org>" "$(g log -1 --format=%B develop)"
same "the subject is unchanged" "feat: item $ITEM_MAIN (#$ITEM_MAIN)" "$(g log -1 --format=%s develop)"
contains "the message file is untouched" "Refs: #$ITEM_MAIN" "$(cat "$(msgfile $ITEM_MAIN)")"
lacks "the message file has no hook edit" "Reviewed-by" "$(cat "$(msgfile $ITEM_MAIN)")"
hook_repo r9k "printf 'WIP stuff\\n' >\"\$1\""
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "a hook that edits the message into a refused one" "$EXIT_USAGE" "$rc"
same "edited into a refused message: develop is unmoved" "$dev_before" "$(g rev-parse develop)"; absent "edited into a refused message: the lock is released" "$(lock)"
hook_repo r9l "echo hooked >>\"$tmp/r9l.log\"" "$tmp/hooks-elsewhere"
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "core.hooksPath: lands" 0 "$rc"
same "core.hooksPath: that hook ran" hooked "$(cat "$tmp/r9l.log")"
# An ad hoc check may run before a squash without recording a full project pass.
mkrepo r9f; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"; rm -f "$tmp/sq-counter"
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}" --check "echo run >>$tmp/sq-counter")"; rc=$?; check "squash landing with a check command" 0 "$rc"
same "the check ran once" 1 "$(wc -l <"$tmp/sq-counter" | tr -d ' ')"
check "the squash override records no full tree pass" 1 "$( ( cd "$repo" && "$clc" has --tree ) >/dev/null 2>&1; echo $?)"

# --- a dirty main folder: the landed work and the uncommitted edits both survive ----------------------------------------------------------------------------
dirty_case() {   # dirty_case MODE (ff|squash)
  local mode="$1" i
  mkrepo "dm-$mode"
  printf 'u1\nu2\nu3\n' >"$repo/u.txt"; : >"$repo/m.txt"; for i in $(seq 1 "$MAIN_FILE_LINES"); do echo "m$i" >>"$repo/m.txt"; done
  printf 'c1\nc2\nc3\n' >"$repo/c.txt"; echo del >"$repo/del.txt"; echo gone >"$repo/gone.txt"
  g add -A; g commit -q -m "C1: files"
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; local w; w="$(wt $ITEM_MAIN)"
  perl -pi -e 's/^m1$/m1-work/' "$w/m.txt"; perl -pi -e 's/^c2$/c2-work/' "$w/c.txt"; echo new >"$w/new.txt"
  git -C "$w" rm -q del.txt gone.txt; git -C "$w" add -A; git -C "$w" commit -q -m "work"
  advance d.txt dev
  # the owner's uncommitted edits in the main folder
  perl -pi -e 's/^u1$/u1-user/' "$repo/u.txt"; perl -pi -e 's/^m12$/m12-user/' "$repo/m.txt"; perl -pi -e 's/^c2$/c2-user/' "$repo/c.txt"
  echo "user addition" >>"$repo/del.txt"; echo "my notes" >"$repo/notes.txt"
  local out rc
  if [ "$mode" = squash ]; then sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; else out="$(DIR="$w" cu develop)"; rc=$?; fi
  check "dirty main folder ($mode)" 0 "$rc"
  contains "($mode) the conflicting file is named" "conflict: c.txt" "$out"
  lacks "($mode) the merged file is not a conflict" "conflict: m.txt" "$out"
  lacks "($mode) the untouched file is not a conflict" "conflict: u.txt" "$out"
  lacks "($mode) the deleted file is not a conflict" "conflict: del.txt" "$out"
  landed "$mode" "($mode) landed" feature/${ITEM_MAIN}-x
  same "($mode) HEAD of develop has the work (committed m.txt)" "m1-work" "$(g show develop:m.txt | sed -n 1p)"
  same "($mode) HEAD of develop does not hold the owner's edit" "m12" "$(g show develop:m.txt | sed -n 12p)"
  same "($mode) m.txt: the landed edit is in the file" "m1-work" "$(sed -n 1p "$repo/m.txt")"
  same "($mode) m.txt: the owner's edit survives" "m12-user" "$(sed -n 12p "$repo/m.txt")"
  same "($mode) u.txt: the owner's edit survives" "u1-user" "$(sed -n 1p "$repo/u.txt")"
  local c; c="$(cat "$repo/c.txt")"
  contains "($mode) c.txt: markers" "<<<<<<<" "$c"; contains "($mode) c.txt: the landed side" "c2-work" "$c"; contains "($mode) c.txt: the owner's side" "c2-user" "$c"; contains "($mode) c.txt: markers close" ">>>>>>>" "$c"
  same "($mode) new.txt: a new file arrives" "new" "$(cat "$repo/new.txt" 2>/dev/null)"
  same "($mode) d.txt: the target's file is there" "dev" "$(cat "$repo/d.txt" 2>/dev/null)"
  absent "($mode) gone.txt: an unedited deleted file goes" "$repo/gone.txt"
  same "($mode) del.txt: the owner's edit keeps the file" "user addition" "$(tail -n 1 "$repo/del.txt" 2>/dev/null)"
  same "($mode) notes.txt: the owner's untracked file survives" "my notes" "$(cat "$repo/notes.txt" 2>/dev/null)"
  same "($mode) the index matches the new HEAD" "" "$(g diff --cached --name-only)"
  same "($mode) only the owner's edits differ from the index" "c.txt m.txt u.txt" "$(g diff --name-only | tr '\n' ' ' | sed 's/ $//')"
  same "($mode) untracked: the dropped file and the notes" "del.txt notes.txt" "$(g ls-files --others --exclude-standard | tr '\n' ' ' | sed 's/ $//')"
  local d; d="$(g diff m.txt)"
  contains "($mode) m.txt diff is the owner's edit" "+m12-user" "$d"; lacks "($mode) m.txt diff does not hold the landed edit" "m1-work" "$d"
  nowt "($mode)"; absent "($mode) the work worktree is removed" "$w"; absent "($mode) lock released" "$(lock)"
  same "($mode) no stale worktree records" "" "$(g worktree prune --dry-run 2>&1)"
}
dirty_case ff
dirty_case squash

# --- after a landing: the worktree is removed, the branch kept, the item's processes stopped, other leftovers named -----------------------------------
mkrepo r11
adapter '{"environments": {"prod": {"branch": "develop"}}}'   # develop is the production branch here, so a landed item counts as released
land_dev() { g merge -q --no-ff -m "Merge feature/$1-x into develop (item $1)" -m "Refs: ${HASH}$1" "feature/$1-x"; }
work "$ITEM_RELEASED_A"; work "$ITEM_RELEASED_B"; land_dev "$ITEM_RELEASED_A"; land_dev "$ITEM_RELEASED_B"
echo "uncommitted" >"$(wt $ITEM_RELEASED_A)/scratch.txt"          # item 5: released, with an untracked file
work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
# ignored files that exist only in a worktree: the work worktree's and a released one's. Nothing is lost, and nothing is said.
echo ".env" >>"$repo/.git/info/exclude"; echo work-secret >"$w/.env"; echo released-secret >"$(wt $ITEM_RELEASED_B)/.env"
p7="$(spawn)"; p8="$(spawn)"; record "$ITEM_MAIN" "$p7" srv7; record "$ITEM_OTHER" "$p8" srv8
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "catch-up with leftovers around" 0 "$rc"
contains "a Cleaned line" "Cleaned:" "$out"
lacks "the worktree with uncommitted files is not named" "kept " "$out"
lacks "and not by its path" "$(wt $ITEM_RELEASED_A)" "$out"
exists "and kept" "$(wt $ITEM_RELEASED_A)/scratch.txt"
absent "the released worktree of item 6 is removed, though it holds an ignored file" "$(wt $ITEM_RELEASED_B)"
held_has "the released worktree's ignored file is held" "$(wt $ITEM_RELEASED_B)/.env" released-secret
absent "the work worktree is removed" "$w"
held_has "the work worktree's ignored file is held" "$w/.env" work-secret
lacks "nothing is said about held files" ".env" "$out"
for b in feature/${ITEM_RELEASED_A}-x feature/${ITEM_RELEASED_B}-x feature/${ITEM_MAIN}-x; do branch_kept "after cleanup" "$b"; done
contains "the item's process is reported" "stopped $p7 srv7" "$out"
wait_gone "$p7" || { echo "  the process of item 7 still runs"; fails=$((fails+1)); }
alive "$p8" || { echo "  the process of item 8 was stopped"; fails=$((fails+1)); }
check "landed-refs finds item 7" 0 "$( ( cd "$repo" && "$lrc" "$ITEM_MAIN" develop ) >/dev/null 2>&1; echo $?)"
# --keep-worktree keeps the worktree, and the item's processes are still stopped
mkrepo r11b; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; p9="$(spawn)"; record "$ITEM_MAIN" "$p9" srv9
out="$(DIR="$w" cu develop --item $ITEM_MAIN --keep-worktree)"; rc=$?; check "--keep-worktree with a process" 0 "$rc"
exists "the worktree stays" "$w"; wait_gone "$p9" || { echo "  the process of item 7 still runs after --keep-worktree"; fails=$((fails+1)); }
noadapter
# a repo that carries its own kit/bin: catch-up runs from the work worktree's copy, and the worktree is removed under it. The closing
# `started stop` and `sweep` still run (from a place that outlives the worktree), and no "No such file" line is printed.
mkrepo r11c; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
mkdir -p "$w/kit"; cp -R "$src/kit/bin" "$w/kit/bin"; git -C "$w" add -A; git -C "$w" commit -q -m "carry kit/bin"
p10="$(spawn)"; record "$ITEM_MAIN" "$p10" srv10
out="$( cd "$w" && "$w/kit/bin/landing/catch-up" develop --item $ITEM_MAIN 2>&1 )"; rc=$?; check "catch-up run from the worktree's own kit/bin" 0 "$rc"
absent "own kit/bin: the work worktree is removed" "$w"
lacks "own kit/bin: no missing file under the removed worktree" "No such file" "$out"
contains "own kit/bin: the item's process is reported stopped" "stopped $p10 srv10" "$out"
wait_gone "$p10" || { echo "  own kit/bin: the process of item 7 still runs"; fails=$((fails+1)); }
isanc "own kit/bin: the work landed" feature/${ITEM_MAIN}-x develop

# =====================================================================================================================================
# Round 1 fixes
# =====================================================================================================================================
noadapter
mkwt() {   # mkwt BRANCH DIR: BRANCH from develop, a worktree for it, one commit of w.txt
  g branch "$1" develop; g worktree add -q "$2" "$1"
  echo "work on $1" >"$2/w.txt"; git -C "$2" add -A; git -C "$2" commit -q -m "work on $1"
}
land_args() { LA=(); if [ "$1" = squash ]; then sq_args "$ITEM_MAIN"; LA=("${SQ[@]}"); fi; }   # ff is the default

# --- a symlink in the landing: the link moves, the file it pointed at is not written through ---------------------------------------------------
symlink_case() {   # symlink_case MODE (ff|squash) KIND (clean|unrelated|ownerlink)
  local mode="$1" kind="$2" tag="$1/$2" w out rc ent want
  mkrepo "sl-$mode-$kind"
  echo real >"$repo/real.txt"; ln -s real.txt "$repo/link"; g add -A; g commit -q -m "C1: a link"
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  echo other >"$w/other.txt"; rm "$w/link"; ln -s other.txt "$w/link"; git -C "$w" add -A; git -C "$w" commit -q -m "retarget the link"
  advance d1.txt one
  case "$kind" in
    unrelated) echo b2 >>"$repo/b.txt" ;;
    ownerlink) echo mine >"$repo/mine.txt"; rm "$repo/link"; ln -s mine.txt "$repo/link" ;;
  esac
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  check "symlink ($tag)" 0 "$rc"
  landed "$mode" "symlink ($tag): landed" feature/${ITEM_MAIN}-x
  same "symlink ($tag): develop's link points at other.txt" "other.txt" "$(g show develop:link)"
  same "symlink ($tag): real.txt is unchanged" "real" "$(cat "$repo/real.txt")"
  lacks "symlink ($tag): no markers in real.txt" "<<<<<<<" "$(cat "$repo/real.txt")"
  same "symlink ($tag): other.txt arrives" "other" "$(cat "$repo/other.txt" 2>/dev/null)"
  same "symlink ($tag): the index matches HEAD" "" "$(g diff --cached --name-only)"
  ent="$(g ls-files -s link | awk '{ print $1, $2 }')"
  [ -L "$repo/link" ] || { echo "  symlink ($tag): link is not a symlink any more"; fails=$((fails+1)); }
  case "$kind" in
    ownerlink)
      same "symlink ($tag): the owner's link stays" "mine.txt" "$(readlink "$repo/link")"
      same "symlink ($tag): mine.txt is not written through" "mine" "$(cat "$repo/mine.txt")"
      contains "symlink ($tag): the conflict is named" "conflict: link (main folder file, resolve by hand)" "$out"
      same "symlink ($tag): only the link differs from the index" "link" "$(g diff --name-only | tr '\n' ' ' | sed 's/ $//')" ;;
    *)
      same "symlink ($tag): the main folder's link follows" "other.txt" "$(readlink "$repo/link" 2>/dev/null)"
      lacks "symlink ($tag): no conflict line" "conflict:" "$out"
      if [ "$kind" = unrelated ]; then want="b.txt"; else want=""; fi
      same "symlink ($tag): the working files differ from the index only by the owner's edit" "$want" "$(g diff --name-only | tr '\n' ' ' | sed 's/ $//')" ;;
  esac
  same "symlink ($tag): the index entry is a link to the landed blob" "$MODE_LINK $(g rev-parse develop:link)" "$ent"
  absent "symlink ($tag): the work worktree is removed" "$w"
}
for m in ff squash; do for k in clean unrelated ownerlink; do symlink_case "$m" "$k"; done; done

# --- the index lock of the main folder: wait for it, or stop without landing --------------------------------------------------------------------
lock_setup() {   # lock_setup MODE KIND (clean|dirty) PART: a repo with the work and a moved target; sets w, ix
  mkrepo "il-$1-$2-$3"; work "$ITEM_MAIN"; advance d1.txt one
  [ "$2" = clean ] || echo b2 >>"$repo/b.txt"
  w="$(wt $ITEM_MAIN)"; ix="$repo/.git/index.lock"
}
index_lock_held() {   # the lock stays
  local mode="$1" kind="$2" tag="$1/$2" out rc dev_before
  lock_setup "$mode" "$kind" held; dev_before="$(g rev-parse develop)"; : >"$ix"
  export AGENT_KIT_INDEX_LOCK_WAIT=1
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  unset AGENT_KIT_INDEX_LOCK_WAIT
  check "index lock held ($tag)" 1 "$rc"
  grep -Eq '^catch-up: .*index[ .]lock' <<<"$out" || { echo "  index lock held ($tag): no 'catch-up:' line names the index lock: $out"; fails=$((fails+1)); }
  same "index lock held ($tag): develop did not move" "$dev_before" "$(g rev-parse develop)"
  notanc "index lock held ($tag): nothing landed" feature/${ITEM_MAIN}-x develop
  exists "index lock held ($tag): the work worktree stays" "$w"
  exists "index lock held ($tag): the other process's lock stays" "$ix"
  absent "index lock held ($tag): the main folder has no landed file" "$repo/work-${ITEM_MAIN}.txt"
  absent "index lock held ($tag): the land lock is released" "$(lock)"
  rm -f "$ix"
}
index_lock_released() {   # the lock goes away after one second
  local mode="$1" kind="$2" tag="$1/$2" out rc rp want
  lock_setup "$mode" "$kind" released; : >"$ix"
  ( sleep 1; rm -f "$ix" ) & rp=$!
  export AGENT_KIT_INDEX_LOCK_WAIT=10
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  unset AGENT_KIT_INDEX_LOCK_WAIT
  wait "$rp"
  check "index lock released within the wait ($tag)" 0 "$rc"
  landed "$mode" "index lock released ($tag): landed" feature/${ITEM_MAIN}-x
  same "index lock released ($tag): the index matches HEAD" "" "$(g diff --cached --name-only)"
  same "index lock released ($tag): the landed file is in the main folder" "work $ITEM_MAIN" "$(cat "$repo/work-${ITEM_MAIN}.txt" 2>/dev/null)"
  same "index lock released ($tag): the target's file is in the main folder" "one" "$(cat "$repo/d1.txt" 2>/dev/null)"
  if [ "$kind" = dirty ]; then want="b.txt"; else want=""; fi
  same "index lock released ($tag): only the owner's edit differs from the index" "$want" "$(g diff --name-only | tr '\n' ' ' | sed 's/ $//')"
  absent "index lock released ($tag): the work worktree is removed" "$w"
}
for m in ff squash; do for k in clean dirty; do index_lock_held "$m" "$k"; index_lock_released "$m" "$k"; done; done

# --- a file the owner deleted, and a mode change in the landing -----------------------------------------------------------------------------------
delmode_case() {   # delmode_case MODE (ff|squash)
  local mode="$1" w out rc
  mkrepo "dl-$mode"
  echo orig >"$repo/f.txt"; printf '#!/bin/sh\necho hi\n' >"$repo/run.sh"; chmod +x "$repo/run.sh"; echo e >"$repo/exec2.sh"
  g add -A; g commit -q -m "C1: files"
  same "($mode) setup: run.sh starts as 100755" "$MODE_EXEC" "$(g ls-files -s run.sh | cut -d' ' -f1)"
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  echo landed >"$w/f.txt"
  git -C "$w" update-index --chmod=-x run.sh; chmod -x "$w/run.sh"
  git -C "$w" update-index --chmod=+x exec2.sh; chmod +x "$w/exec2.sh"
  git -C "$w" add -A; git -C "$w" commit -q -m "change f.txt and two modes"
  same "($mode) setup: the branch has run.sh as 100644" "$MODE_PLAIN" "$(g ls-tree feature/${ITEM_MAIN}-x run.sh | cut -d' ' -f1)"
  same "($mode) setup: the branch has exec2.sh as 100755" "$MODE_EXEC" "$(g ls-tree feature/${ITEM_MAIN}-x exec2.sh | cut -d' ' -f1)"
  advance d.txt dev
  rm "$repo/f.txt"   # the owner deletes a file, uncommitted
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  check "deleted file and modes ($mode)" 0 "$rc"
  landed "$mode" "($mode) landed" feature/${ITEM_MAIN}-x
  contains "($mode) the deletion is named" "conflict: f.txt (deleted in the main folder, changed by the landing)" "$out"
  absent "($mode) f.txt stays deleted" "$repo/f.txt"
  same "($mode) develop has the landed f.txt" "landed" "$(g show develop:f.txt)"
  [ ! -x "$repo/run.sh" ] || { echo "  ($mode) run.sh is still executable in the main folder"; fails=$((fails+1)); }
  [ -x "$repo/exec2.sh" ] || { echo "  ($mode) exec2.sh is not executable in the main folder"; fails=$((fails+1)); }
  same "($mode) index mode of run.sh" "$MODE_PLAIN" "$(g ls-files -s run.sh | cut -d' ' -f1)"
  same "($mode) index mode of exec2.sh" "$MODE_EXEC" "$(g ls-files -s exec2.sh | cut -d' ' -f1)"
  same "($mode) the index matches HEAD" "" "$(g diff --cached --name-only)"
  same "($mode) only the owner's deletion differs from the index" "f.txt" "$(g diff --name-only | tr '\n' ' ' | sed 's/ $//')"
}
delmode_case ff
delmode_case squash

# --- the item id from the branch name: an id has a digit; a word like "fix" is not an id ------------------------------------------------------------
mkrepo r13; mkwt wip/fix-login "$tmp/r13-fix"
dev_before="$(g rev-parse develop)"
out="$(DIR="$tmp/r13-fix" cu develop --land squash --message-file "$(msgfile 1)")"; rc=$?; check "--land squash, branch wip/fix-login, no item" "$EXIT_USAGE" "$rc"
same "wip/fix-login: develop did not move" "$dev_before" "$(g rev-parse develop)"; exists "wip/fix-login: the worktree stays" "$tmp/r13-fix"
mkrepo r13f; mkwt wip/fix-login "$tmp/r13f-fix"
pf="$(spawn)"; record fix "$pf" srvfix
out="$(DIR="$tmp/r13f-fix" cu develop)"; rc=$?; check "ff land of wip/fix-login" 0 "$rc"
isanc "wip/fix-login landed" wip/fix-login develop
alive "$pf" || { echo "  wip/fix-login: the process recorded for item 'fix' was stopped"; fails=$((fails+1)); }
same "wip/fix-login: the row of item 'fix' is still in started.tsv" 1 "$(awk -F'\t' '$1 == "fix"' "$repo/.git/agent-kit/started.tsv" 2>/dev/null | wc -l | tr -d ' ')"
lacks "wip/fix-login: nothing stopped is reported" "stopped" "$out"
# a letters-and-digits id and a number are derived without --item
mkrepo r13b; mkwt feature/ABC-12-x "$tmp/r13b-wt"
pa="$(spawn)"; record ABC-12 "$pa" srvabc; po="$(spawn)"; record "$ITEM_MAIN" "$po" srv7
out="$(DIR="$tmp/r13b-wt" cu develop)"; rc=$?; check "feature/ABC-12-x without --item" 0 "$rc"
wait_gone "$pa" || { echo "  feature/ABC-12-x: the process of item ABC-12 still runs"; fails=$((fails+1)); }
alive "$po" || { echo "  feature/ABC-12-x: the process of item 7 was stopped"; fails=$((fails+1)); }
mkrepo r13c; mkwt feature/${ITEM_MAIN}-x "$tmp/r13c-wt"
p7="$(spawn)"; record "$ITEM_MAIN" "$p7" srv7
out="$(DIR="$tmp/r13c-wt" cu develop)"; rc=$?; check "feature/${ITEM_MAIN}-x without --item" 0 "$rc"
wait_gone "$p7" || { echo "  feature/${ITEM_MAIN}-x: the process of item 7 still runs"; fails=$((fails+1)); }
mkrepo r13d; mkwt feature/${ITEM_MAIN}-x "$tmp/r13d-wt"
out="$(DIR="$tmp/r13d-wt" cu develop --land squash --message-file "$(msgfile $ITEM_MAIN)")"; rc=$?; check "--land squash, feature/${ITEM_MAIN}-x, no --item" 0 "$rc"
same "item 7 from the branch name: subject" "feat: item $ITEM_MAIN (#$ITEM_MAIN)" "$(g log -1 --format=%s develop)"
same "item 7 from the branch name: trailer" "#$ITEM_MAIN" "$(trailer develop)"
mkrepo r13e; mkwt feature/ABC-12-x "$tmp/r13e-wt"
out="$(DIR="$tmp/r13e-wt" cu develop --land squash --message-file "$(msgfile ABC-12)")"; rc=$?; check "--land squash, feature/ABC-12-x, no --item" 0 "$rc"
same "item ABC-12 from the branch name: subject" "feat: item ABC-12 (ABC-12)" "$(g log -1 --format=%s develop)"
same "item ABC-12 from the branch name: trailer" "ABC-12" "$(trailer develop)"
# the branch rule <type>/<id>-<slug>: a key with digits, a fix/ prefix, and a lowercase word that is no id
mkrepo r13f; mkwt fix/AB2-7-crash "$tmp/r13f-wt"
out="$(DIR="$tmp/r13f-wt" cu develop --land squash --message-file "$(msgfile AB2-7)")"; rc=$?; check "--land squash, fix/AB2-7-crash, no --item" 0 "$rc"
same "item AB2-7 from the branch name: trailer" "AB2-7" "$(trailer develop)"
mkrepo r13g; mkwt chore/node-20-upgrade "$tmp/r13g-wt"
out="$(DIR="$tmp/r13g-wt" cu develop --land squash --message-file "$(msgfile 1)")"; rc=$?; check "--land squash, chore/node-20-upgrade: no id in it" "$EXIT_USAGE" "$rc"

# --- fail open: when check-ledger missing fails, every suite runs ---------------------------------------------------------------------------------
rm -f "$tmp/suite-runs" "$tmp/runner-args"
mkrepo r14; mkdir -p "$repo/tests"
cat >"$repo/tests/run.sh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/runner-args"
[ \$# -gt 0 ] || set -- \$(git ls-files 'tests/*.test.sh')
for t in "\$@"; do if bash "\$t" >/dev/null 2>&1; then echo "pass \$t"; else echo "FAIL \$t"; fi; done
EOF
chmod +x "$repo/tests/run.sh"
printf 'echo dep >>"%s"\n' "$tmp/suite-runs" >"$repo/tests/dep.test.sh"
printf 'echo other >>"%s"\n' "$tmp/suite-runs" >"$repo/tests/other.test.sh"
g add -A; g commit -q -m "C1: a runner and two suites"
work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
kb="$tmp/kb"; mkdir -p "$kb"; cp -R "$src"/kit/bin/. "$kb/"
rm -f "$kb/checks/check-ledger"
cat >"$kb/checks/check-ledger" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = missing ]; then echo "check-ledger: broken on purpose" >&2; exit 3; fi
exec "$src/kit/bin/checks/check-ledger" "\$@"
EOF
chmod +x "$kb/checks/check-ledger"
out="$( cd "$w" && "$kb/landing/catch-up" develop 2>&1 )"; rc=$?; check "fail open: check-ledger missing fails" 0 "$rc"
same "fail open: every suite ran" "dep other" "$(sort "$tmp/suite-runs" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
isanc "fail open: landed" feature/${ITEM_MAIN}-x develop
check "fail open: dep has a pass in the ledger afterwards" 0 "$( ( cd "$repo" && "$clc" has tests/dep.test.sh ) >/dev/null 2>&1; echo $?)"

# =====================================================================================================================================
# Round 2 fixes
# =====================================================================================================================================
# --- a directory replaced by a file, and the reverse ---------------------------------------------------------------------------------------------
dirfile_case() {   # dirfile_case MODE (ff|squash) KIND (clean|unrelated) WAY (dir2file|file2dir)
  local mode="$1" kind="$2" way="$3" tag="$1/$2/$3" w out rc want
  mkrepo "df-$mode-$kind-$way"
  if [ "$way" = dir2file ]; then mkdir "$repo/d"; echo old-q >"$repo/d/q"; else echo old-d >"$repo/d"; fi
  g add -A; g commit -q -m "C1: d"
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  if [ "$way" = dir2file ]; then git -C "$w" rm -q d/q; echo "landed file" >"$w/d"
  else git -C "$w" rm -q d; mkdir "$w/d"; echo "landed q" >"$w/d/q"; fi
  git -C "$w" add -A; git -C "$w" commit -q -m "replace d"
  advance d1.txt one
  [ "$kind" = clean ] || echo b2 >>"$repo/b.txt"
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  check "dir and file ($tag)" 0 "$rc"
  landed "$mode" "dir and file ($tag): landed" feature/${ITEM_MAIN}-x
  lacks "dir and file ($tag): no conflict line" "conflict:" "$out"
  lacks "dir and file ($tag): no git error text" "fatal" "$out"
  lacks "dir and file ($tag): no both-file-and-directory error" "as both" "$out"
  if [ "$way" = dir2file ]; then
    [ -f "$repo/d" ] && [ ! -L "$repo/d" ] || { echo "  dir and file ($tag): d is not a plain file in the main folder"; fails=$((fails+1)); }
    same "dir and file ($tag): d has the landed content" "landed file" "$(cat "$repo/d" 2>/dev/null)"
  else
    [ -d "$repo/d" ] || { echo "  dir and file ($tag): d is not a directory in the main folder"; fails=$((fails+1)); }
    same "dir and file ($tag): d/q has the landed content" "landed q" "$(cat "$repo/d/q" 2>/dev/null)"
  fi
  same "dir and file ($tag): the index matches HEAD" "" "$(g diff --cached --name-only)"
  if [ "$kind" = unrelated ]; then want=" M b.txt"; else want=""; fi
  same "dir and file ($tag): status shows only the owner's edit" "$want" "$(g status --porcelain)"
  absent "dir and file ($tag): the work worktree is removed" "$w"
}
for m in ff squash; do for k in clean unrelated; do dirfile_case "$m" "$k" dir2file; done; done
dirfile_case ff clean file2dir
dirfile_case squash unrelated file2dir

# an untracked file in the main folder where the landing wants a directory: named, kept, no shell error text
untracked_dir_case() {   # untracked_dir_case MODE (ff|squash)
  local mode="$1" w out rc
  mkrepo "ud-$mode"
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  mkdir "$w/dir"; echo "landed x" >"$w/dir/x"; git -C "$w" add -A; git -C "$w" commit -q -m "add dir/x"
  advance d1.txt one
  echo "the owner's file" >"$repo/dir"
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  check "untracked file where a directory lands ($mode)" 0 "$rc"
  landed "$mode" "untracked file where a directory lands ($mode): landed" feature/${ITEM_MAIN}-x
  contains "untracked file where a directory lands ($mode): the conflict is named" "conflict: dir/x (main folder file, resolve by hand)" "$out"
  lacks "untracked file where a directory lands ($mode): no mkdir error" "mkdir" "$out"
  lacks "untracked file where a directory lands ($mode): no rm error" "rm:" "$out"
  lacks "untracked file where a directory lands ($mode): no 'Not a directory'" "Not a directory" "$out"
  [ -f "$repo/dir" ] && [ ! -L "$repo/dir" ] || { echo "  untracked file where a directory lands ($mode): the owner's file dir is gone"; fails=$((fails+1)); }
  same "untracked file where a directory lands ($mode): the owner's file is untouched" "the owner's file" "$(cat "$repo/dir" 2>/dev/null)"
  same "untracked file where a directory lands ($mode): the index has no entry for dir itself" "" "$(g ls-files -s -- dir | awk '$4 == "dir"')"
  same "untracked file where a directory lands ($mode): develop has dir/x" "landed x" "$(g show develop:dir/x)"
}
untracked_dir_case ff
untracked_dir_case squash

# --- a signal during the sync: the index still matches HEAD, and no index.lock stays ---------------------------------------------------------------
# bgcu DIR...: catch-up in the background with INT and TERM at their defaults (a background job of a script starts with INT ignored); sets cpid
bgcu() {
  ( cd "$1" && exec perl -e '$SIG{INT} = "DEFAULT"; $SIG{TERM} = "DEFAULT"; exec @ARGV or die "exec: $!"' "$cuc" develop ) >"$tmp/bg.out" 2>&1 &
  cpid=$!; echo "$cpid" >>"$pids"
}
wait_exit() {   # wait_exit PID SECONDS: wait for PID to be gone, kill it after the time; returns 1 when it had to be killed
  local i
  for i in $(seq 1 $(( $2 * WAIT_POLLS_PER_SECOND ))); do alive "$1" || { wait "$1" 2>/dev/null; return 0; }; sleep "$WAIT_POLL"; done
  kill -KILL "$1" 2>/dev/null; wait "$1" 2>/dev/null; return 1
}
signal_sync_case() {   # signal_sync_case SIG (TERM|INT)
  local sig="$1" w i dev_before
  mkrepo "sig-$sig"; g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  mkdir "$w/bulk"; for i in $(seq 1 "$BULK_FILES"); do echo "landed $i" >"$w/bulk/f$i.txt"; done
  git -C "$w" add -A; git -C "$w" commit -q -m "$BULK_FILES small files"
  echo b2 >>"$repo/b.txt"   # an unrelated uncommitted edit: the folder follows file by file
  dev_before="$(g rev-parse develop)"
  bgcu "$w"
  for i in $(seq 1 "$SYNC_POLLS"); do [ "$(g rev-parse develop 2>/dev/null)" != "$dev_before" ] && break; alive "$cpid" || break; sleep "$SYNC_POLL"; done
  kill "-$sig" "$cpid" 2>/dev/null
  wait_exit "$cpid" "$EXIT_WAIT_SECONDS" || { echo "  signal $sig during the sync: catch-up did not exit within $EXIT_WAIT_SECONDS s"; fails=$((fails+1)); }
  notanc "signal $sig during the sync: (setup) develop moved" feature/${ITEM_MAIN}-x "$dev_before"
  [ "$(g rev-parse develop)" != "$dev_before" ] || { echo "  signal $sig during the sync: (setup) develop never moved"; fails=$((fails+1)); }
  same "signal $sig during the sync: the index matches HEAD" "" "$(g diff --cached --name-only | head -n "$SHOWN_LINES" | tr '\n' ' ')"
  absent "signal $sig during the sync: no index.lock is left" "$repo/.git/index.lock"
  absent "signal $sig during the sync: the land lock is released" "$(lock)"
  same "signal $sig during the sync: the owner's edit is kept" "b2" "$(tail -n 1 "$repo/b.txt")"
}
signal_sync_case TERM
signal_sync_case INT

# a signal while waiting for the index lock (before the branch moves): it stops, nothing lands, the other process's lock stays
signal_wait_case() {   # signal_wait_case SIG (TERM|INT)
  local sig="$1" w dev_before
  mkrepo "sigw-$sig"; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
  dev_before="$(g rev-parse develop)"; : >"$repo/.git/index.lock"
  export AGENT_KIT_INDEX_LOCK_WAIT=60
  bgcu "$w"
  sleep "$INDEX_LOCK_PAUSE"
  kill "-$sig" "$cpid" 2>/dev/null
  wait_exit "$cpid" "$LOCK_EXIT_WAIT_SECONDS" || { echo "  signal $sig while waiting for the index lock: catch-up did not exit within $LOCK_EXIT_WAIT_SECONDS s"; fails=$((fails+1)); }
  unset AGENT_KIT_INDEX_LOCK_WAIT
  same "signal $sig while waiting: develop did not move" "$dev_before" "$(g rev-parse develop)"
  notanc "signal $sig while waiting: nothing landed" feature/${ITEM_MAIN}-x develop
  exists "signal $sig while waiting: the other process's index lock stays" "$repo/.git/index.lock"
  absent "signal $sig while waiting: the land lock is released" "$(lock)"
  exists "signal $sig while waiting: the work worktree stays" "$w"
  rm -f "$repo/.git/index.lock"
}
signal_wait_case TERM
signal_wait_case INT

# =====================================================================================================================================
# Round 3 fixes
# =====================================================================================================================================
# --- SIGHUP during the sync: the same promise as for INT and TERM ----------------------------------------------------------------------------------
# bgcu_pg DIR: like bgcu, but catch-up leads its own process group (pgid = cpid) and HUP is at its default. A leftover of the
# run, such as an orphaned sync, stays in that group, so `pgrep -g` finds it after catch-up is gone.
bgcu_pg() {
  ( cd "$1" && exec perl -e 'setpgrp(0, 0); $SIG{INT} = "DEFAULT"; $SIG{TERM} = "DEFAULT"; $SIG{HUP} = "DEFAULT"; exec @ARGV or die "exec: $!"' "$cuc" develop ) >"$tmp/bg.out" 2>&1 &
  cpid=$!; echo "$cpid" >>"$pids"
}
group_gone() {   # group_gone PGID SECONDS: no process is left in the group; false after the time
  local i
  for i in $(seq 1 $(( $2 * WAIT_POLLS_PER_SECOND ))); do pgrep -g "$1" >/dev/null 2>&1 || return 0; sleep "$WAIT_POLL"; done
  return 1
}
hup_sync_case() {   # hup_sync_case TARGET (pid|group): HUP to the catch-up process alone, or to its whole process group
  local to="$1" tag="HUP to the $1 during the sync" w i dev_before
  mkrepo "hup-$to"; g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  mkdir "$w/bulk"; for i in $(seq 1 "$BULK_FILES"); do echo "landed $i" >"$w/bulk/f$i.txt"; done
  git -C "$w" add -A; git -C "$w" commit -q -m "$BULK_FILES small files"
  echo b2 >>"$repo/b.txt"   # an unrelated uncommitted edit: the folder follows file by file
  dev_before="$(g rev-parse develop)"
  bgcu_pg "$w"
  for i in $(seq 1 "$SYNC_POLLS"); do [ "$(g rev-parse develop 2>/dev/null)" != "$dev_before" ] && break; alive "$cpid" || break; sleep "$SYNC_POLL"; done
  if [ "$to" = group ]; then kill -HUP -- "-$cpid" 2>/dev/null; else kill -HUP "$cpid" 2>/dev/null; fi
  wait_exit "$cpid" "$EXIT_WAIT_SECONDS" || { echo "  $tag: catch-up did not exit within $EXIT_WAIT_SECONDS s"; fails=$((fails+1)); }
  group_gone "$cpid" "$GROUP_GONE_SECONDS" || { echo "  $tag: a process of the run is still running $GROUP_GONE_SECONDS s later"; pgrep -g "$cpid" | head -n "$SHOWN_PIDS"; pkill -KILL -g "$cpid" 2>/dev/null; fails=$((fails+1)); }
  notanc "$tag: (setup) develop moved" feature/${ITEM_MAIN}-x "$dev_before"
  [ "$(g rev-parse develop)" != "$dev_before" ] || { echo "  $tag: (setup) develop never moved"; fails=$((fails+1)); }
  same "$tag: the index matches HEAD" "" "$(g diff --cached --name-only | head -n "$SHOWN_LINES" | tr '\n' ' ')"
  absent "$tag: no index.lock is left" "$repo/.git/index.lock"
  absent "$tag: the land lock is released" "$(lock)"
  same "$tag: the owner's edit is kept" "b2" "$(tail -n 1 "$repo/b.txt")"
}
hup_sync_case pid
hup_sync_case group

# --- a submodule (gitlink) in the landing: the index follows develop, nothing is written to the folder ------------------------------------------------
# gl_entry REV: the gitlink entry of `sub` in REV as "MODE SHA", empty when absent
gl_entry() { g ls-tree "$1" -- sub | awk '{ print $1, $3 }'; }
gitlink_case() {   # gitlink_case WAY (bump|add|remove) MODE (ff|squash) KIND (clean|unrelated) FOLDER (none|empty|files)
  local way="$1" mode="$2" kind="$3" folder="$4" tag="$1/$2/$3/$4" w out rc x y want
  mkrepo "gl-$way-$mode-$kind-$folder"
  g commit -q --allow-empty -m "C1"; x="$(g rev-parse HEAD~1)"; y="$(g rev-parse HEAD)"   # any two commits will do for the gitlink
  if [ "$way" != add ]; then g update-index --add --cacheinfo "$MODE_GITLINK,$x,sub"; g commit -q -m "C2: sub at X"; fi
  g branch feature/${ITEM_MAIN}-x develop; g worktree add -q "$(wt $ITEM_MAIN)" feature/${ITEM_MAIN}-x; w="$(wt $ITEM_MAIN)"
  case "$way" in
    bump)   git -C "$w" update-index --cacheinfo "$MODE_GITLINK,$y,sub" ;;
    add)    git -C "$w" update-index --add --cacheinfo "$MODE_GITLINK,$y,sub"; mkdir "$w/sub" ;;   # the empty folder of a submodule that is not set up
    remove) git -C "$w" rm -q --cached sub ;;
  esac
  git -C "$w" commit -q -m "$way sub"
  echo one >"$repo/d1.txt"; g add d1.txt; g commit -q -m "advance d1.txt"   # develop moves too, so the landing is a real merge
  case "$folder" in
    empty) mkdir -p "$repo/sub" ;;
    files) mkdir -p "$repo/sub"; echo "inside the submodule folder" >"$repo/sub/in.txt" ;;
  esac
  [ "$kind" = clean ] || echo b2 >>"$repo/b.txt"
  land_args "$mode"
  out="$(DIR="$w" cu develop ${LA[@]+"${LA[@]}"})"; rc=$?
  check "gitlink $way ($tag)" 0 "$rc"
  contains "gitlink $way ($tag): landed" "landed" "$out"
  landed "$mode" "gitlink $way ($tag): landed" feature/${ITEM_MAIN}-x
  if [ "$way" = add ]; then lacks "gitlink $way ($tag): no conflict line" "conflict:" "$out"; fi
  lacks "gitlink $way ($tag): no git error text" "fatal" "$out"
  lacks "gitlink $way ($tag): no git error text (error:)" "error:" "$out"
  same "gitlink $way ($tag): the index matches HEAD" "" "$(g diff --cached --name-only)"
  if [ "$way" = remove ]; then want=""; else want="$MODE_GITLINK $y"; fi
  same "gitlink $way ($tag): develop's entry" "$want" "$(gl_entry develop)"
  same "gitlink $way ($tag): the index entry equals develop's" "$want" "$(g ls-files -s -- sub | awk '{ print $1, $2 }')"
  same "gitlink $way ($tag): no staged change under sub" "" "$(g diff --cached --name-status -- sub)"
  case "$folder" in
    none)  [ ! -e "$repo/sub" ] || { echo "  gitlink $way ($tag): the folder or file sub was created"; fails=$((fails+1)); } ;;
    empty) [ -d "$repo/sub" ] && [ -z "$(/bin/ls -A "$repo/sub")" ] || { echo "  gitlink $way ($tag): the empty folder sub was changed"; fails=$((fails+1)); } ;;
    files) same "gitlink $way ($tag): the folder sub is untouched" "inside the submodule folder" "$(cat "$repo/sub/in.txt" 2>/dev/null)"
           same "gitlink $way ($tag): the folder sub holds only its file" "in.txt" "$(/bin/ls -A "$repo/sub" 2>/dev/null)" ;;
  esac
  if [ "$kind" = unrelated ]; then same "gitlink $way ($tag): the owner's edit is kept" "b2" "$(tail -n 1 "$repo/b.txt")"; fi
  absent "gitlink $way ($tag): the work worktree is removed" "$w"
}
gitlink_case bump ff clean empty
gitlink_case bump ff unrelated files
gitlink_case bump squash clean files
gitlink_case bump squash unrelated empty
gitlink_case remove ff unrelated files   # removal is the cheap one: ff and squash, clean and unrelated, over two runs
gitlink_case remove squash clean empty
gitlink_case add ff clean none
gitlink_case add ff unrelated files
gitlink_case add squash clean empty
gitlink_case add squash unrelated none

# =====================================================================================================================================
# --no-land: steps 1 to 5 of the flow, then stop before the landing, so /playtest checks the merged state before the owner says "merge"
# =====================================================================================================================================
# A first run: the target moved. The adapter has a `land` command that leaves a marker (it must not run) and a `check` that counts its runs.
# A released worktree (item 5) is there for `sweep`, and a process is recorded for item 7.
rm -f "$tmp/nl-counter" "$tmp/nl-land-ran"
mkrepo nl1
adapter "$(jq -nc --arg c "echo run >>$tmp/nl-counter" --arg l "echo ran >>$tmp/nl-land-ran" '{check: $c, land: $l, environments: {prod: {branch: "develop"}}}')"
work "$ITEM_RELEASED_A"; g merge -q --no-ff -m "Merge feature/${ITEM_RELEASED_A}-x into develop (item $ITEM_RELEASED_A)" -m "Refs: ${HASH}$ITEM_RELEASED_A" feature/${ITEM_RELEASED_A}-x
work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; advance d1.txt one
pnl="$(spawn)"; record "$ITEM_MAIN" "$pnl" srvnl
dev_before="$(g rev-parse develop)"; pre="$(git -C "$w" rev-parse HEAD)"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "--no-land, the target moved" 0 "$rc"
contains "says it is up to date and not landed" "catch-up: feature/${ITEM_MAIN}-x is up to date with develop and checked; not landed" "$out"
lacks "no landed line" "catch-up: landed " "$out"
lacks "no Cleaned line" "Cleaned:" "$out"
same "develop did not move" "$dev_before" "$(g rev-parse develop)"
same "a merge commit of develop is on the work branch" "$WANT_MERGE_WORDS" "$(git -C "$w" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')"
git -C "$w" merge-base --is-ancestor develop HEAD || { echo "  --no-land: the work branch lacks develop"; fails=$((fails+1)); }
git -C "$w" merge-base --is-ancestor "$pre" HEAD || { echo "  --no-land: the work commit is not kept"; fails=$((fails+1)); }
same "the main folder is untouched" "" "$(g status --porcelain)"
absent "the main folder has no work file" "$repo/work-${ITEM_MAIN}.txt"
absent "the project's land command did not run" "$tmp/nl-land-ran"
exists "the work worktree stays" "$w"; branch_kept "after --no-land" feature/${ITEM_MAIN}-x
exists "the released worktree of item 5 stays: sweep did not run" "$(wt $ITEM_RELEASED_A)"
alive "$pnl" || { echo "  --no-land: the recorded process was stopped"; fails=$((fails+1)); }
same "the row of item 7 is still in started.tsv" 1 "$(awk -F'\t' -v item="$ITEM_MAIN" '$1 == item' "$repo/.git/agent-kit/started.tsv" 2>/dev/null | wc -l | tr -d ' ')"
absent "the lock is released" "$(lock)"
same "the check ran once, on the merged tree" 1 "$(wc -l <"$tmp/nl-counter" 2>/dev/null | tr -d ' ')"
# a second run in a row: the same, and cheap
head_after="$(git -C "$w" rev-parse HEAD)"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "--no-land twice in a row" 0 "$rc"
contains "second run: nothing to merge" "catch-up: feature/${ITEM_MAIN}-x already contains develop" "$out"
contains "second run: the same final line" "catch-up: feature/${ITEM_MAIN}-x is up to date with develop and checked; not landed" "$out"
same "second run: the work branch did not move" "$head_after" "$(git -C "$w" rev-parse HEAD)"
same "second run: the ledger has the pass, nothing ran" 1 "$(wc -l <"$tmp/nl-counter" 2>/dev/null | tr -d ' ')"
absent "second run: the land command did not run" "$tmp/nl-land-ran"
alive "$pnl" || { echo "  --no-land twice: the recorded process was stopped"; fails=$((fails+1)); }
# the landing that follows, on the owner's word: as usual, with no new merge commit on the branch and no second check
sq_args "$ITEM_MAIN"; out="$(DIR="$w" cu develop "${SQ[@]}")"; rc=$?; check "the landing after --no-land" 0 "$rc"
contains "landed line" "catch-up: landed feature/${ITEM_MAIN}-x into develop at " "$out"
same "the work branch got no new commit" "$head_after" "$(g rev-parse feature/${ITEM_MAIN}-x)"
same "develop's squash commit has the checked head's tree" "$(tree_of "$head_after")" "$(tree_of develop)"
same "develop's squash commit subject" "feat: item $ITEM_MAIN (#$ITEM_MAIN)" "$(g log -1 --format=%s develop)"
same "develop's squash commit trailer" "#$ITEM_MAIN" "$(trailer develop)"
same "the check did not run again" 1 "$(wc -l <"$tmp/nl-counter" 2>/dev/null | tr -d ' ')"
exists "the main folder has the landed file" "$repo/work-${ITEM_MAIN}.txt"; same "the main folder is clean" "" "$(g status --porcelain)"
absent "the work worktree is removed" "$w"; absent "the released worktree of item 5 is swept" "$(wt $ITEM_RELEASED_A)"
contains "the Cleaned line" "Cleaned:" "$out"
wait_gone "$pnl" || { echo "  after the landing: the process of item 7 still runs"; fails=$((fails+1)); }
noadapter

# no adapter, a branch with no item id, no check to run: it still works; and a target that did not move
mkrepo nl2; g branch topic develop; g worktree add -q "$tmp/nl2-topic" topic
echo t >"$tmp/nl2-topic/t.txt"; git -C "$tmp/nl2-topic" add -A; git -C "$tmp/nl2-topic" commit -q -m "topic work"
advance d1.txt one; dev_before="$(g rev-parse develop)"
out="$(DIR="$tmp/nl2-topic" cu develop --no-land)"; rc=$?; check "--no-land, no adapter, no item" 0 "$rc"
contains "says not landed" "catch-up: topic is up to date with develop and checked; not landed" "$out"
same "no adapter: develop did not move" "$dev_before" "$(g rev-parse develop)"
same "no adapter: a merge commit is on the branch" "$WANT_MERGE_WORDS" "$(git -C "$tmp/nl2-topic" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')"
exists "no adapter: the worktree stays" "$tmp/nl2-topic"; absent "no adapter: the lock is released" "$(lock)"
mkrepo nl3; work "$ITEM_OTHER"; dev_before="$(g rev-parse develop)"; pre="$(git -C "$(wt $ITEM_OTHER)" rev-parse HEAD)"
out="$(DIR="$(wt $ITEM_OTHER)" cu develop --no-land)"; rc=$?; check "--no-land, nothing to merge" 0 "$rc"
contains "nothing to merge" "catch-up: feature/${ITEM_OTHER}-x already contains develop" "$out"
contains "not landed" "catch-up: feature/${ITEM_OTHER}-x is up to date with develop and checked; not landed" "$out"
same "nothing to merge: the branch did not move" "$pre" "$(git -C "$(wt $ITEM_OTHER)" rev-parse HEAD)"
same "nothing to merge: develop did not move" "$dev_before" "$(g rev-parse develop)"
exists "nothing to merge: the worktree stays" "$(wt $ITEM_OTHER)"

# a conflict stays in progress (exit 3); after the session resolves and commits, a rerun goes on to the stop
rm -f "$tmp/nl-land-ran"
mkrepo nl4; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
adapter "$(jq -nc --arg l "echo ran >>$tmp/nl-land-ran" '{land: $l}')"
perl -pi -e 's/^a2$/a2-work/' "$w/a.txt"; git -C "$w" commit -q -am "work edit"
perl -pi -e 's/^a2$/a2-dev/' "$repo/a.txt"; g commit -q -am "dev edit"
dev_before="$(g rev-parse develop)"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "--no-land, conflict" "$EXIT_CONFLICT" "$rc"
contains "conflict line" "conflict: a.txt" "$out"
lacks "a conflict is not a stop" "not landed" "$out"
git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || { echo "  --no-land conflict: no merge in progress"; fails=$((fails+1)); }
same "conflict: develop did not move" "$dev_before" "$(g rev-parse develop)"
absent "conflict: no lock is held" "$(lock)"
printf 'a1\nresolved\na3\na4\na5\n' >"$w/a.txt"; git -C "$w" add -A; git -C "$w" commit -q --no-edit
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "--no-land, rerun after the conflict is resolved" 0 "$rc"
contains "rerun: not landed" "catch-up: feature/${ITEM_MAIN}-x is up to date with develop and checked; not landed" "$out"
same "rerun: develop did not move" "$dev_before" "$(g rev-parse develop)"
same "rerun: the resolution is on the branch" "resolved" "$(git -C "$w" show HEAD:a.txt | sed -n 2p)"
absent "rerun: the land command did not run" "$tmp/nl-land-ran"; exists "rerun: the worktree stays" "$w"
noadapter

# checks: a red check stops with exit 1; --no-check and --check work as before
mkrepo nl5; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"; dev_before="$(g rev-parse develop)"
out="$(DIR="$w" cu develop --no-land --check 'exit 1')"; rc=$?; check "--no-land, red check" 1 "$rc"
contains "red check: says so" "catch-up: check red on" "$out"; contains "red check: nothing landed" "nothing landed" "$out"
lacks "red check: no stop line" "not landed" "$out"
same "red check: develop did not move" "$dev_before" "$(g rev-parse develop)"
same "red check: the merge commit stays on the branch" "$WANT_MERGE_WORDS" "$(git -C "$w" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')"
exists "red check: the worktree stays" "$w"; absent "red check: the lock is released" "$(lock)"
out="$(DIR="$w" cu develop --no-land --no-check)"; rc=$?; check "--no-land --no-check past a red adapter check" 0 "$rc"
contains "--no-check: not landed" "not landed" "$out"
out="$(DIR="$w" cu develop --no-land --check "pwd >$tmp/nl-cwd")"; rc=$?; check "--no-land --check CMD" 0 "$rc"
same "--check runs in the work worktree" "$w" "$(cat "$tmp/nl-cwd" 2>/dev/null)"
same "--check green: develop did not move" "$dev_before" "$(g rev-parse develop)"

# Full project checks and ad hoc overrides keep independent evidence, even on an identical revision.
mkrepo override_isolation; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
adapter '{"check": "echo FULL-CHECK-RED; exit 1"}'
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "override isolation: full check starts red" 1 "$rc"
contains "override isolation: initial full check ran" "FULL-CHECK-RED" "$out"
out="$(DIR="$w" cu develop --no-land --check 'echo OVERRIDE-GREEN')"; rc=$?
check "override isolation: quick check can pass" 0 "$rc"
contains "override isolation: quick check ran" "OVERRIDE-GREEN" "$out"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "override isolation: full check remains red" 1 "$rc"
contains "override isolation: full check still ran" "FULL-CHECK-RED" "$out"

mkrepo full_pass_isolation; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
adapter '{"check": "echo FULL-CHECK-GREEN"}'
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "full pass isolation: full check starts green" 0 "$rc"
contains "full pass isolation: initial full check ran" "FULL-CHECK-GREEN" "$out"
out="$(DIR="$w" cu develop --no-land --check 'echo OVERRIDE-RED; exit 1')"; rc=$?
check "full pass isolation: override can fail" 1 "$rc"
contains "full pass isolation: failing override ran" "OVERRIDE-RED" "$out"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "full pass isolation: full check remains green" 0 "$rc"
lacks "full pass isolation: valid full check stays cached" "FULL-CHECK-GREEN" "$out"
noadapter

# the lock and the attempt loop work as before
mkrepo nl6; work 1; advance d1.txt one; hold_lock; export AGENT_KIT_LAND_LOCK_WAIT=$LOCK_WAIT_SHORT
dev_before="$(g rev-parse develop)"
out="$(DIR="$(wt 1)" cu develop --no-land)"; rc=$?; check "--no-land, lock held by a live process" "$EXIT_LOCK_BUSY" "$rc"
contains "lock: names the holder" "$holder" "$out"
exists "lock: the other session's lock stays" "$(lock)/holder"; same "lock: develop did not move" "$dev_before" "$(g rev-parse develop)"
kill "$holder" 2>/dev/null; rm -rf "$(lock)"
unset AGENT_KIT_LAND_LOCK_WAIT
nl_mover() {   # nl_mover LIMIT: a check that moves develop (a commit in the main folder) on its first LIMIT runs
  rm -f "$tmp/nl-n"; echo "$1" >"$tmp/nl-limit"
  cat >"$tmp/nl-mover.sh" <<EOF
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
n=\$(( \$(cat "$tmp/nl-n" 2>/dev/null || echo 0) + 1 )); echo "\$n" >"$tmp/nl-n"
if [ "\$n" -le "\$(cat "$tmp/nl-limit")" ]; then
  echo "nm\$n" >"$repo/nm\$n.txt"; git -C "$repo" add "nm\$n.txt"; git -C "$repo" commit -q -m "nm\$n"
fi
exit 0
EOF
}
mkrepo nl7; work 1; nl_mover 1; export AGENT_KIT_LAND_LOCK_WAIT=$LOCK_WAIT_LONG
out="$(DIR="$(wt 1)" cu develop --no-land --check "sh $tmp/nl-mover.sh")"; rc=$?; check "--no-land, the target moves once during the check" 0 "$rc"
contains "moved: second attempt" "catch-up: develop moved; attempt 2 of 3" "$out"
contains "moved: not landed" "not landed" "$out"
same "moved: the check ran again on the merged tree" "$WANT_CHECK_RUNS_AFTER_MOVE" "$(cat "$tmp/nl-n")"
git -C "$(wt 1)" merge-base --is-ancestor develop HEAD || { echo "  moved: the branch lacks the moved develop"; fails=$((fails+1)); }
notanc "moved: nothing landed" feature/1-x develop; exists "moved: the worktree stays" "$(wt 1)"; absent "moved: the lock is released" "$(lock)"
mkrepo nl8; work 1; nl_mover "$MOVES_UNLIMITED"
out="$(DIR="$(wt 1)" cu develop --no-land --check "sh $tmp/nl-mover.sh")"; rc=$?; check "--no-land, the target moves during every check" "$EXIT_LOCK_BUSY" "$rc"
contains "three attempts" "gave up after 3 attempts" "$out"; same "three checks" "$WANT_ATTEMPTS" "$(cat "$tmp/nl-n")"
lacks "no stop line" "not landed" "$out"; absent "three attempts: the lock is released" "$(lock)"
unset AGENT_KIT_LAND_LOCK_WAIT

# --no-land and --land together is a usage error (exit 2, nothing changed); the message is not the unknown-flag one
mkrepo nl9; work "$ITEM_MAIN"; advance d1.txt one; w="$(wt $ITEM_MAIN)"
dev_before="$(g rev-parse develop)"; pre="$(git -C "$w" rev-parse HEAD)"
for combo in "--land ff --no-land" "--no-land --land ff" "--no-land --land squash --item $ITEM_MAIN" "--no-land --land project"; do
  # shellcheck disable=SC2086
  out="$(DIR="$w" cu develop $combo)"; rc=$?; check "usage error: $combo" "$EXIT_USAGE" "$rc"
  lacks "usage error ($combo): not the unknown-flag message" "unknown argument" "$out"
  contains "usage error ($combo): names --land" "--land" "$out"
  same "usage error ($combo): the work branch did not move" "$pre" "$(git -C "$w" rev-parse HEAD)"
  same "usage error ($combo): develop did not move" "$dev_before" "$(g rev-parse develop)"
  absent "usage error ($combo): no lock" "$(lock)"
done
! git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || { echo "  usage error: a merge was started"; fails=$((fails+1)); }
exists "usage error: the worktree stays" "$w"

# --- commit messages: checked when the adapter has commits_since, whatever the ledger and --no-check say ----------------------
readonly CC_SINCE='2000-01-01T00:00:00Z'
mkrepo cc1; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; dev_before="$(g rev-parse develop)"
adapter "{\"commits_since\": \"$CC_SINCE\"}"
out="$(DIR="$w" cu develop --land ff --no-check)"; rc=$?; check "commits_since: a message that is not Conventional Commits" 1 "$rc"
contains "commits_since: says why" "commit messages refused on feature/$ITEM_MAIN-x" "$out"
contains "commits_since: names the bad commit" "$(git -C "$w" rev-parse --short HEAD) the header" "$out"
same "commits_since: develop did not move" "$dev_before" "$(g rev-parse develop)"
absent "commits_since: the lock is released" "$(lock)"
git -C "$w" commit -q --amend -m "feat: work $ITEM_MAIN"
out="$(DIR="$w" cu develop --land ff --no-check)"; rc=$?; check "commits_since: a Conventional Commits message lands" 0 "$rc"
noadapter
mkrepo cc2; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"
adapter '{}'
out="$(DIR="$w" cu develop --land ff --no-check)"; rc=$?; check "no commits_since: messages are not checked" 0 "$rc"
noadapter


# --- After: nothing lands while the awaited item has not landed (kit/bin/gates/may-merge) ---------------------------------------
readonly ITEM_AWAITED=12
readonly AFTER_REASON="shares the table"
readonly AFTER_WAITS="catch-up: nothing landed; the merge waits: after $ITEM_AWAITED ($AFTER_REASON): not on develop yet"
# after_item LINE: the handoff folder of the main item with this After line, and the awaited item's folder.
after_item() {
  mkdir -p "$repo/private/features/$ITEM_MAIN-x" "$repo/private/features/$ITEM_AWAITED-y"
  echo private/ >"$repo/.git/info/exclude"
  printf 'Title: t\n%s\n' "$1" >"$repo/private/features/$ITEM_MAIN-x/item.md"
  printf 'Title: the awaited one\n' >"$repo/private/features/$ITEM_AWAITED-y/item.md"
}
adapter '{"environments": {"dev": {"branch": "develop"}}}'
mkrepo after1; work "$ITEM_MAIN"; advance d1.txt one; after_item "After: $ITEM_AWAITED ($AFTER_REASON)"
w="$(wt $ITEM_MAIN)"; dev_before="$(g rev-parse develop)"; work_before="$(git -C "$w" rev-parse HEAD)"
for mode in "" "--land ff"; do
  # shellcheck disable=SC2086
  out="$(DIR="$w" cu develop $mode)"; rc=$?; check "After ($mode): the landing is refused" 1 "$rc"
  contains "After ($mode): the line" "$AFTER_WAITS" "$out"
  same "After ($mode): develop did not move" "$dev_before" "$(g rev-parse develop)"
  same "After ($mode): nothing was merged into the work branch" "$work_before" "$(git -C "$w" rev-parse HEAD)"
  exists "After ($mode): the worktree stays" "$w"; absent "After ($mode): no lock" "$(lock)"
done
out="$(DIR="$w" cu develop --land squash --item "$ITEM_MAIN" --message-file "$(msgfile "$ITEM_MAIN")")"; rc=$?
check "After, squash: refused" 1 "$rc"; contains "After, squash: the line" "$AFTER_WAITS" "$out"
same "After, squash: develop did not move" "$dev_before" "$(g rev-parse develop)"
out="$(DIR="$w" cu develop --no-land)"; rc=$?; check "After: --no-land is not asked" 0 "$rc"
same "After: --no-land lands nothing" "$dev_before" "$(g rev-parse develop)"
# once the awaited item has landed, the same command lands
g commit -q --allow-empty -m "feat: the awaited item" -m "Refs: $HASH$ITEM_AWAITED"
out="$(DIR="$w" cu develop)"; rc=$?; check "After, landed: lands" 0 "$rc"
contains "After, landed: the landed line" "catch-up: landed feature/$ITEM_MAIN-x into develop at " "$out"
# the id can come from --item alone
mkrepo after2; after_item "After: $ITEM_AWAITED ($AFTER_REASON)"
g branch plain develop; g worktree add -q "$(wt plain)" plain; echo p >"$(wt plain)/p.txt"
git -C "$(wt plain)" add -A; git -C "$(wt plain)" commit -q -m "plain work"
out="$(DIR="$(wt plain)" cu develop --item "$ITEM_MAIN")"; rc=$?; check "After: --item gives the id" 1 "$rc"
contains "After: --item: the line" "$AFTER_WAITS" "$out"
# a line that cannot be read, a self reference and a loop: exit 2 with may-merge's text
mkrepo after3; work "$ITEM_MAIN"; w="$(wt $ITEM_MAIN)"; dev_before="$(g rev-parse develop)"
for line in "after: $ITEM_AWAITED ($AFTER_REASON)" "After: $ITEM_MAIN ($AFTER_REASON)" "loop"; do
  if [ "$line" = loop ]; then
    after_item "After: $ITEM_AWAITED ($AFTER_REASON)"
    printf 'After: %s (%s)\n' "$ITEM_MAIN" "$AFTER_REASON" >"$repo/private/features/$ITEM_AWAITED-y/item.md"
  else after_item "$line"; fi
  out="$(DIR="$w" cu develop)"; rc=$?; check "After, '$line': refused" "$EXIT_USAGE" "$rc"
  contains "After, '$line': names the item.md" "features/$ITEM_MAIN-x/item.md" "$out"
  same "After, '$line': develop did not move" "$dev_before" "$(g rev-parse develop)"
done
# a landing into another branch (a slice into its integration branch) is never asked
mkrepo after4; after_item "After: $ITEM_AWAITED ($AFTER_REASON)"; work "$ITEM_MAIN"; g branch integration develop
out="$(DIR="$(wt $ITEM_MAIN)" cu integration)"; rc=$?; check "After: another target branch is not asked" 0 "$rc"
same "After: the other target got the work" "$(g rev-parse feature/$ITEM_MAIN-x)" "$(g rev-parse integration)"
# AGENT_KIT_CATCH_UP is set (the call from a land command): not asked again
mkrepo after5; after_item "After: $ITEM_AWAITED ($AFTER_REASON)"; work "$ITEM_MAIN"
after5_head="$(g rev-parse feature/$ITEM_MAIN-x)"   # the branch goes with the landing
out="$(DIR="$(wt $ITEM_MAIN)" AGENT_KIT_CATCH_UP=1 cu develop)"; rc=$?; check "After: AGENT_KIT_CATCH_UP set, not asked" 0 "$rc"
isanc "After: AGENT_KIT_CATCH_UP set: landed" "$after5_head" develop
noadapter

# --- the landed branch goes at once: the landing names it and its commit to sweep --------------------------------------------------
# No origin, no host and no earlier cleanup: this landing is the proof.
readonly LANDED_GONE_SAY="deleted branch feature/$ITEM_MAIN-x"
# A branch is deleted only where the settings name the dev branch.
readonly DEV_ADAPTER='{"environments": {"dev": {"branch": "develop"}}}'
branch_gone() { ! g show-ref -q --verify "refs/heads/$2" || { echo "  $1: branch $2 is still there"; fails=$((fails+1)); }; }
adapter "$DEV_ADAPTER"
mkrepo gone-ff; work "$ITEM_MAIN"; advance d1.txt one
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "branch after an ff landing" 0 "$rc"
branch_gone "ff landing" "feature/$ITEM_MAIN-x"; contains "ff landing: says so" "$LANDED_GONE_SAY" "$out"
mkrepo gone-sq; work "$ITEM_MAIN"; advance d1.txt one
sq_args "$ITEM_MAIN"; out="$(DIR="$(wt $ITEM_MAIN)" cu develop "${SQ[@]}")"; rc=$?; check "branch after a squash landing" 0 "$rc"
branch_gone "squash landing" "feature/$ITEM_MAIN-x"; contains "squash landing: says so" "$LANDED_GONE_SAY" "$out"
mkrepo gone-keep; work "$ITEM_MAIN"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop --keep-worktree)"; rc=$?; check "--keep-worktree" 0 "$rc"
branch_kept "--keep-worktree: its worktree still holds it" "feature/$ITEM_MAIN-x"
mkrepo gone-noland; work "$ITEM_MAIN"
out="$(DIR="$(wt $ITEM_MAIN)" cu develop --no-land)"; branch_kept "--no-land" "feature/$ITEM_MAIN-x"
# a landing into another branch than dev is not one the branch pass can confirm
mkrepo gone-other; work "$ITEM_MAIN"; g branch side develop
out="$(DIR="$(wt $ITEM_MAIN)" cu side)"; rc=$?; check "a landing into another branch" 0 "$rc"
branch_kept "a landing into another branch keeps it" "feature/$ITEM_MAIN-x"
# a branch pass that cannot reach the host never fails the landing
mkrepo gone-fail; work "$ITEM_MAIN"; adapter '{"environments": {"dev": {"branch": "develop"}}, "code_host": {"driver": "false"}}'
out="$(DIR="$(wt $ITEM_MAIN)" cu develop)"; rc=$?; check "the branch pass fails, the landing does not" 0 "$rc"
contains "it still says landed" "catch-up: landed feature/$ITEM_MAIN-x into develop" "$out"
branch_kept "an unreachable host keeps it" "feature/$ITEM_MAIN-x"
noadapter

exit "$fails"
