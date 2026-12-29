#!/usr/bin/env bash
# kit/bin/landing/sweep: removes the worktrees and recorded processes of items that are already released (landed through a
# merge with a `Refs:` trailer that a production ref reaches). Never a handoff folder, the main folder or the worktree
# it runs in, and no branch in this mode (tests/delivery/branch-cleanup.test.sh has the branch pass). Fixture repos, items and processes are made up; the processes are `sleep 4242`, started here and
# stopped here by PID.
source "$(dirname "$0")/../lib/lib.sh"
readonly HASH='#'
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3 SLEEP_SECONDS=4242 WAIT_TRIES=60 WAIT_POLL=0.1 WANT_STARTED_ROWS=2
readonly WANT_CLEANED_SWEEP="Cleaned: 4 worktree(s), 1 process(es)" WANT_CLEANED_TWO="Cleaned: 2 worktree(s), 0 process(es)"
readonly ITEM_RELEASED=12 ITEM_DEV_ONLY=13 ITEM_FRESH=14 ITEM_DIRTY=15 ITEM_IGNORED=16 ITEM_RUNNING=17 ITEM_CURRENT=18
readonly ITEM_CUT_EARLY=98 ITEM_IN_FLIGHT=99 ITEM_MAIN_FOLDER=50 ITEM_PROD_OVERRIDE=30 ITEM_ORIGIN_ONLY=40
readonly ITEM_MERGED_CLEAN=61 ITEM_MERGED_DIRTY=62 ITEM_FRESH_AT_TIP=63 ITEM_COMMIT_AFTER_MERGE=64 ITEM_NEVER_MERGED=65
readonly ITEM_MERGED_CURRENT=66 ITEM_AT_ANCESTOR=67 ITEM_MERGED_PROD_RUNNING=68 ITEM_PROD_ONLY=69
readonly ITEM_SLICE_BY_SHA=71 ITEM_SHA_MAIN_FOLDER=72 ITEM_USAGE=81 ITEM_SLICE=51 ITEM_DEV_TIP=91 ITEM_DEV_OLD=92
readonly WANT_ONE_PARENT_WORDS=2 FOLDER_ITEM_BASE=300
readonly ITEM_SQ_DONE=101 ITEM_SQ_LATE=102 ITEM_SQ_DIRTY=103 ITEM_SQ_MERGE=104 ITEM_SQ_NONE=105 ITEM_SQ_FRESH=106
readonly ITEM_LOSS_IGNORED=111 ITEM_LOSS_HIDDEN=112 ITEM_LOSS_PARENT=113 ITEM_LOSS_NONE=114
readonly CMTAT_ARGS=3 ITEM_FIX_ROUND=5 ITEM_SLICES=8 ITEM_UNDONE=9 ITEM_EMPTY_LATER=10
readonly T_BRANCH=1700000100 T_LANDING=1700000200 T_AFTER=1700000300 T_FIX_BRANCH=1700000400 T_FIX_LANDING=1700000500
readonly ITEM_SLICE_MAIN=95 ITEM_MAIN_TIP=93 ITEM_MAIN_OLD=94 ITEM_NO_DEV_BRANCH=96 SLICE_SECOND=2 SLICE_THIRD=3 XL_ITEM_A=11
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
pids="$tmp/pids"; : >"$pids"
cleanup() {
  local p
  for p in $(cat "$pids" 2>/dev/null); do
    if ps -o command= -p "$p" 2>/dev/null | grep -q "sleep $SLEEP_SECONDS"; then kill -KILL "$p" 2>/dev/null; fi
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
# Removal is on without the setting; "all" says the same, and the section "the machine setting" has the other cases.
export AGENT_KIT_SETTINGS="$tmp/settings.json"; echo '{"remove_finished_worktrees": "all"}' >"$AGENT_KIT_SETTINGS"
# What a removal could lose is held (kit/bin/stages/held), in a made-up folder here, never in the owner's.
export AGENT_KIT_HELD="$tmp/held"
source "$src/tests/lib/held-lib.sh"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
sw="$src/kit/bin/landing/sweep"
# The kit must work with macOS bash 3.2 (empty arrays under set -u): make "env bash" mean /bin/bash when it is 3.2.
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo=""
g() { git -C "$repo" "$@"; }
run() { ( cd "${DIR:-$repo}" && "$sw" "$@" 2>&1 ); }
rcof() { ( cd "${DIR:-$repo}" && "$sw" "$@" >/dev/null 2>&1 ); echo $?; }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
# Worktrees sit in `<main folder>.worktrees/`, one of the folders where sessions make them: only those are swept (docs/new-machine.md).
wt() { echo "$repo.worktrees/wt$1"; }
# mkrepo NAME [noadapter]: main folder on develop; prod branch main; private/ and *.log are ignored.
mkrepo() {
  repo="$tmp/$1"; git init -q -b main "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  printf 'private/\n*.log\n' >"$repo/.gitignore"; echo base >"$repo/base.txt"
  if [ "${2:-}" != noadapter ]; then
    printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
  fi
  g add -A; g commit -q -m C0; g branch develop; g checkout -q develop
}
# item ID [REF]: branch feature/ID-x with one commit and a worktree for it.
item() {
  local id="$1" b="feature/$1-x" w; w="$(wt "$1")"
  g branch "$b" "${2:-develop}"; g worktree add -q "$w" "$b"
  echo "$id" >"$w/item-$id.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "work for $id"
}
# fresh ID REF: a worktree cut from REF with no commit of its own.
fresh() { local id="$1" b="feature/$1-x" w; w="$(wt "$1")"; g branch "$b" "$2"; g worktree add -q "$w" "$b"; }
# land ID: a no-ff merge into develop with the `Refs:` trailer, as the project's land command writes it.
land() {
  local id="$1" r; case "$id" in *[!0-9]*) r="Refs: $id" ;; *) r="Refs: ${HASH}$id" ;; esac
  g merge -q --no-ff -m "Merge feature/$id-x into develop (item $id)" -m "$r" "feature/$id-x"
}
release() { g checkout -q main; g merge -q --no-ff -m "Release" develop; g checkout -q develop; }
spawn() { local p; p="$(sh -c "sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; echo "$p" >>"$pids"; echo "$p"; }
alive() { kill -0 "$1" 2>/dev/null; }
wait_gone() { local i; for i in $(seq 1 "$WAIT_TRIES"); do alive "$1" || return 0; sleep "$WAIT_POLL"; done; return 1; }
lstart_of() { LC_ALL=C ps -o lstart= -p "$1" | sed 's/^ *//; s/ *$//'; }
# record ITEM PID LABEL: a row of started.tsv, written by hand so this suite does not need the `started` tool.
record() {
  mkdir -p "$repo/.git/agent-kit"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$(lstart_of "$2")" "$3" "$(date +%s)" >>"$repo/.git/agent-kit/started.tsv"
}
exists() { [ -e "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { [ ! -e "$2" ] || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
branches() { g for-each-ref --format='%(refname:short)' refs/heads | LC_ALL=C sort | tr '\n' ' '; }

# --- help and usage errors ---------------------------------------------------------------------------------------------
mkrepo r0
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help names the tool" "sweep" "$out"
out="$(run -h)"; rc=$?; check "-h" 0 "$rc"
check "unknown flag" "$EXIT_USAGE" "$(rcof --bogus)"
check "an argument it does not take" "$EXIT_USAGE" "$(rcof stray)"
check "outside a git worktree" "$EXIT_USAGE" "$(DIR="$tmp" rcof)"
out="$(run)"; rc=$?; check "nothing to do" 0 "$rc"; same "nothing to do prints nothing" "" "$out"

# --- one repo with released items, items in flight, a dirty one, and processes -----------------------------------------------
mkrepo r1
item "$ITEM_RELEASED"; item "$ITEM_DIRTY"; item "$ITEM_IGNORED"; item "$ITEM_RUNNING"; item "$ITEM_CURRENT"; item ABC-7
for i in "$ITEM_RELEASED" "$ITEM_DIRTY" "$ITEM_IGNORED" "$ITEM_RUNNING" "$ITEM_CURRENT" ABC-7; do land "$i"; done
release
item "$ITEM_DEV_ONLY"; land "$ITEM_DEV_ONLY"                  # landed on develop, not on prod
fresh "$ITEM_FRESH" develop                  # cut from the dev tip, nothing of its own
fresh "$ITEM_CUT_EARLY" "$(g rev-parse main~1)"  # cut early (develop's first commit), never moved
item "$ITEM_IN_FLIGHT"                           # work in flight, not landed
echo "uncommitted" >"$(wt $ITEM_DIRTY)/scratch.txt"        # item 15 is released but has an untracked file
echo "noise" >"$(wt $ITEM_IGNORED)/noise.log"                # item 16: only an ignored file, which does not count
mkdir -p "$repo/private/features/12-x" "$repo/private/features/13-x" "$repo/private/shipped/3-old"
for d in features/12-x features/13-x shipped/3-old; do echo "handoff" >"$repo/private/$d/playtest.md"; echo "more" >"$repo/private/$d/notes.md"; done
p17="$(spawn)"; p13="$(spawn)"; pnone="$(spawn)"
record "$ITEM_RUNNING" "$p17" srv17; record "$ITEM_DEV_ONLY" "$p13" srv13
before_branches="$(branches)"

# a dry run changes nothing and says what it would do
out="$(run --dry-run)"; rc=$?; check "--dry-run" 0 "$rc"
contains "dry run: would remove 12" "would remove" "$out"; contains "dry run names the worktree of 12" "$(wt $ITEM_RELEASED)" "$out"
contains "dry run: would stop 17" "would stop" "$out"; contains "dry run names the process" "$p17" "$out"
lacks "dry run: not the dirty one" "would remove worktree $(wt $ITEM_DIRTY)" "$out"
lacks "dry run: not the landed-on-dev one" "$(wt $ITEM_DEV_ONLY)" "$out"
for i in "$ITEM_RELEASED" "$ITEM_DIRTY" "$ITEM_IGNORED" "$ITEM_RUNNING" "$ITEM_CURRENT" ABC-7 "$ITEM_DEV_ONLY" "$ITEM_FRESH" "$ITEM_CUT_EARLY" "$ITEM_IN_FLIGHT"; do exists "dry run keeps worktree $i" "$(wt $i)"; done
alive "$p17" || { echo "  dry run stopped a process"; fails=$((fails+1)); }
[ -s "$repo/.git/agent-kit/started.tsv" ] && [ "$(wc -l <"$repo/.git/agent-kit/started.tsv" | tr -d ' ')" = "$WANT_STARTED_ROWS" ] || { echo "  dry run changed started.tsv"; fails=$((fails+1)); }
absent "dry run wrote sweep-named.tsv" "$repo/.git/agent-kit/sweep-named.tsv"
# --dry-run names every worktree that stays with its reason, each time it runs
contains "dry run names the dirty worktree with its reason" "kept $(wt $ITEM_DIRTY): uncommitted files" "$out"
out="$(run --dry-run)"; contains "dry run names it again" "kept $(wt $ITEM_DIRTY): uncommitted files" "$out"
absent "a second dry run wrote sweep-named.tsv" "$repo/.git/agent-kit/sweep-named.tsv"

# a real run from inside worktree 18 (a released one): it stays, the other clean released ones go
out="$( cd "$(wt $ITEM_CURRENT)" && "$sw" 2>&1 )"; rc=$?; check "sweep" 0 "$rc"
for i in "$ITEM_RELEASED" "$ITEM_IGNORED" "$ITEM_RUNNING" ABC-7; do
  contains "removed worktree $i" "removed worktree $(wt $i) (feature/$i-x)" "$out"
  absent "worktree $i" "$(wt $i)"
done
contains "stopped the process of item 17" "stopped $p17 srv17" "$out"
wait_gone "$p17" || { echo "  the process of item 17 still runs"; fails=$((fails+1)); }
lacks "a normal run prints no kept line for the dirty released worktree" "kept " "$out"
lacks "a normal run does not name the dirty released worktree" "$(wt $ITEM_DIRTY)" "$out"
lacks "the current worktree is not removed" "removed worktree $(wt $ITEM_CURRENT)" "$out"
exists "the worktree it ran in" "$(wt $ITEM_CURRENT)"
exists "the dirty worktree" "$(wt $ITEM_DIRTY)"; exists "its untracked file" "$(wt $ITEM_DIRTY)/scratch.txt"
for i in "$ITEM_DEV_ONLY" "$ITEM_FRESH" "$ITEM_CUT_EARLY" "$ITEM_IN_FLIGHT"; do exists "worktree $i (not released)" "$(wt $i)"; done
lacks "13 is only on dev" "$(wt $ITEM_DEV_ONLY)" "$out"; lacks "14 is fresh" "$(wt $ITEM_FRESH)" "$out"; lacks "98 was cut early" "$(wt $ITEM_CUT_EARLY)" "$out"; lacks "99 is in flight" "$(wt $ITEM_IN_FLIGHT)" "$out"
alive "$p13" || { echo "  the process of item 13 (landed on dev only) was stopped"; fails=$((fails+1)); }
alive "$pnone" || { echo "  a process with no row was stopped"; fails=$((fails+1)); }
last="$(tail -n 1 <<<"$out")"
same "last line counts what it did" "$WANT_CLEANED_SWEEP" "$last"
same "branches are never deleted" "$before_branches" "$(branches)"
for d in features/12-x features/13-x shipped/3-old; do
  exists "handoff folder $d" "$repo/private/$d"; exists "its playtest.md" "$repo/private/$d/playtest.md"; exists "its notes.md" "$repo/private/$d/notes.md"
done
exists "the main folder" "$repo"
absent "a normal run does not write sweep-named.tsv" "$repo/.git/agent-kit/sweep-named.tsv"
grep -q "$p13" "$repo/.git/agent-kit/started.tsv" 2>/dev/null || { echo "  the row of item 13 is gone"; fails=$((fails+1)); }
! grep -q "$p17" "$repo/.git/agent-kit/started.tsv" 2>/dev/null || { echo "  the row of item 17 is still there"; fails=$((fails+1)); }

# from the main folder: 18 goes now; the dirty one was named once and is not named again
out="$(run)"; rc=$?; check "second sweep, from the main folder" 0 "$rc"
contains "now $ITEM_CURRENT goes" "removed worktree $(wt $ITEM_CURRENT) (feature/${ITEM_CURRENT}-x)" "$out"
lacks "the dirty worktree is not named" "$(wt $ITEM_DIRTY)" "$out"
same "Cleaned counts one worktree" "Cleaned: 1 worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
out="$(run)"; rc=$?; check "third sweep" 0 "$rc"; same "nothing to do prints nothing, not even the kept line" "" "$out"
# a held worktree's memory is gone: a file where an old run kept its record changes nothing
mkdir -p "$repo/.git/agent-kit"; printf '%s\t%s\t%s\n' "$(wt $ITEM_DIRTY)" "$(git -C "$(wt $ITEM_DIRTY)" rev-parse HEAD)" "uncommitted files" >"$repo/.git/agent-kit/sweep-named.tsv"
out="$(run --dry-run)"; contains "an old sweep-named.tsv is not read: the dry run names it all the same" "kept $(wt $ITEM_DIRTY): uncommitted files" "$out"
rm -f "$repo/.git/agent-kit/sweep-named.tsv"
# once its file is gone the worktree is clean and goes
rm "$(wt $ITEM_DIRTY)/scratch.txt"
out="$(run)"; rc=$?; check "sweep after cleaning the file" 0 "$rc"
contains "now $ITEM_DIRTY goes" "removed worktree $(wt $ITEM_DIRTY) (feature/${ITEM_DIRTY}-x)" "$out"
absent "worktree $ITEM_DIRTY" "$(wt $ITEM_DIRTY)"
same "branches still all there" "$before_branches" "$(branches)"
exists "handoff folder still there" "$repo/private/features/12-x/playtest.md"

# a missing jq with an adapter in the repo is a refusal
nojq_bin "$tmp/nojq"
out="$( cd "$repo" && PATH="$tmp/nojq" "$sw" 2>&1 )"; rc=$?; check "no jq, adapter present" "$EXIT_USAGE" "$rc"; contains "says jq" "jq" "$out"

# --- the main folder is never removed, even when it sits at a released commit -------------------------------------------------
mkrepo r2
item "$ITEM_RELEASED"; item "$ITEM_MAIN_FOLDER"; land "$ITEM_RELEASED"; release
g checkout -q --detach feature/${ITEM_RELEASED}-x
out="$( cd "$(wt $ITEM_MAIN_FOLDER)" && "$sw" 2>&1 )"; rc=$?; check "main folder at a released commit" 0 "$rc"
contains "the worktree of 12 goes" "removed worktree $(wt $ITEM_RELEASED)" "$out"
lacks "the main folder is not listed for removal" "removed worktree $repo " "$out"
exists "the main folder" "$repo/.git"
same "the main folder still holds its commit" "$(g rev-parse feature/${ITEM_RELEASED}-x)" "$(g rev-parse HEAD)"
exists "the worktree it ran in" "$(wt $ITEM_MAIN_FOLDER)"

# --- --prod: a ref given by the caller replaces the default -------------------------------------------------------------------
mkrepo r3
item "$ITEM_PROD_OVERRIDE"; land "$ITEM_PROD_OVERRIDE"                  # on develop only
out="$(run)"; rc=$?; check "default prod: item landed on dev only" 0 "$rc"; same "nothing happens" "" "$out"
exists "worktree $ITEM_PROD_OVERRIDE" "$(wt $ITEM_PROD_OVERRIDE)"
out="$(run --prod develop)"; rc=$?; check "--prod develop" 0 "$rc"
contains "now released" "removed worktree $(wt $ITEM_PROD_OVERRIDE) (feature/${ITEM_PROD_OVERRIDE}-x)" "$out"
g show-ref -q --verify refs/heads/feature/${ITEM_PROD_OVERRIDE}-x || { echo "  the branch of 30 was deleted"; fails=$((fails+1)); }

# --- no adapter: the prod branch is main, and origin/main counts ------------------------------------------------------------------
mkrepo r4 noadapter
item "$ITEM_ORIGIN_ONLY"; land "$ITEM_ORIGIN_ONLY"
base="$(g rev-parse main)"; release
git init -q --bare "$tmp/r4-origin.git"; g remote add origin "$tmp/r4-origin.git"; g push -q origin main
g update-ref refs/heads/main "$base" "$(g rev-parse main)"      # the local main has not got the release; origin/main has
out="$(run)"; rc=$?; check "released on origin/main only" 0 "$rc"
contains "removed through origin/main" "removed worktree $(wt $ITEM_ORIGIN_ONLY) (feature/${ITEM_ORIGIN_ONLY}-x)" "$out"
g show-ref -q --verify refs/heads/feature/${ITEM_ORIGIN_ONLY}-x || { echo "  the branch of 40 was deleted"; fails=$((fails+1)); }

# --- --merged-into: the worktrees of slice branches that a --no-ff merge brought into BRANCH ----------------------------
# The /build stage merges each slice branch into the item's integration branch and removes that slice's worktree through
# this tool. No `Refs:` trailer is needed; the prod-ref scan and the stop of recorded processes do not run in this mode.
mkrepo r5
iw="$tmp/r5-integ"
mi() { git -C "$iw" merge -q --no-ff -m "Merge feature/$1-x into integ" "feature/$1-x"; }
item "$ITEM_MERGED_CLEAN"; item "$ITEM_MERGED_DIRTY"; item "$ITEM_COMMIT_AFTER_MERGE"; item "$ITEM_NEVER_MERGED"; item "$ITEM_MERGED_CURRENT"; item "$ITEM_MERGED_PROD_RUNNING"; item "$ITEM_PROD_ONLY"
g branch integ develop; g worktree add -q "$iw" integ
land "$ITEM_MERGED_PROD_RUNNING"; land "$ITEM_PROD_ONLY"; release                       # 68 and 69 are released to prod with a Refs trailer; integ does not have them yet
for i in "$ITEM_MERGED_CLEAN" "$ITEM_MERGED_DIRTY" "$ITEM_COMMIT_AFTER_MERGE" "$ITEM_MERGED_CURRENT" "$ITEM_MERGED_PROD_RUNNING"; do mi "$i"; done       # five slices merged into integ with --no-ff, no trailer
echo "later" >"$(wt $ITEM_COMMIT_AFTER_MERGE)/later.txt"; git -C "$(wt $ITEM_COMMIT_AFTER_MERGE)" add -A; git -C "$(wt $ITEM_COMMIT_AFTER_MERGE)" commit -q -m "after the merge"
fresh "$ITEM_FRESH_AT_TIP" integ                                   # cut from the integration tip
fresh "$ITEM_AT_ANCESTOR" integ~1                                 # cut from an ancestor of integ
echo "uncommitted" >"$(wt $ITEM_MERGED_DIRTY)/scratch.txt"       # merged, with an untracked file
p68="$(spawn)"; record "$ITEM_MERGED_PROD_RUNNING" "$p68" srv68           # 68 is released on prod too: its process must survive this mode
before_branches="$(branches)"
named="$repo/.git/agent-kit/sweep-named.tsv"
keepers() { local i; for i in "$ITEM_FRESH_AT_TIP" "$ITEM_COMMIT_AFTER_MERGE" "$ITEM_NEVER_MERGED" "$ITEM_AT_ANCESTOR" "$ITEM_PROD_ONLY"; do exists "$1: worktree $i" "$(wt $i)"; done; exists "$1: the integration worktree" "$iw"; exists "$1: the main folder" "$repo/.git"; }

# a dry run says what it would do and changes nothing
out="$(run --merged-into integ --dry-run)"; rc=$?; check "--merged-into --dry-run" 0 "$rc"
for i in "$ITEM_MERGED_CLEAN" "$ITEM_MERGED_CURRENT" "$ITEM_MERGED_PROD_RUNNING"; do contains "dry run: would remove $i" "would remove worktree $(wt $i) (feature/$i-x)" "$out"; done
lacks "dry run: not the dirty one" "would remove worktree $(wt $ITEM_MERGED_DIRTY)" "$out"
for i in "$ITEM_FRESH_AT_TIP" "$ITEM_COMMIT_AFTER_MERGE" "$ITEM_NEVER_MERGED" "$ITEM_AT_ANCESTOR" "$ITEM_PROD_ONLY"; do lacks "dry run: not $i" "$(wt $i)" "$out"; done
lacks "dry run: not the integration worktree" "$iw" "$out"
lacks "dry run: no process is stopped" "would stop" "$out"
lacks "dry run: it is not the unknown-argument error" "unknown argument" "$out"
for i in "$ITEM_MERGED_CLEAN" "$ITEM_MERGED_DIRTY" "$ITEM_MERGED_CURRENT" "$ITEM_MERGED_PROD_RUNNING"; do exists "dry run keeps worktree $i" "$(wt $i)"; done
keepers "dry run"
alive "$p68" || { echo "  dry run stopped a process"; fails=$((fails+1)); }
absent "dry run wrote sweep-named.tsv" "$named"
contains "dry run names the dirty merged worktree with its reason" "kept $(wt $ITEM_MERGED_DIRTY): uncommitted files" "$out"

# a real run from inside merged worktree 66: it stays; the clean merged ones go, the dirty one is named once
out="$(DIR="$(wt $ITEM_MERGED_CURRENT)" run --merged-into integ)"; rc=$?; check "--merged-into, from inside a merged worktree" 0 "$rc"
for i in "$ITEM_MERGED_CLEAN" "$ITEM_MERGED_PROD_RUNNING"; do
  contains "removed worktree $i" "removed worktree $(wt $i) (feature/$i-x)" "$out"
  absent "worktree $i" "$(wt $i)"
done
lacks "the worktree it runs in is not removed" "removed worktree $(wt $ITEM_MERGED_CURRENT)" "$out"
exists "the worktree it ran in" "$(wt $ITEM_MERGED_CURRENT)"
lacks "a normal run prints no kept line" "kept " "$out"
lacks "the dirty merged worktree is not named" "$(wt $ITEM_MERGED_DIRTY)" "$out"
exists "the dirty worktree" "$(wt $ITEM_MERGED_DIRTY)"; exists "its untracked file" "$(wt $ITEM_MERGED_DIRTY)/scratch.txt"
lacks "worktree 63 (cut from the tip) is not listed" "$(wt $ITEM_FRESH_AT_TIP)" "$out"
lacks "worktree 64 (a commit after its merge) is not listed" "$(wt $ITEM_COMMIT_AFTER_MERGE)" "$out"
lacks "worktree 65 (never merged) is not listed" "$(wt $ITEM_NEVER_MERGED)" "$out"
lacks "worktree 67 (cut from an ancestor) is not listed" "$(wt $ITEM_AT_ANCESTOR)" "$out"
lacks "worktree 69 (released on prod only) is not listed" "$(wt $ITEM_PROD_ONLY)" "$out"
lacks "the integration worktree is not listed" "$iw" "$out"
keepers "real run"
same "last line counts the worktrees and no process" "$WANT_CLEANED_TWO" "$(tail -n 1 <<<"$out")"
lacks "no process is stopped" "stopped" "$out"
alive "$p68" || { echo "  the process of item 68 (released on prod) was stopped"; fails=$((fails+1)); }
grep -q "$p68" "$repo/.git/agent-kit/started.tsv" 2>/dev/null || { echo "  the row of item 68 is gone from started.tsv"; fails=$((fails+1)); }
same "branches are never deleted" "$before_branches" "$(branches)"
absent "a normal run does not write sweep-named.tsv" "$named"

# from the main folder: 66 goes now; the dirty one is not named again
out="$(run --merged-into integ)"; rc=$?; check "second --merged-into, from the main folder" 0 "$rc"
contains "now $ITEM_MERGED_CURRENT goes" "removed worktree $(wt $ITEM_MERGED_CURRENT) (feature/${ITEM_MERGED_CURRENT}-x)" "$out"
lacks "the dirty worktree is not named again" "$(wt $ITEM_MERGED_DIRTY)" "$out"
same "Cleaned counts one worktree" "Cleaned: 1 worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
keepers "second run"
out="$(run --merged-into integ)"; rc=$?; check "third --merged-into" 0 "$rc"; same "nothing to do prints nothing, not even the kept line" "" "$out"
# once its file is gone the dirty one is clean and goes
rm "$(wt $ITEM_MERGED_DIRTY)/scratch.txt"
out="$(run --merged-into integ)"; rc=$?; check "--merged-into after cleaning the file" 0 "$rc"
contains "now $ITEM_MERGED_DIRTY goes" "removed worktree $(wt $ITEM_MERGED_DIRTY) (feature/${ITEM_MERGED_DIRTY}-x)" "$out"
absent "worktree $ITEM_MERGED_DIRTY" "$(wt $ITEM_MERGED_DIRTY)"
keepers "last run"
same "branches still all there" "$before_branches" "$(branches)"
alive "$p68" || { echo "  the process of item 68 was stopped by a later run"; fails=$((fails+1)); }

# the main folder is never removed, even when it sits on a merged slice commit; BRANCH may be any commit-ish
mkrepo r6
iw="$tmp/r6-integ"
item "$ITEM_SLICE_BY_SHA"; item "$ITEM_SHA_MAIN_FOLDER"
g branch integ develop; g worktree add -q "$iw" integ; mi "$ITEM_SLICE_BY_SHA"
g checkout -q --detach feature/${ITEM_SLICE_BY_SHA}-x
out="$( cd "$(wt $ITEM_SHA_MAIN_FOLDER)" && "$sw" --merged-into "$(git -C "$iw" rev-parse integ)" 2>&1 )"; rc=$?; check "main folder on a merged commit, BRANCH is a sha" 0 "$rc"
contains "the worktree of 71 goes" "removed worktree $(wt $ITEM_SLICE_BY_SHA) (feature/${ITEM_SLICE_BY_SHA}-x)" "$out"
lacks "the main folder is not listed for removal" "removed worktree $repo " "$out"
exists "the main folder" "$repo/.git"
same "the main folder still holds its commit" "$(g rev-parse feature/${ITEM_SLICE_BY_SHA}-x)" "$(g rev-parse HEAD)"
exists "the worktree it ran in" "$(wt $ITEM_SHA_MAIN_FOLDER)"; exists "the integration worktree" "$iw"
g show-ref -q --verify refs/heads/feature/${ITEM_SLICE_BY_SHA}-x || { echo "  the branch of 71 was deleted"; fails=$((fails+1)); }

# usage errors: the message is not the unknown-argument one
mkrepo r7
item "$ITEM_USAGE"
out="$(run --merged-into no-such-branch)"; rc=$?; check "--merged-into a name that is not a commit" "$EXIT_USAGE" "$rc"
contains "names the bad ref" "no-such-branch" "$out"; lacks "it is not the unknown-argument error" "unknown argument" "$out"
out="$(run --merged-into)"; rc=$?; check "--merged-into without a value" "$EXIT_USAGE" "$rc"
lacks "missing value: not the unknown-argument error" "unknown argument" "$out"
out="$(run --merged-into develop --prod main)"; rc=$?; check "--merged-into with --prod" "$EXIT_USAGE" "$rc"
lacks "with --prod: not the unknown-argument error" "unknown argument" "$out"; lacks "with --prod: nothing is removed" "removed worktree" "$out"
out="$(run --prod main --merged-into develop)"; rc=$?; check "--prod then --merged-into" "$EXIT_USAGE" "$rc"
lacks "--prod first: not the unknown-argument error" "unknown argument" "$out"
exists "worktree 81 after the usage errors" "$(wt $ITEM_USAGE)"
out="$(run --merged-into develop)"; rc=$?; check "--merged-into develop with nothing merged" 0 "$rc"; same "nothing to do prints nothing" "" "$out"
exists "worktree 81 (cut from develop, no merge)" "$(wt $ITEM_USAGE)"

# --- --merged-into never removes a worktree that sits in the dev branch -------------------------------------------
# develop moves; another session starts an item on develop and has made no commit yet; the integration branch merges a slice and
# the re-sync step merges develop (`git merge develop`) before or after it. The merge of develop brings dev commits into the
# second-parent side of the integration branch, so a worktree at a dev commit looks "merged" -- it is not a slice. The dev branch is
# environments.dev.branch of the adapter, default main. A slice worktree whose HEAD is not in the dev branch is still removed.
dc() { echo "$1" >"$repo/dev-$1.txt"; g add -A; g commit -q -m "dev $1"; }   # a commit on the branch the main folder has out
# devscene NAME BEFORE|AFTER: dev has d1 and d2; slice 51 is cut at d1, worktrees 91 (d2) and 92 (d1) have no commit of their own;
# integration branch integ is cut before d1 and gets the slice and a merge of develop, in the order the second word says.
devscene() {
  mkrepo "$1"; iw="$tmp/$1-integ"
  g branch integ develop; g worktree add -q "$iw" integ
  dc d1; item "$ITEM_SLICE"; dc d2
  fresh "$ITEM_DEV_TIP" develop                                # started on develop's tip, no commit yet
  fresh "$ITEM_DEV_OLD" develop~1                              # at d1, an older dev commit that the slice was cut from too
  if [ "$2" = BEFORE ]; then git -C "$iw" merge -q --no-ff -m "Merge develop into integ" develop; fi
  git -C "$iw" merge -q --no-ff -m "Merge feature/${ITEM_SLICE}-x into integ" feature/${ITEM_SLICE}-x
  if [ "$2" = AFTER ]; then git -C "$iw" merge -q --no-ff -m "Merge develop into integ" develop; fi
}
for when in AFTER BEFORE; do
  devscene "r8${when}" "$when"; before_branches="$(branches)"
  out="$(run --merged-into integ --dry-run)"; rc=$?; check "--merged-into --dry-run, develop merged $when the slice" 0 "$rc"
  contains "$when, dry run: the slice worktree" "would remove worktree $(wt $ITEM_SLICE) (feature/${ITEM_SLICE}-x)" "$out"
  lacks "$when, dry run: not the worktree at the dev tip" "$(wt $ITEM_DEV_TIP)" "$out"
  lacks "$when, dry run: not the worktree at an older dev commit" "$(wt $ITEM_DEV_OLD)" "$out"
  out="$(run --merged-into integ)"; rc=$?; check "--merged-into, develop merged $when the slice" 0 "$rc"
  contains "$when: the slice worktree goes" "removed worktree $(wt $ITEM_SLICE) (feature/${ITEM_SLICE}-x)" "$out"
  absent "$when: worktree $ITEM_SLICE" "$(wt $ITEM_SLICE)"
  lacks "$when: not the worktree at the dev tip" "$(wt $ITEM_DEV_TIP)" "$out"
  lacks "$when: not the worktree at an older dev commit" "$(wt $ITEM_DEV_OLD)" "$out"
  same "$when: Cleaned counts the slice only" "Cleaned: 1 worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
  exists "$when: worktree 91 (dev tip)" "$(wt $ITEM_DEV_TIP)"; exists "$when: worktree 92 (older dev commit)" "$(wt $ITEM_DEV_OLD)"; exists "$when: the integration worktree" "$iw"
  out="$(run --merged-into integ)"; rc=$?; check "--merged-into again, $when" 0 "$rc"; same "$when: nothing left to do prints nothing" "" "$out"
  exists "$when, again: worktree $ITEM_DEV_TIP" "$(wt $ITEM_DEV_TIP)"; exists "$when, again: worktree $ITEM_DEV_OLD" "$(wt $ITEM_DEV_OLD)"
  same "$when: on a first run, slices merged before it keep their branches" "$before_branches" "$(branches)"
done

# no adapter: the dev branch is main
mkrepo r9 noadapter
iw="$tmp/r9-integ"; g branch integ main; g worktree add -q "$iw" integ
g checkout -q main; dc m1; g checkout -q develop
item "$ITEM_SLICE_MAIN" main                                      # a slice cut from main at m1
g checkout -q main; dc m2; g checkout -q develop
fresh "$ITEM_MAIN_TIP" main; fresh "$ITEM_MAIN_OLD" main~1
mi "$ITEM_SLICE_MAIN"; git -C "$iw" merge -q --no-ff -m "Merge main into integ" main
out="$(run --merged-into integ)"; rc=$?; check "--merged-into, dev branch is the default main" 0 "$rc"
contains "default main: the slice worktree goes" "removed worktree $(wt $ITEM_SLICE_MAIN) (feature/${ITEM_SLICE_MAIN}-x)" "$out"
lacks "default main: not the worktree at the main tip" "$(wt $ITEM_MAIN_TIP)" "$out"; lacks "default main: not the worktree at an older main commit" "$(wt $ITEM_MAIN_OLD)" "$out"
exists "default main: worktree 93" "$(wt $ITEM_MAIN_TIP)"; exists "default main: worktree 94" "$(wt $ITEM_MAIN_OLD)"

# the adapter names a dev branch that does not exist here: no special rule, the slice goes as before
mkrepo r10
printf '{"environments": {"dev": {"branch": "trunk"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
iw="$tmp/r10-integ"; item "$ITEM_NO_DEV_BRANCH"; g branch integ develop; g worktree add -q "$iw" integ; mi "$ITEM_NO_DEV_BRANCH"
out="$(run --merged-into integ)"; rc=$?; check "--merged-into, dev branch absent locally" 0 "$rc"
contains "no dev branch: the slice worktree goes" "removed worktree $(wt $ITEM_NO_DEV_BRANCH) (feature/${ITEM_NO_DEV_BRANCH}-x)" "$out"
absent "no dev branch: worktree 96" "$(wt $ITEM_NO_DEV_BRANCH)"

# --- --merged-into in the XL flow -------------------------------------------------------------------------------
# An XL parent has a planning branch P cut from main, with a worktree. Child A's integration branch (cut from P) lands in main
# with a --no-ff merge carrying `Refs:`; that merge holds P in its second-parent side only. Child C's integration branch (cut from
# P) brings main in and merges slice branches. Child D's planning worktree was just cut from P and has no commit. Sweeping C's
# slices must remove those slice worktrees and nothing else: not the parent's, not D's. The dev branch is main (no adapter).
cm() { echo "$2" >"$1/x-$2.txt"; git -C "$1" add -A; git -C "$1" commit -q -m "$2"; }   # cm DIR NAME: one commit in a worktree
# xlscene NAME: main folder on main; parent P and its worktree; A landed in main; C (worktree cw) and D (worktree dw) cut from P.
xlscene() {
  mkrepo "$1" noadapter; g checkout -q main
  pw="$tmp/$1-parent"; cw="$tmp/$1-c"; dw="$tmp/$1-d"
  g worktree add -q -b feature/10-parent "$pw" main; cm "$pw" p1
  g worktree add -q -b feature/11-a "$tmp/$1-a" feature/10-parent; cm "$tmp/$1-a" a1; g worktree remove "$tmp/$1-a"
  g merge -q --no-ff -m "Merge feature/11-a into main (item $XL_ITEM_A)" -m "Refs: ${HASH}$XL_ITEM_A" feature/11-a
  g worktree add -q -b feature/12-c "$cw" feature/10-parent
  g worktree add -q -b feature/13-d "$dw" feature/10-parent
}
# slice N: a slice branch cut from C's current tip, with a worktree and one commit.
slice() { g worktree add -q -b "slice/12-$1" "$tmp/${repo##*/}-s$1" feature/12-c; cm "$tmp/${repo##*/}-s$1" "s$1"; }
sw_() { echo "$tmp/${repo##*/}-s$1"; }
xlkeep() {   # xlkeep LABEL: the parent, D and C's own worktree and the main folder are all still there
  exists "$1: the parent's planning worktree" "$pw"; exists "$1: D's fresh worktree" "$dw"
  exists "$1: C's integration worktree" "$cw"; exists "$1: the main folder" "$repo/.git"
}

# 1. C brings main in (a fast-forward here: C has no commit of its own), then merges one slice; run from C's worktree
xlscene r11; slice 1; before_branches="$(branches)"
git -C "$cw" merge -q --no-edit main; git -C "$cw" merge -q --no-ff -m "Merge slice/12-1 into C" slice/12-1
out="$(DIR="$cw" run --merged-into feature/12-c --dry-run)"; rc=$?; check "XL --merged-into --dry-run" 0 "$rc"
contains "XL, dry run: the slice worktree" "would remove worktree $(sw_ 1) (slice/12-1)" "$out"
lacks "XL, dry run: not the parent's worktree" "$pw" "$out"; lacks "XL, dry run: not D's worktree" "$dw" "$out"
exists "XL, dry run keeps the slice worktree" "$(sw_ 1)"; xlkeep "XL dry run"
out="$(DIR="$cw" run --merged-into feature/12-c)"; rc=$?; check "XL --merged-into, from C's worktree" 0 "$rc"
contains "XL: the slice worktree goes" "removed worktree $(sw_ 1) (slice/12-1)" "$out"
absent "XL: the slice worktree" "$(sw_ 1)"
lacks "XL: not the parent's worktree" "$pw" "$out"; lacks "XL: not D's worktree" "$dw" "$out"
same "XL: Cleaned counts the slice only" "Cleaned: 1 worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
xlkeep "XL"
out="$(DIR="$cw" run --merged-into feature/12-c)"; rc=$?; check "XL --merged-into again" 0 "$rc"; same "XL: a rerun prints nothing" "" "$out"
xlkeep "XL rerun"
same "XL: branches are never deleted" "$before_branches" "$(branches)"

# 2. C has commits of its own: slice 1 merged, then main brought in with a real merge, then a second slice merged; from the main folder
xlscene r12; cm "$cw" c1; slice 1
git -C "$cw" merge -q --no-ff -m "Merge slice/12-1 into C" slice/12-1
git -C "$cw" merge -q --no-edit main
slice "$SLICE_SECOND"; git -C "$cw" merge -q --no-ff -m "Merge slice/12-2 into C" slice/12-2
slice "$SLICE_THIRD"                                            # never merged
before_branches="$(branches)"
out="$(run --merged-into feature/12-c)"; rc=$?; check "XL --merged-into, from the main folder" 0 "$rc"
contains "XL second slice: the slice merged before main goes" "removed worktree $(sw_ 1) (slice/12-1)" "$out"
contains "XL second slice: the slice merged after main goes" "removed worktree $(sw_ $SLICE_SECOND) (slice/12-2)" "$out"
absent "XL second slice: worktree 1" "$(sw_ 1)"; absent "XL second slice: worktree 2" "$(sw_ $SLICE_SECOND)"
lacks "XL second slice: not the parent's worktree" "$pw" "$out"; lacks "XL second slice: not D's worktree" "$dw" "$out"
lacks "XL second slice: not the unmerged slice" "$(sw_ $SLICE_THIRD)" "$out"
same "XL second slice: Cleaned counts both slices" "$WANT_CLEANED_TWO" "$(tail -n 1 <<<"$out")"
exists "XL second slice: the unmerged slice worktree" "$(sw_ $SLICE_THIRD)"; xlkeep "XL second slice"
out="$(run --merged-into feature/12-c)"; rc=$?; check "XL second slice, again" 0 "$rc"; same "XL second slice: a rerun prints nothing" "" "$out"
same "XL second slice: branches are never deleted" "$before_branches" "$(branches)"

# 3. the dev branch is fast-forwarded to an integration branch that had merged it (catch-up --land ff); a worktree cut from the old dev
#    tip, one cut from the new tip and the landed integration branch's own worktree all stay
mkrepo r13 noadapter; g checkout -q main
jw="$tmp/r13-j"; zw="$tmp/r13-z"; yw="$tmp/r13-y"; iw="$tmp/r13-i"
g worktree add -q -b feature/20-j "$jw" main; cm "$jw" j1
dc d1
g worktree add -q -b feature/21-z "$zw" main        # cut from main at d1, no commit yet
g worktree add -q -b feature/22-i "$iw" main        # the integration branch that sweeps
git -C "$jw" merge -q --no-edit main; g merge -q --ff-only feature/20-j   # J merged main; main fast-forwards to J
g worktree add -q -b feature/24-y "$yw" main        # cut from the new main tip
git -C "$iw" merge -q --no-edit main
before_branches="$(branches)"
out="$(DIR="$iw" run --merged-into feature/22-i)"; rc=$?; check "--merged-into after a fast-forwarded dev branch" 0 "$rc"
lacks "ff: not the worktree cut from the old dev tip" "$zw" "$out"; lacks "ff: not the worktree cut from the new dev tip" "$yw" "$out"
lacks "ff: not the landed branch's worktree" "$jw" "$out"; lacks "ff: nothing is removed" "removed worktree" "$out"
exists "ff: the worktree cut from the old dev tip" "$zw"; exists "ff: the worktree cut from the new dev tip" "$yw"
exists "ff: the landed branch's worktree" "$jw"; exists "ff: the integration worktree" "$iw"
out="$(run --merged-into feature/22-i)"; rc=$?; check "--merged-into after a fast-forwarded dev branch, from the main folder" 0 "$rc"
same "ff: nothing to do prints nothing" "" "$out"
exists "ff, main folder: the worktree cut from the old dev tip" "$zw"; exists "ff, main folder: the worktree cut from the new dev tip" "$yw"
same "ff: branches are never deleted" "$before_branches" "$(branches)"

# --- a branch that landed as one squash commit ---------------------------------------------------------------------------------
# landsq ID: the project's land command squashes: one commit with one parent and the `Refs:` trailer, built with git merge --squash.
landsq() { g merge -q --squash "feature/$1-x" && g commit -q -m "feat: item $1" -m "Refs: ${HASH}$1"; }
# more ID: a second commit on the branch of item ID.
more() { echo "more $1" >"$(wt "$1")/more-$1.txt"; git -C "$(wt "$1")" add -A; git -C "$(wt "$1")" commit -q -m "more for $1"; }
mkrepo rsq
item "$ITEM_SQ_DONE"; more "$ITEM_SQ_DONE"
item "$ITEM_SQ_LATE"; more "$ITEM_SQ_LATE"
item "$ITEM_SQ_DIRTY"; more "$ITEM_SQ_DIRTY"
item "$ITEM_SQ_MERGE"
item "$ITEM_SQ_NONE"
landsq "$ITEM_SQ_DONE"; landsq "$ITEM_SQ_LATE"; landsq "$ITEM_SQ_DIRTY"; land "$ITEM_SQ_MERGE"
same "the squash landing has one parent" "$WANT_ONE_PARENT_WORDS" "$(g rev-list --parents -n 1 "develop~1" | wc -w | tr -d ' ')"
g commit -q --allow-empty -m "fix: on develop" -m "Refs: ${HASH}$ITEM_SQ_FRESH"   # item 106 has a landing, its new branch no work yet
fresh "$ITEM_SQ_FRESH" develop
echo later >"$(wt $ITEM_SQ_LATE)/later.txt"; git -C "$(wt $ITEM_SQ_LATE)" add -A; git -C "$(wt $ITEM_SQ_LATE)" commit -q -m "after the landing"   # a commit after the squash landing
echo "uncommitted" >"$(wt $ITEM_SQ_DIRTY)/scratch.txt"
before_branches="$(branches)"
out="$(run)"; rc=$?; check "sweep before the release: squash landings on develop only" 0 "$rc"
same "nothing is released while the squash sits on develop only" "" "$out"
release
out="$(run)"; rc=$?; check "sweep after the release" 0 "$rc"
contains "the squash-landed branch: worktree removed" "removed worktree $(wt $ITEM_SQ_DONE) (feature/$ITEM_SQ_DONE-x)" "$out"
absent "the squash-landed worktree" "$(wt $ITEM_SQ_DONE)"
contains "the merge-landed branch: worktree removed" "removed worktree $(wt $ITEM_SQ_MERGE) (feature/$ITEM_SQ_MERGE-x)" "$out"
exists "a branch with a commit after its landing keeps its worktree" "$(wt $ITEM_SQ_LATE)"
lacks "and is not named" "$(wt $ITEM_SQ_LATE)" "$out"
exists "an item with no landing keeps its worktree" "$(wt $ITEM_SQ_NONE)"
exists "a worktree cut from the tip with no work of its own stays" "$(wt $ITEM_SQ_FRESH)"
exists "a squash-landed worktree with uncommitted files stays" "$(wt $ITEM_SQ_DIRTY)"
lacks "and a normal run does not name it" "$(wt $ITEM_SQ_DIRTY)" "$out"
contains "a dry run says why" "kept $(wt $ITEM_SQ_DIRTY): uncommitted files" "$(run --dry-run)"
same "branches are never deleted" "$before_branches" "$(branches)"

# --- a squash landing behind a merge commit ---------------------------------------------------------------------------------------
# A host that puts a merge commit on top of the squash: the production line holds the release merge, the dev line the host's merge,
# and the squash commit with the `Refs:` trailer is that merge's second parent. The default mode reads it; a squash without the
# task id suffix in its subject is not a landing, so that worktree stays.
readonly ITEM_MSQ_DONE=121 ITEM_MSQ_PLAN=122
# landmsq ID SUBJECT: squash the branch of item ID into one commit on a side branch, then merge it with a merge commit.
landmsq() {
  g checkout -q -b "chore/$1-landing" develop; g merge -q --squash "feature/$1-x" >/dev/null && g commit -q -m "$2" -m "Refs: ${HASH}$1"
  g checkout -q develop; g merge -q --no-ff -m "Merge branch 'chore/$1-landing' into 'develop'" "chore/$1-landing"
}
mkrepo rmsq
item "$ITEM_MSQ_DONE"; item "$ITEM_MSQ_PLAN"
landmsq "$ITEM_MSQ_DONE" "feat: item $ITEM_MSQ_DONE (${HASH}$ITEM_MSQ_DONE)"; landmsq "$ITEM_MSQ_PLAN" "docs(spec): plan item $ITEM_MSQ_PLAN"
before_branches="$(branches)"
out="$(run)"; rc=$?; check "sweep before the release: the merged squash is on develop only" 0 "$rc"; same "nothing is released yet" "" "$out"
release
out="$(run)"; rc=$?; check "sweep after the release, squash behind a merge commit" 0 "$rc"
contains "the squash behind a merge commit: worktree removed" "removed worktree $(wt $ITEM_MSQ_DONE) (feature/$ITEM_MSQ_DONE-x)" "$out"
absent "the worktree of the squash behind a merge commit" "$(wt $ITEM_MSQ_DONE)"
exists "a squash without the suffix is no landing: its worktree stays" "$(wt $ITEM_MSQ_PLAN)"
lacks "and is not named" "$(wt $ITEM_MSQ_PLAN)" "$out"
same "branches are never deleted" "$before_branches" "$(branches)"

# --- work that a removal would lose stays in every mode -------------------------------------------------------------------
# `git worktree remove` deletes ignored files, edits git was told to skip, and a worktree below the folder; `git status` shows none.
# losswork: one worktree of each kind, and a clean one.
losswork() {
  mkrepo "$1"; printf '.env\nnode_modules/\n' >>"$repo/.gitignore"; g commit -q -am ignores
  local id; for id in $ITEM_LOSS_IGNORED $ITEM_LOSS_HIDDEN $ITEM_LOSS_PARENT $ITEM_LOSS_NONE; do item "$id"; done
  echo secret >"$(wt $ITEM_LOSS_IGNORED)/.env"
  git -C "$(wt $ITEM_LOSS_HIDDEN)" update-index --assume-unchanged base.txt; echo mine >"$(wt $ITEM_LOSS_HIDDEN)/base.txt"
  g worktree add -q -b inner-x "$(wt $ITEM_LOSS_PARENT)/node_modules/inner" develop
}
# losskept LABEL OUTPUT: a normal run says nothing about what stays. The ignored .env is held with its path and its worktree goes, the
# clean one goes; the hidden edit and the inner worktree stay.
losskept() {
  lacks "$1: no kept line in a normal run" "kept " "$2"
  contains "$1: the ignored-only worktree goes" "removed worktree $(wt $ITEM_LOSS_IGNORED) (feature/$ITEM_LOSS_IGNORED-x)" "$2"
  lacks "$1: nothing is said about held files" ".env" "$2"
  absent "$1: the ignored-only worktree" "$(wt $ITEM_LOSS_IGNORED)"; held_has "$1: the .env is held, with its path" "$(wt $ITEM_LOSS_IGNORED)/.env" secret
  exists "$1: the hidden edit" "$(wt $ITEM_LOSS_HIDDEN)/base.txt"
  exists "$1: the inner worktree" "$(wt $ITEM_LOSS_PARENT)/node_modules/inner/base.txt"
  absent "$1: the clean worktree" "$(wt $ITEM_LOSS_NONE)"
}
# lossdry LABEL OUTPUT: a dry run names what stays, with the reason, each time.
lossdry() {
  contains "$1: names the hidden edit" "kept $(wt $ITEM_LOSS_HIDDEN): files whose changes git was told to skip" "$2"
  contains "$1: names the inner worktree" "kept $(wt $ITEM_LOSS_PARENT): another worktree is inside it" "$2"
}
losswork loss-released
for id in $ITEM_LOSS_IGNORED $ITEM_LOSS_HIDDEN $ITEM_LOSS_PARENT $ITEM_LOSS_NONE; do land "$id"; done
release; losskept released "$(run)"
same "released, a second run: silent" "" "$(run)"
held_has "released, a second run: the .env is still held" "$(wt $ITEM_LOSS_IGNORED)/.env" secret
lossdry "released, dry run" "$(run --dry-run)"; lossdry "released, dry run again" "$(run --dry-run)"
losswork loss-slices; iw="$tmp/loss-integ"; g branch integ develop; g worktree add -q "$iw" integ
for id in $ITEM_LOSS_IGNORED $ITEM_LOSS_HIDDEN $ITEM_LOSS_PARENT $ITEM_LOSS_NONE; do git -C "$iw" merge -q --no-ff -m "Merge slice $id" "feature/$id-x"; done
lossdry "slices, dry run" "$(run --merged-into integ --dry-run)"; lossdry "slices, dry run again" "$(run --merged-into integ --dry-run)"
losskept slices "$(run --merged-into integ)"

# --- several landings of one item, and a commit after the landing --------------------------------------------------------------
# cmtat DIR DATE MSG [git commit args]: a commit with its author and committer time set, so the order is certain.
cmtat() { local d="$1" t="$2" m="$3"; shift "$CMTAT_ARGS"; GIT_AUTHOR_DATE="$t +0000" GIT_COMMITTER_DATE="$t +0000" git -C "$d" commit -q -m "$m" "$@"; }
# br NAME ID: branch NAME cut from develop with a worktree at wt ID.
br() { g branch "$1" develop; g worktree add -q "$(wt "$2")" "$1"; }
# edit ID FILE TEXT DATE [append]: write the file in the worktree of ID and commit it at DATE.
edit() { local w; w="$(wt "$1")"; if [ "${5:-}" = append ]; then echo "$3" >>"$w/$2"; else echo "$3" >"$w/$2"; fi; git -C "$w" add -A; cmtat "$w" "$4" "work on $2"; }
# sqland BRANCH ID DATE: squash-land the branch on develop with the `Refs:` trailer, committed at DATE.
sqland() { g merge -q --squash "$1" && cmtat "$repo" "$3" "feat: item $2" -m "Refs: ${HASH}$2"; }
mkrepo rsq2
br feat/5-a "$ITEM_FIX_ROUND"; edit "$ITEM_FIX_ROUND" base.txt five-a "$T_BRANCH"; sqland feat/5-a "$ITEM_FIX_ROUND" "$T_LANDING"
g worktree add -q -b fix/5-b "$repo.worktrees/fix" develop; echo five-b >"$repo.worktrees/fix/base.txt"; git -C "$repo.worktrees/fix" add -A; cmtat "$repo.worktrees/fix" "$T_FIX_BRANCH" "fix round"
sqland fix/5-b "$ITEM_FIX_ROUND" "$T_FIX_LANDING"
br feat/8-a "$ITEM_SLICES"; edit "$ITEM_SLICES" app.txt slice-a "$T_BRANCH"; sqland feat/8-a "$ITEM_SLICES" "$T_LANDING"
g worktree add -q -b feat/8-b "$repo.worktrees/slice-b" develop; echo slice-b >>"$repo.worktrees/slice-b/app.txt"; git -C "$repo.worktrees/slice-b" add -A; cmtat "$repo.worktrees/slice-b" "$T_FIX_BRANCH" "slice b"
sqland feat/8-b "$ITEM_SLICES" "$T_FIX_LANDING"
br feat/9-a "$ITEM_UNDONE"; edit "$ITEM_UNDONE" nine.txt nine "$T_BRANCH"; sqland feat/9-a "$ITEM_UNDONE" "$T_LANDING"
git -C "$(wt $ITEM_UNDONE)" rm -q nine.txt; cmtat "$(wt $ITEM_UNDONE)" "$T_AFTER" "set it back"   # a file back to its merge-base content
br feat/10-a "$ITEM_EMPTY_LATER"; edit "$ITEM_EMPTY_LATER" ten.txt ten "$T_BRANCH"; sqland feat/10-a "$ITEM_EMPTY_LATER" "$T_LANDING"
cmtat "$(wt $ITEM_EMPTY_LATER)" "$T_AFTER" "empty, after the landing" --allow-empty
release
out="$(run)"; rc=$?; check "sweep with several landings of one item" 0 "$rc"
contains "fix round: the first branch (feat/5-a) is released" "removed worktree $(wt $ITEM_FIX_ROUND) (feat/5-a)" "$out"
contains "fix round: the fix branch is released" "removed worktree $repo.worktrees/fix (fix/5-b)" "$out"
contains "slices: the first slice (feat/8-a) is released" "removed worktree $(wt $ITEM_SLICES) (feat/8-a)" "$out"
contains "slices: the second slice is released" "removed worktree $repo.worktrees/slice-b (feat/8-b)" "$out"
exists "a file set back after the landing keeps the worktree" "$(wt $ITEM_UNDONE)"
exists "an empty commit after the landing keeps the worktree" "$(wt $ITEM_EMPTY_LATER)"
lacks "and neither is named" "removed worktree $(wt $ITEM_UNDONE)" "$out"
lacks "the empty-commit worktree is not named" "removed worktree $(wt $ITEM_EMPTY_LATER)" "$out"

# --- the number of git processes does not grow with history -----------------------------------------------------------------------
# A long history of squash landings with a release merge every few, built with git fast-import, and unlanded worktrees. Sweep runs
# with a `git` shim on PATH that logs each call. The count is the same for a history twice as long, and under a named limit.
readonly HIST_LANDINGS=150 HIST_RELEASE_EVERY=10 HIST_WORKTREES=4 HIST_ITEM_BASE=900 HIST_ID_BASE=1000 HIST_T0=1500000000
readonly HIST_FILE_MODE=644 HIST_MAX_GIT_CALLS=40 HIST_FACTOR=2 HIST_TIP_DATE=1600000000
# histfix NAME N: repo NAME with N squash landings on develop (`Refs: #<1000+i>`), main merged from develop every HIST_RELEASE_EVERY.
histfix() {
  mkrepo "$1"; g checkout -q main
  awk -v n="$2" -v every="$HIST_RELEASE_EVERY" -v t0="$HIST_T0" -v idb="$HIST_ID_BASE" -v mode="$HIST_FILE_MODE" 'BEGIN {
    c = "committer t <t@example.com> "
    mk = 1; main = 0
    for (i = 1; i <= n; i++) {
      printf "commit refs/heads/develop\nmark :%d\n%s%d +0000\ndata <<M\nfeat: item %d\n\nRefs: #%d\nM\n", i + 1, c, t0 + i, idb + i, idb + i
      if (i == 1) printf "from refs/heads/main\n"
      printf "M %d inline f%d.txt\ndata <<F\n%d\nF\n\n", mode, i, i
      if (i % every == 0) printf "commit refs/heads/main\n%s%d +0000\ndata <<M\nRelease\nM\nmerge :%d\n\n", c, t0 + i, i + 1
    }
  }' | g fast-import --quiet
  g checkout -q -f develop
  local k w
  for k in $(seq 1 "$HIST_WORKTREES"); do
    w="$tmp/$1.worktrees/wt$k"; g worktree add -q -b "feature/$((HIST_ITEM_BASE + k))-x" "$w" develop
    echo "$k" >"$w/own-$k.txt"; git -C "$w" add -A; cmtat "$w" "$HIST_TIP_DATE" "own work $k"
  done
}
# gitcalls NAME: how many git processes a sweep from the main folder starts (a shim logs each).
gitcalls() {
  local real calls="$tmp/$1-calls"; real="$(command -v git)"; mkdir -p "$tmp/$1-shim"; : >"$calls"
  printf '#!/bin/sh\necho x >>"%s"\nexec "%s" "$@"\n' "$calls" "$real" >"$tmp/$1-shim/git"; chmod +x "$tmp/$1-shim/git"
  ( cd "$tmp/$1" && PATH="$tmp/$1-shim:$PATH" "$sw" >/dev/null 2>&1 ); wc -l <"$calls" | tr -d ' '
}
histfix hist1 "$HIST_LANDINGS"; c1="$(gitcalls hist1)"
histfix hist2 "$((HIST_LANDINGS * HIST_FACTOR))"; c2="$(gitcalls hist2)"
same "git processes: a history twice as long costs the same" "$c1" "$c2"
[ "$c1" -le "$HIST_MAX_GIT_CALLS" ] || { echo "  git processes: $c1 is over the limit $HIST_MAX_GIT_CALLS"; fails=$((fails+1)); }

# --- the machine setting: removal is on unless it says "none" -----------------------------------------------------------------------------------
# released NAME: a repo with one released worktree (item ITEM_RELEASED) in a session folder; sets $repo.
released() { mkrepo "$1"; item "$ITEM_RELEASED"; land "$ITEM_RELEASED"; release; }
was_removed() { contains "$1: removed" "removed worktree $(wt "$ITEM_RELEASED") (feature/$ITEM_RELEASED-x)" "$2"; absent "$1: the worktree" "$(wt "$ITEM_RELEASED")"; }
was_listed() {   # was_listed LABEL OUTPUT: listed, nothing removed
  contains "$1: listed" "finished worktree $(wt "$ITEM_RELEASED") (feature/$ITEM_RELEASED-x)" "$2"
  lacks "$1: nothing removed" "removed worktree" "$2"; exists "$1: the worktree stays" "$(wt "$ITEM_RELEASED")"
}
# no settings file, an empty object, another key, "all": it goes
n=0
for body in __none__ '{}' '{"other": "x"}' '{"remove_finished_worktrees": "all"}'; do
  n=$((n + 1)); released "set-on-$n"; f="$tmp/settings-on-$n.json"; [ "$body" = __none__ ] || echo "$body" >"$f"
  out="$(AGENT_KIT_SETTINGS="$f" run)"; rc=$?; check "setting [$body]" 0 "$rc"; was_removed "setting [$body]" "$out"
  lacks "setting [$body]: no complaint" "sweep:" "$out"
done
# the default file under HOME, with no AGENT_KIT_SETTINGS at all
released set-home; mkdir -p "$HOME/.config/agent-kit"; rm -f "$HOME/.config/agent-kit/settings.json"
out="$( unset AGENT_KIT_SETTINGS; run )"; was_removed "no variable, no file under HOME" "$out"
released set-home2; echo '{"remove_finished_worktrees": "none"}' >"$HOME/.config/agent-kit/settings.json"
out="$( unset AGENT_KIT_SETTINGS; run )"; was_listed "none in the default file under HOME" "$out"; rm -f "$HOME/.config/agent-kit/settings.json"
# "none": listed on every run, also with --prod; nothing moves
released set-none; echo '{"remove_finished_worktrees": "none"}' >"$tmp/none.json"
for args in "" "--prod main"; do
  # shellcheck disable=SC2086  # ARGS is two words or none
  out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run $args)"; was_listed "none ($args)" "$out"; lacks "none ($args): no complaint" "sweep:" "$out"
