#!/usr/bin/env bash
# kit/bin/landing/auto-land, continued from tests/delivery/auto-land.test.sh: the merge and what follows it.
# reads: kit/bin/checks/check-commit kit/bin/gates/may-merge kit/bin/host/cr-record kit/bin/landing/landed-refs kit/bin/landing/landing-message kit/bin/stages/held kit/bin/stages/started kit/docs/new-machine.md tests/fixtures/shared-plan.md tests/fixtures/shared-spec.md
# shellcheck source=../setup/auto-land.sh
source "$(dirname "$0")/../setup/auto-land.sh"

# ====================================================================================================================
# The merge and what follows it
# ====================================================================================================================
# --- a request made another way merges and the steps after it run ---------------------------------------------------------------
mkproj land
# No cleanup has run here and the driver knows no `branch`: this run's merge is the only proof that lets the branch go.
echo "$REMOTE_GONE_NOTE" >"$FIX/merge-note"
BEFORE="$(dev_tip)"
run; check "merge: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "merge"
eq "merge: the log line" merged "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r .result)"
eq "merge: the log has the commit" "$NEW" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r .commit)"
eq "after: the outcome via" auto-land "$(jq -r 'select(.event == "landed" and .item == "'"$ITEM"'") | .via' "$AGENT_KIT_OUTCOME_LOG")"
eq "after: the outcome commit" "$NEW" "$(jq -r 'select(.event == "landed") | .commit' "$AGENT_KIT_OUTCOME_LOG")"
( cd "$P" && "$LR" "$ITEM" "origin/$DEV" ) >/dev/null 2>&1; check "after: landed-refs finds it" 0 $?
eq "after: the tracker's landed command ran" "moment $ITEM" "$(cat "$tmp/land-moments.log")"
[ ! -e "$W" ] || { echo "  after: the branch's worktree is still there"; fails=$((fails+1)); }
! git -C "$P" show-ref --verify --quiet "refs/heads/$BR" || { echo "  after: the landed branch is still there"; fails=$((fails+1)); }
contains "after: says the deleted branch and the command" "deleted branch $BR ($HEAD_SHA); to bring it back: git branch $BR $HEAD_SHA" "$out"
contains "after: says what the driver's merge deleted" "$REMOTE_GONE_NOTE" "$out"
eq "after: the local dev branch equals the remote" "$NEW" "$(git -C "$P" rev-parse "$DEV")"
contains "cleaned: the line names the removed worktree" "land $CR1: cleaned: $W" "$out"
eq "cleaned: the log has the list" "$W" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  after: a pending row is left"; fails=$((fails+1)); }
# a second run finds nothing to do
run; check "second run: exit" 0 "$rc"; contains "second run: nothing more to merge" "not open" "$out"
eq "second run: still one outcome" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"

# --- a request the project's land command already landed stays open: the timer lands, records and announces nothing ----------------
# not_twice LABEL: a normal run and --now leave the request alone.
not_twice() {
  : >"$FIX/calls.log"
  run; check "$1: exit" 0 "$rc"; contains "$1: waits" "waits: already in $DEV (landed another way)" "$out"
  run --now "$CR1"; contains "$1: --now waits too" "already in $DEV" "$out"
  eq "$1: no merge call" 0 "$(merge_calls)"
  eq "$1: no outcome" "" "$(cat "$AGENT_KIT_OUTCOME_LOG" 2>/dev/null)"
  [ ! -e "$tmp/$2-moments.log" ] || { echo "  $1: the landed moment ran"; fails=$((fails+1)); }
  [ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  $1: a pending row is left"; fails=$((fails+1)); }
}
mkproj handland; land_by_hand
not_twice "landed here, not pushed" handland
git -C "$P" push -q origin "$DEV"
not_twice "landed and pushed" handland
# a pending row from an earlier run, the request still open and not queued
mkdir -p "$P/.git/agent-kit"
printf '%s\t%s\t%s\t%s\n' "$CR1" "$BR" "$ITEM" 0 >"$P/.git/agent-kit/auto-land-pending.tsv"
not_twice "landed, with a pending row" handland
# the landing was reverted since: the request does not bring it back
new="$(git -C "$P" commit-tree "$DEV~1^{tree}" -p "$(git -C "$P" rev-parse "$DEV")" -m "revert: add thing")"
git -C "$P" update-ref "refs/heads/$DEV" "$new"; git -C "$P" push -q origin "$DEV"
not_twice "landed, then reverted" handland
# the dev branch moved after the landing: merging the head still changes nothing
mkproj movedland; land_by_hand
git -C "$P" checkout -q "$DEV" && git -C "$P" reset -q --hard && echo more >"$P/more.txt" && git -C "$P" add more.txt \
  && git -C "$P" commit -q -m "feat: more" && git -C "$P" push -q origin "$DEV"
not_twice "landed, dev moved on" movedland
# landed by a merge commit: the head is in the dev branch
mkproj ffland; git -C "$P" push -q origin "$HEAD_SHA:refs/heads/$DEV"; not_twice "landed by a fast forward" ffland

# --- the cleanup's other two lists: a recorded process is stopped, a released worktree is removed ---------------------------------------
mkproj procs
sleep "$SLEEP_SECONDS" & sleeper=$!
( cd "$P" && "$STARTED" add --item "$ITEM" --label "$PROC_LABEL" "$sleeper" ) >/dev/null 2>&1; check "stopped: the process is recorded" 0 $?
BEFORE="$(dev_tip)"
run; check "stopped: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "stopped"
contains "stopped: the line lists the process" "procs $CR1: cleaned: $W, stopped $sleeper $PROC_LABEL" "$out"
eq "stopped: the log has the list" "$W,stopped $sleeper $PROC_LABEL" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null

# sweep removes a released worktree of another item: its branch landed on main as one squash commit with the item's Refs trailer.
mkproj swept
git -C "$P" worktree add -q -b "$OTHER_BR" "$P.worktrees/swept-other" "$DEV"
echo other >"$P.worktrees/swept-other/other.txt"; git -C "$P.worktrees/swept-other" add other.txt; git -C "$P.worktrees/swept-other" commit -q -m "feat: other"
OTHER_LANDING="$(printf 'feat: other\n\nRefs: %s\n' "$OTHER_ITEM" | GIT_COMMITTER_DATE="$LATER_DATE" GIT_AUTHOR_DATE="$LATER_DATE" \
  git -C "$P" commit-tree "$(git -C "$P.worktrees/swept-other" rev-parse 'HEAD^{tree}')" -p main)"
git -C "$P" update-ref refs/heads/main "$OTHER_LANDING"
# ignored files that exist only in the released worktree do not keep it: they are held, and nothing is said
echo ".env" >>"$P/.git/info/exclude"; echo other-secret >"$P.worktrees/swept-other/.env"
BEFORE="$(dev_tip)"
run; check "swept: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "swept"
contains "swept: the line lists the removed worktree" "swept $CR1: cleaned: $W, removed worktree $P.worktrees/swept-other ($OTHER_BR)" "$out"
eq "swept: the log has the list" "$W,removed worktree $P.worktrees/swept-other ($OTHER_BR)" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
[ ! -e "$P.worktrees/swept-other" ] || { echo "  swept: the other worktree is still there"; fails=$((fails+1)); }
held_has "swept: the released worktree's ignored file is held" "$P.worktrees/swept-other/.env" other-secret
lacks "swept: nothing is said about held files" ".env" "$out"

# --- a workflow request with a passing record merges with --record, its slices get the moment ----------------------------------------
mkproj flow
record workflow; workflow_folder
printf 'Integration branch: %s\nSlices: #%s, %s\n' "$BR" "$SLICE_A" "$SLICE_B" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
printf 'Door: two-way (playtest, 2026-12-01)\n' >"$P/private/features/$ITEM-thing/item.md"
BEFORE="$(dev_tip)"
run; check "workflow merge: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "workflow merge"
eq "workflow merge: moments for the item and its slices" "moment $ITEM
moment $SLICE_A
moment $SLICE_B" "$(cat "$tmp/flow-moments.log")"
[ -d "$P/private/features/$ITEM-thing" ] || { echo "  workflow merge: the handoff folder went"; fails=$((fails+1)); }
[ ! -e "$P/.git/agent-kit/requests/$BR.json" ] || { echo "  workflow merge: the request record stays"; fails=$((fails+1)); }

# --- a workflow request with no playtest.md is never merged ---------------------------------------------------------------------
mkproj noproof
record workflow
run; check "workflow, no proof: exit" 0 "$rc"; contains "workflow, no proof" "waits:" "$out"
eq "workflow, no proof: no merge call" 0 "$(merge_calls)"
workflow_folder notready; run; contains "workflow, not ready" "waits: playtest verdict" "$out"
eq "workflow, not ready: no merge call" 0 "$(merge_calls)"

# --- red check and open question never merge, with --now too -----------------------------------------------------------------------
mkproj red
snap 1 '.checks[0].bucket = "fail"'
run --now "$CR1"; check "red check, --now" 0 "$rc"; contains "red check, --now" "waits: red check" "$out"
run; contains "red check" "waits: red check" "$out"
eq "red check: no merge call" 0 "$(merge_calls)"

# --- wait-for-owner waits, and --now merges it --------------------------------------------------------------------------------------
mkproj owner
snap 1 '.labels = ["wait-for-owner"]'
BEFORE="$(dev_tip)"
run; contains "wait-for-owner" "waits: label wait-for-owner" "$out"; eq "wait-for-owner: no merge call" 0 "$(merge_calls)"
run --now "$CR1"; check "wait-for-owner with --now: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "wait-for-owner with --now"

# --- the host refuses: the row goes, exit 1, the next project is still handled -----------------------------------------------------------
mkproj bad
echo fail >"$FIX/merge-mode"; P_BAD="$P"
mkproj good; P_GOOD="$P"; BEFORE="$(dev_tip)"
printf '%s\n%s\n' "$P_BAD" "$P_GOOD" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
out="$("$AL" 2>&1)"; rc=$?; check "one project fails" "$EXIT_FAILED" "$rc"
contains "the failing project" "bad $CR1: failed: host refused: boom" "$out"
contains "the other project is handled" "good $CR1: merged" "$out"
[ ! -s "$P_BAD/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  failed merge: a pending row is left"; fails=$((fails+1)); }
eq "failed merge: the other project merged" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"

# --- the host merged or queued the request, and the command failed after that: the host's word counts ------------------------------------
mkproj latefail
echo merged-fail >"$FIX/merge-mode"; BEFORE="$(dev_tip)"
run; check "merged, then failed: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "merged, then failed"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  merged, then failed: a pending row is left"; fails=$((fails+1)); }
# Nor can the host be asked again: the run reports it, and the next one finishes the request.
mkproj latedown
echo merged-down >"$FIX/merge-mode"; BEFORE="$(dev_tip)"
run; check "merged, host down: exit" "$EXIT_FAILED" "$rc"
eq "merged, host down: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
rm "$FIX/down"; NEW="$(dev_tip)"
run; check "merged, host back: exit" 0 "$rc"; merged_ok "merged, host back"
mkproj latequeue
echo queued-fail >"$FIX/merge-mode"
run; check "queued, then failed: exit" 0 "$rc"; eq "queued, then failed: the line" "latequeue $CR1: queued" "$out"
eq "queued, then failed: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"