done
out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run --dry-run)"; lacks "none, dry run: promises no removal" "would remove" "$out"
# an unreadable file or another value: listed, and one line on stderr says so
n=0
for body in 'not json' '' '["all"]' '{"remove_finished_worktrees": "yes"}' '{"remove_finished_worktrees": true}' '{"remove_finished_worktrees": null}'; do
  n=$((n + 1)); released "set-bad-$n"; f="$tmp/settings-bad-$n.json"; printf '%s' "$body" >"$f"
  out="$(AGENT_KIT_SETTINGS="$f" run)"; was_listed "setting [$body]" "$out"
  err="$( cd "$repo" && AGENT_KIT_SETTINGS="$f" "$sw" 2>&1 >/dev/null )"
  contains "setting [$body]: stderr says so" "sweep: " "$err"; contains "setting [$body]: stderr names the file" "$f" "$err"
done
released set-dir; mkdir "$tmp/settings-dir"; out="$(AGENT_KIT_SETTINGS="$tmp/settings-dir" run)"; was_listed "a folder in place of the file" "$out"
err="$( cd "$repo" && AGENT_KIT_SETTINGS="$tmp/settings-dir" "$sw" 2>&1 >/dev/null )"; contains "a folder in place of the file: stderr says so" "sweep: " "$err"
# Without removal, ignored files that exist only in a finished worktree are not moved or removed either.
mkrepo none2; printf '.env\n' >>"$repo/.gitignore"; g commit -q -am ignores
item "$ITEM_RELEASED"; echo secret >"$(wt "$ITEM_RELEASED")/.env"; land "$ITEM_RELEASED"; release
held_before="$(held_count)"
for pass in first second; do
  out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run)"
  contains "none, ignored-only worktree, $pass run: listed" "finished worktree $(wt "$ITEM_RELEASED") (feature/$ITEM_RELEASED-x)" "$out"
  lacks "none, $pass run: nothing removed" "removed worktree" "$out"
  [ "$(cat "$(wt "$ITEM_RELEASED")/.env" 2>/dev/null)" = secret ] || { echo "  none ($pass run): the .env was moved or lost"; fails=$((fails+1)); }
  same "none ($pass run): nothing held" "$held_before" "$(held_count)"