# --- queued, then merged by the host: the steps after a merge run once --------------------------------------------------------------------
mkproj queue
echo queued >"$FIX/merge-mode"
run; check "queued: exit" 0 "$rc"; eq "queued: the line" "queue $CR1: queued" "$out"
eq "queued: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
eq "queued: one merge call" 1 "$(merge_calls)"
snap 1 '.queued = true'
run; contains "queued: the next run keeps the row" "queue $CR1: queued" "$out"
eq "queued: still one merge call" 1 "$(merge_calls)"
eq "queued: the row stays again" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
msg="$(cd "$P" && "$LM" "$CR1" --item "$ITEM" --body-only)"
echo merged >"$FIX/merge-mode"
( cd "$P" && bash "$tmp/driver.sh" merge "$CR1" --message "$msg" ) >/dev/null   # the host merges it
NEW="$(dev_tip)"
run; check "host merged: exit" 0 "$rc"; contains "host merged: the line" "queue $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "host merged: the outcome, once" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
eq "host merged: the moment, once" 1 "$(wc -l <"$tmp/queue-moments.log" | tr -d ' ')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  host merged: a pending row is left"; fails=$((fails+1)); }
[ ! -e "$W" ] || { echo "  host merged: the worktree is still there"; fails=$((fails+1)); }
run; eq "host merged: the outcome stays once" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
# a pending request that was closed drops its row
mkproj closed
echo queued >"$FIX/merge-mode"; run >/dev/null
snap 1 '.state = "closed"'
run; contains "pending, closed" "closed" "$out"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  closed: a pending row is left"; fails=$((fails+1)); }
# a pending request that is open and not queued is decided again
mkproj reopen
echo queued >"$FIX/merge-mode"; run >/dev/null
echo merged >"$FIX/merge-mode"; snap 1
BEFORE="$(dev_tip)"; run; NEW="$(dev_tip)"
eq "pending, open, not queued: decided again and merged" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"