done
out="$(run)"; contains "with the setting on, the ignored-only worktree goes" "removed worktree $(wt "$ITEM_RELEASED")" "$out"
held_has "with the setting on, the .env is held" "$(wt "$ITEM_RELEASED")/.env" secret

# --- only folders where sessions make worktrees are swept (A9, A11) ------------------------------------------------------------------------------
# Below `.worktrees/` or `.claude/worktrees/` in the main folder, below `<main folder>.worktrees/`, below a `.t3/worktrees/` folder in the
# home: each by real path. A worktree anywhere else stays, whatever its state, and only --dry-run names it.
# at ID PATH: branch feature/ID-x with its worktree at PATH and one commit, landed and released later by the caller.
at_path() { local id="$1" b="feature/$1-x"; g branch "$b" develop; g worktree add -q "$2" "$b"; echo "$id" >"$2/item-$id.txt"; git -C "$2" add -A; git -C "$2" commit -q -m "work for $id"; }
mkrepo folders
IN_FOLDERS="$repo/.worktrees/a:$repo/.claude/worktrees/b:$repo.worktrees/c:$HOME/.t3/worktrees/proj/d:$HOME/.t3/worktrees/direct"
n=$FOLDER_ITEM_BASE; inlist=""
IFS=: read -r -a inside <<<"$IN_FOLDERS"
for w in "${inside[@]}"; do n=$((n + 1)); at_path "$n" "$w"; land "$n"; inlist="$inlist $n"; done
mkdir -p "$tmp/mine" "$tmp/linked-away"
ln -s "$tmp/linked-away" "$repo/.worktrees/lnk"
outside=("$tmp/folders-next" "$tmp/mine/e" "$tmp/my.worktrees/f" "$repo/.worktrees-old/g" "$repo/.claude/worktrees-old/h" "$repo.worktrees-old/i" "$HOME/.t3/worktrees-old/j" "$repo/.worktrees/lnk/k")
outlist=""
for w in "${outside[@]}"; do n=$((n + 1)); at_path "$n" "$w"; land "$n"; outlist="$outlist $n"; done
release
listed_path() { g worktree list --porcelain | sed -n 's/^worktree //p' | grep -E "/${1##*/}\$" | tail -n 1; }   # where git lists the worktree that was added at PATH
outlisted=(); for w in "${outside[@]}"; do outlisted+=("$(listed_path "$w")"); done   # git lists a worktree by its real path
out="$(run --dry-run)"; rc=$?; check "folders: --dry-run" 0 "$rc"
for w in "${inside[@]}"; do contains "folders, dry run: would remove $w" "would remove worktree $w (" "$out"; done
for lp in "${outlisted[@]}"; do
  contains "folders, dry run: names $lp" "kept $lp:" "$out"; lacks "folders, dry run: would not remove $lp" "would remove worktree $lp" "$out"