# The branch's own worktree holds an ignored file that exists only there: it is held, the worktree goes, and no line asks for anything.
mkproj heldenv
echo ".env" >>"$P/.git/info/exclude"; echo branch-secret >"$W/.env"
BEFORE="$(dev_tip)"
run; check "held: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "held"
contains "held: the line lists the removed worktree" "heldenv $CR1: cleaned: $W" "$out"
[ ! -e "$W" ] || { echo "  held: the branch's worktree is still there"; fails=$((fails+1)); }
held_has "held: the ignored file is held, with its path" "$W/.env" branch-secret
eq "held: nothing is left over" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.left | length')"
lacks "held: nothing is said about held files" ".env" "$out"

# --- a session waits in the branch's worktree: it stays, without a word ----------------------------------------------------------------
mkproj waiting
( cd "$W" && exec sleep "$SLEEP_SECONDS" ) & sleeper=$!
deadline=$((SECONDS + READY_SECONDS))
until lsof -a -p "$sleeper" -d cwd -Fn 2>/dev/null | grep -qF "$W"; do
  [ "$SECONDS" -lt "$deadline" ] || { echo "  waiting: lsof showed no process in $W within ${READY_SECONDS}s; is lsof installed?"; fails=$((fails+1)); break; }
  sleep "$POLL"
done
BEFORE="$(dev_tip)"
run; check "waiting: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "waiting"; [ -d "$W" ] || { echo "  waiting: the worktree a process uses was removed"; fails=$((fails+1)); }
eq "waiting: nothing is said about it" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.left | length')"
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null

# --- a worktree with uncommitted files stays; a local dev branch that diverged stays ------------------------------------------------------
mkproj keep
echo wip >"$W/wip.txt"
git -C "$P" commit -q --allow-empty -m "chore: local only"; LOCAL="$(git -C "$P" rev-parse "$DEV")"
BEFORE="$(dev_tip)"
run; check "kept: exit" 0 "$rc"; NEW="$(dev_tip)"
contains "kept: merged" "merged ${NEW:0:SHORT}" "$out"
[ -d "$W" ] || { echo "  kept: the worktree with uncommitted files was removed"; fails=$((fails+1)); }
contains "kept: says why" "uncommitted" "$out"
contains "kept: cleaned says nothing" "keep $CR1: cleaned: nothing" "$out"
eq "kept: the log's cleaned list is empty" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.cleaned | length')"
eq "kept: the local dev branch stays as it is" "$LOCAL" "$(git -C "$P" rev-parse "$DEV")"
contains "kept: says the dev branch stays" "stays as it is" "$out"
eq "kept: the outcome is written all the same" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
jq -e '.left | length > 0' <(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG") >/dev/null || { echo "  kept: the log entry has no left"; fails=$((fails+1)); }

# --- a tracker line that needs a person goes to left --------------------------------------------------------------------------------------
mkproj ask '.tracker.moments.landed = "owner: move the card"'
run; check "owner line: exit" 0 "$rc"
contains "owner line: printed" "owner: move the card" "$out"
contains "owner line: in the log" "owner: move the card" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"

# --- a tracker command that fails: every line of its message is kept, since one names the file a failed write is saved in ----------------------
mkproj trackerfail '.tracker.moments.landed = "echo first line >&2; echo saved in /x/failed/1 >&2; exit 1"'
run
contains "tracker failure: printed" "saved in /x/failed/1" "$out"
contains "tracker failure: in the log" "saved in /x/failed/1" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"

# --- only the dev branch: a request into another base never merges, on every path ---------------------------------------------------------------
readonly BASE_PROD=main
mkproj base
snap 1 ".base = \"$BASE_PROD\""
run --now "$CR1"; check "--now into another base: exit" 0 "$rc"
contains "--now into another base" "waits: the request goes into $BASE_PROD, not the dev branch $DEV" "$out"
eq "--now into another base: no merge call" 0 "$(merge_calls)"
/usr/bin/grep -q '^merge' "$FIX/calls.log" && { echo "  --now into another base: the driver's log has a merge"; fails=$((fails+1)); }
run; contains "a listed request into another base" "waits: the request goes into $BASE_PROD, not the dev branch $DEV" "$out"
eq "a listed request into another base: no merge call" 0 "$(merge_calls)"
snap 1 'del(.base)'
run --now "$CR1"; contains "no base waits" "waits: the request goes into" "$out"; eq "no base: no merge call" 0 "$(merge_calls)"
snap 1 '.base = ""'
run; contains "an empty base waits" "waits: the request goes into" "$out"; eq "an empty base: no merge call" 0 "$(merge_calls)"
# a pending row whose snapshot has another base runs no step after a merge
mkproj basepend
echo queued >"$FIX/merge-mode"; run >/dev/null
snap 1 ".state = \"merged\" | .base = \"$BASE_PROD\""
run; check "pending row, another base: exit" 0 "$rc"
contains "pending row, another base" "the request goes into $BASE_PROD" "$out"
[ ! -s "$AGENT_KIT_OUTCOME_LOG" ] || { echo "  pending row, another base: an outcome was written"; fails=$((fails+1)); }
[ ! -e "$tmp/basepend-moments.log" ] || { echo "  pending row, another base: the tracker ran"; fails=$((fails+1)); }
[ -d "$W" ] || { echo "  pending row, another base: the worktree went"; fails=$((fails+1)); }

# --- a warning on stderr of a driver call that works changes nothing -------------------------------------------------------------------------------
mkproj noise
touch "$FIX/warn"; BEFORE="$(dev_tip)"
run; check "stderr noise: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "stderr noise"
mkproj noisequeue
echo queued >"$FIX/merge-mode"; run >/dev/null
msg="$(cd "$P" && "$LM" "$CR1" --item "$ITEM" --body-only)"
echo merged >"$FIX/merge-mode"; touch "$FIX/warn"
( cd "$P" && bash "$tmp/driver.sh" merge "$CR1" --message "$msg" ) >/dev/null 2>&1   # the host merges it
NEW="$(dev_tip)"
run; check "stderr noise, host merged: exit" 0 "$rc"; contains "stderr noise, host merged: the line" "noisequeue $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "stderr noise, host merged: the outcome" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  stderr noise, host merged: a pending row is left"; fails=$((fails+1)); }
# a snapshot that fails, or says nothing known, keeps the pending row
mkproj unread
echo queued >"$FIX/merge-mode"; run >/dev/null
mv "$FIX/snap-1.json" "$FIX/snap-1.keep"
run; check "unreadable pending request: exit" 0 "$rc"; contains "unreadable pending request" "cannot read the pending request $CR1" "$out"
eq "unreadable pending request: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
echo 'not json' >"$FIX/snap-1.json"
run; check "garbled pending request: exit" 0 "$rc"
eq "garbled pending request: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
mv "$FIX/snap-1.keep" "$FIX/snap-1.json"