done
out="$(run)"; rc=$?; check "folders: sweep" 0 "$rc"
for w in "${inside[@]}"; do absent "folders: $w goes" "$w"; contains "folders: $w is reported removed" "removed worktree $w (" "$out"; done
for lp in "${outlisted[@]}"; do
  exists "folders: $lp stays" "$lp"; lacks "folders: a normal run does not name $lp" "$lp" "$out"
done
lacks "folders: a normal run prints no kept line" "kept " "$out"
same "folders: Cleaned counts the session folders only" "Cleaned: ${#inside[@]} worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
out="$(run --dry-run)"; for lp in "${outlisted[@]}"; do contains "folders, second dry run: names $lp again" "kept $lp:" "$out"; done
# a dirty worktree outside stays too, and so does a clean one the settings would otherwise list ("none" lists nothing outside either)
out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run)"; lacks "folders, none: an outside worktree is not even listed" "finished worktree $tmp/folders-next" "$out"
# --merged-into is unchanged: a slice worktree anywhere goes
mkrepo slices; g branch integ develop; g worktree add -q "$tmp/slices-integ" integ
g worktree add -q -b slice/1 "$tmp/anywhere-slice" integ; echo s >"$tmp/anywhere-slice/s.txt"; git -C "$tmp/anywhere-slice" add -A; git -C "$tmp/anywhere-slice" commit -q -m s
git -C "$tmp/slices-integ" merge -q --no-ff -m "Merge slice/1" slice/1
out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run --merged-into integ)"; contains "--merged-into removes a slice worktree anywhere" "removed worktree $tmp/anywhere-slice (slice/1)" "$out"

# --- a released worktree that a process uses stays, in the mode catch-up and /release run ----------------------------------------------
mkrepo inuse; item "$ITEM_RELEASED"; land "$ITEM_RELEASED"; release; w="$(wt "$ITEM_RELEASED")"
( cd "$w" && exec sleep "$SLEEP_SECONDS" ) & holder=$!; echo "$holder" >>"$pids"
until lsof -a -p "$holder" -d cwd -Fn 2>/dev/null | grep -qF "$w"; do sleep "$WAIT_POLL"; done
out="$(run)"; exists "a released worktree in use" "$w"; same "and nothing is said" "" "$out"
contains "a dry run names the process" "kept $w: in use by process $holder" "$(run --dry-run)"
kill "$holder"; wait "$holder" 2>/dev/null; run >/dev/null; absent "and it goes once the process has ended" "$w"

exit "$fails"