# --- one run at a time -----------------------------------------------------------------------------------------------------------------------
mkproj lock
lockf="$AGENT_KIT_AUTO_LAND_LOCK_DIR/lock"
/usr/bin/perl "$src/kit/bin/checks/check-lock.pl" "$lockf" "$LOCK_WAIT" 1 "$tmp/lock-status" -- sleep "$HOLD_SECONDS" &
holder=$!
for ((i = 0; i < LOCK_POLLS; i++)); do [ -s "$lockf" ] && break; sleep 1; done
export AGENT_KIT_AUTO_LAND_LOCK_WAIT=0
dry; check "lock held, dry run: exit" 0 "$rc"; eq "lock held, dry run: the line" "auto-land: another run holds the lock" "$out"
run; check "lock held: exit" 0 "$rc"; eq "lock held: the line" "auto-land: another run holds the lock" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  lock held: a driver was called"; fails=$((fails+1)); }
out="$(cd "$P" && AGENT_KIT_CHECK_LOCK=off "$AL" 2>&1)"; rc=$?
check "lock held, caller's lock switch off: exit" 0 "$rc"; eq "lock held, caller's lock switch off: the line" "auto-land: another run holds the lock" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  lock held, caller's lock switch off: a driver was called"; fails=$((fails+1)); }
unset AGENT_KIT_AUTO_LAND_LOCK_WAIT
# a dry run gives up at once, also with the default wait; a run that merges waits for a lock that is let go soon
SECONDS=0; dry; eq "lock held, dry run by default: the line" "auto-land: another run holds the lock" "$out"
[ "$SECONDS" -lt "$LOCK_POLLS" ] || { echo "  lock held: a dry run waited ${SECONDS}s"; fails=$((fails+1)); }
kill "$holder"; wait "$holder" 2>/dev/null
dry; contains "lock free again" "would merge" "$out"
rm -f "$lockf"
/usr/bin/perl "$src/kit/bin/checks/check-lock.pl" "$lockf" "$LOCK_WAIT" 1 "$tmp/lock-status" -- sleep "$HOLD_SHORT_SECONDS" &
holder=$!
for ((i = 0; i < LOCK_POLLS; i++)); do [ -s "$lockf" ] && break; sleep 1; done
run; check "lock let go soon: exit" 0 "$rc"; contains "lock let go soon: the run went on" ": merged " "$out"
wait "$holder" 2>/dev/null
out="$(cd "$P" && AGENT_KIT_AUTO_LAND_LOCK_WAIT=soon "$AL" 2>&1)"; rc=$?
check "a lock wait that is no number: exit" "$EXIT_USAGE" "$rc"; contains "a lock wait that is no number: the line" "AGENT_KIT_AUTO_LAND_LOCK_WAIT" "$out"


# --- the run inside the lock gets the caller's check-lock settings back -----------------------------------------------------------------
readonly V_POLL=2 V_POLL_B=3 V_POLL_C=4 V_TIMEOUT=45 V_TIMEOUT_B=9 V_RUN_LIMIT=1
LOCK_VARS=(AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_DIR AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_POLL AGENT_KIT_CHECK_LOCK_RUN_LIMIT)
SPACED="a b 'c\"d"
# envcase NAME VAR=VAL... : a dry run with exactly those of the variables set; the driver saw the same ones, set or unset.
envcase() {
  local name="$1" expected="" v w val found; shift
  local unsets=(); for v in "${LOCK_VARS[@]}"; do unsets+=(-u "$v"); done
  for v in "${LOCK_VARS[@]}"; do
    found=0
    for w in "$@"; do [ "${w%%=*}" = "$v" ] && { found=1; val="${w#*=}"; }; done
    if [ "$found" = 1 ]; then expected="$expected$v=<$val>"$'\n'; else expected="$expected$v unset"$'\n'; fi
  done
  rm -f "$FIX/calls.log" "$FIX/env.out"
  out="$(cd "$P" && env "${unsets[@]}" "$@" "$AL" --dry-run 2>&1)"; rc=$?
  check "$name: exit" 0 "$rc"; contains "$name: the project was read" "would merge" "$out"
  /usr/bin/grep -q '^info' "$FIX/calls.log" 2>/dev/null || { echo "  $name: the driver was not asked for info"; fails=$((fails+1)); }
  eq "$name: the inner run's values" "${expected%$'\n'}" "$(cat "$FIX/env.out" 2>/dev/null)"
}
mkproj envs
envcase "caller: none set"
envcase "caller: poll set" AGENT_KIT_CHECK_LOCK_POLL=$V_POLL
envcase "caller: lock off" AGENT_KIT_CHECK_LOCK=off
envcase "caller: dir set" "AGENT_KIT_CHECK_LOCK_DIR=$tmp/some dir"
envcase "caller: timeout set" AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT
envcase "caller: empty value set" AGENT_KIT_CHECK_LOCK_POLL=
envcase "caller: set then unset mix" AGENT_KIT_CHECK_LOCK=off AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT
envcase "caller: unset between set" AGENT_KIT_CHECK_LOCK_DIR="$tmp/d" AGENT_KIT_CHECK_LOCK_POLL=$V_POLL_B
envcase "caller: space and quotes" "AGENT_KIT_CHECK_LOCK_DIR=$SPACED" "AGENT_KIT_CHECK_LOCK_POLL=$SPACED"
envcase "caller: run limit set" AGENT_KIT_CHECK_LOCK_RUN_LIMIT=$V_RUN_LIMIT
envcase "caller: all" AGENT_KIT_CHECK_LOCK_RUN_LIMIT=$V_RUN_LIMIT AGENT_KIT_CHECK_LOCK=off AGENT_KIT_CHECK_LOCK_DIR="$tmp/d" AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT_B AGENT_KIT_CHECK_LOCK_POLL=$V_POLL_C

# --- production is never touched: a dev branch that is the production branch skips the project ----------------------------------------
readonly PROD_MAIN=main
readonly SKIP_SAME="skipped: the dev branch $PROD_MAIN is the production branch"
# same_branch NAME FILTER: an adapter whose dev branch is main (FILTER sets prod to main or drops it), a ready request into main.
same_branch() {
  mkproj "$1" "$2"; snap 1 ".base = \"$PROD_MAIN\""
  local a
  for a in "" "--dry-run" "--now $CR1" "--dry-run --now $CR1" "--project $P"; do
    rm -f "$FIX/calls.log"
    # shellcheck disable=SC2086
    run $a
    check "$1 [$a]: exit" 0 "$rc"
    contains "$1 [$a]: skipped" "$SKIP_SAME" "$out"
    case "$out" in *"would merge"* | *"merged "*) echo "  $1 [$a]: the output says merge: $out"; fails=$((fails+1)) ;; esac
    eq "$1 [$a]: the driver's log is empty" "" "$(cat "$FIX/calls.log" 2>/dev/null)"
  done
}
same_branch same-prod '.environments.dev.branch = "main" | .environments.prod.branch = "main"'
same_branch same-default '.environments.dev.branch = "main" | del(.environments.prod)'
# a pending row of such a project stays
mkproj same-pending '.environments.dev.branch = "main" | del(.environments.prod)'; snap 1 '.base = "main"'
mkdir -p "$P/.git/agent-kit"
printf '%s\t%s\t%s\t%s\n' "$CR1" "$BR" "$ITEM" workflow >"$P/.git/agent-kit/auto-land-pending.tsv"
run; contains "same branch: pending project skipped" "$SKIP_SAME" "$out"
eq "same branch: the pending row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
eq "same branch: the driver's log is empty (pending)" "" "$(cat "$FIX/calls.log" 2>/dev/null)"
# dev develop and no environments.prod: merges as before
mkproj dev-default 'del(.environments.prod)'; run --dry-run
check "dev develop, default prod: exit" 0 "$rc"; contains "dev develop, default prod: would merge" "would merge" "$out"

# --- --help prints the header comment and nothing else ----------------------------------------------------------------------------
help_out="$("$AL" --help 2>&1)"; check "--help: exit" 0 $?
/usr/bin/grep -Eq '^(set |here=|source |readonly )' <<<"$help_out" && { echo "  --help prints code"; fails=$((fails+1)); }
eq "--help: the last line is the header's last line" "$(sed -n '/^set -uo pipefail/{x;p;q;};h' "$AL" | sed 's/^# \{0,1\}//')" "$(tail -n 1 <<<"$help_out")"

[ "$fails" = 0 ] && echo "auto-land: all tests pass"
exit "$fails"
