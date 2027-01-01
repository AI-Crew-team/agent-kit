#!/usr/bin/env bash
# kit/bin/stages/started and its shared rows files: a row recorded twice is one row (N1), and sessions that write at the same
# time lose no row (B4). Every write of a rows file (add, keep, stop, forget, for item rows too) is under a lock that a dead
# holder cannot keep for ever and that is never held while docker runs or a process is waited for; a failed copy never replaces
# the file. docker is the stand-in in tests/started/docker-bin; the real docker is never reached. The processes are `sleep 4242`.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
source "$src/tests/started/docker-stand.sh"
readonly FRESH_AGE=60
readonly ITEM_A=41 ITEM_B=42
readonly ADDS=20 ITEM_ADDS=15 LOOPS=25
readonly SESSION_C=sess-gamma
readonly SESSION_COLUMNS=6 ITEM_COLUMNS=5
readonly LOCK_FREE_SECONDS=3        # a session adding must not wait longer than this for another that waits on docker or a process
readonly STALE_KILLS=12
readonly REACH_TICKS=50
readonly SLEEP_STEP_MS=7
readonly DOCKER_LONG=60 LONG_GRACE=30
readonly MS_PER_SECOND=1000 ROWS_TWO=2 SHORT_ID=12 FAIL_RC=2
readonly WHY="still needed"
readonly LOADED_DOCKER_TIMEOUT=60  # a busy computer must not turn an add into a docker timeout: that is a refused add, not a lost row
stand_init "$tmp/stand"

nap() { perl -e 'select(undef, undef, undef, $ARGV[0] / $ARGV[1])' "$1" "$MS_PER_SECOND"; }
secs() { local t; t="$(date +%s)"; "$@" >/dev/null 2>&1; echo $(( $(date +%s) - t )); }

# --- N1: the same object twice is one row, the new label wins ---------------------------------------------------------------------------
p="$(spawn)"
run add --session --label first "$p" >/dev/null; run add --session --label second "$p" >/dev/null
check "a process recorded twice in one session: one row" 1 "$(rows_in "$state_file")"
out="$(run list --session)"; same "...with the new label" "$(printf '%s\tsecond\talive' "$p")" "$(list_line "$out" "$p")"
as "$SESSION_B" run add --session --label other-session "$p" >/dev/null
check "the same process in another session is that session's own row" "$ROWS_TWO" "$(rows_in "$state_file")"
out="$(as "$SESSION_B" run list --session)"; same "...and the first session's label did not change" "$(printf '%s\tother-session\talive' "$p")" "$(list_line "$out" "$p")"
out="$(run list --session)"; same "...nor this one's" "$(printf '%s\tsecond\talive' "$p")" "$(list_line "$out" "$p")"
rm -f "$state_file"
cid="$(stand_make container twice "$FRESH_AGE")"
run add --session --label one container:twice >/dev/null; run add --session --label two "container:${cid:0:SHORT_ID}" >/dev/null
check "a container recorded twice (by name, then by short id): one row" 1 "$(rows_in "$state_file")"
out="$(run list --session)"; contains "...with the new label" "two" "$out"; lacks "...and not the old" "one" "$out"
stand_make volume twice-v "$FRESH_AGE" >/dev/null
run add --session --label v1 volume:twice-v >/dev/null; run add --session --label v2 volume:twice-v >/dev/null
check "a volume recorded twice: one row for it" "$ROWS_TWO" "$(rows_in "$state_file")"
q="$(spawn)"
DIR="$repo" run add --item "$ITEM_A" --label a1 "$q" >/dev/null; DIR="$repo" run add --item "$ITEM_A" --label a2 "$q" >/dev/null
check "a process recorded twice for one item: one row" 1 "$(rows_in "$repo/.git/agent-kit/started.tsv")"
out="$(DIR="$repo" run list --item "$ITEM_A")"; contains "...with the new label" "a2" "$out"; lacks "...and not the old" "a1" "$out"
rm -f "$state_file" "$repo/.git/agent-kit/started.tsv"

# --- B4: concurrent sessions lose no row -------------------------------------------------------------------------------------------------------
# worker A adds containers one after another, worker B keeps its row again and again, worker C records and forgets, and two workers do
# the same on the item file; at the end every added row is there and every line is whole.
for i in $(seq 1 "$ADDS"); do stand_make container "a-$i" "$FRESH_AGE" >/dev/null; done
for i in $(seq 1 "$ITEM_ADDS"); do stand_make container "i-$i" "$FRESH_AGE" >/dev/null; done
pb="$(spawn)"; pc="$(spawn)"; pj="$(spawn)"
as "$SESSION_B" run add --session --label b-row "$pb" >/dev/null
worker_a() { for i in $(seq 1 "$ADDS"); do as "$SESSION_A" run add --session --label "a-$i" "container:a-$i" >/dev/null; done; }
worker_b() { for _ in $(seq 1 "$LOOPS"); do as "$SESSION_B" run keep --session --why "$WHY" >/dev/null 2>&1; done; }
worker_c() { for _ in $(seq 1 "$LOOPS"); do as "$SESSION_C" run add --session --label c-row "$pc" >/dev/null 2>&1; as "$SESSION_C" run forget --session >/dev/null 2>&1; done; }
worker_i() { for i in $(seq 1 "$ITEM_ADDS"); do DIR="$repo" run add --item "$ITEM_A" --label "i-$i" "container:i-$i" >/dev/null; done; }
worker_j() { for _ in $(seq 1 "$LOOPS"); do DIR="$repo" run add --item "$ITEM_B" --label j-row "$pj" >/dev/null 2>&1; DIR="$repo" run forget --item "$ITEM_B" >/dev/null 2>&1; done; }
export AGENT_KIT_DOCKER_TIMEOUT="$LOADED_DOCKER_TIMEOUT"
workers=""
for w in worker_a worker_b worker_c worker_i worker_j; do "$w" & workers="$workers $!"; done
for w in $workers; do wait "$w"; done
unset AGENT_KIT_DOCKER_TIMEOUT
check "every row worker A added is there" "$ADDS" "$(awk -F'\t' -v s="$SESSION_A" '$1 == s' "$state_file" | grep -c .)"
check "session B's row is still there" 1 "$(awk -F'\t' -v s="$SESSION_B" '$1 == s' "$state_file" | grep -c .)"
check "every line of the session file is whole" 0 "$(awk -F'\t' -v n="$SESSION_COLUMNS" 'NF != n' "$state_file" | grep -c .)"
item_file="$repo/.git/agent-kit/started.tsv"
check "every row the item worker added is there" "$ITEM_ADDS" "$(awk -F'\t' -v s="$ITEM_A" '$1 == s' "$item_file" | grep -c .)"
check "every line of the item file is whole" 0 "$(awk -F'\t' -v n="$ITEM_COLUMNS" 'NF != n' "$item_file" | grep -c .)"
distinct="$(awk -F'\t' -v s="$SESSION_A" '$1 == s { print $2 }' "$state_file" | sort -u | grep -c .)"
check "...and none twice" "$ADDS" "$distinct"
rm -f "$state_file" "$item_file"

# --- a stop of one session does not hold up another: the lock is never held while docker runs or a process is waited for -------------------------
stand_make container slow "$FRESH_AGE" >/dev/null
run add --session --label slow-c container:slow >/dev/null
: >"$DOCKER_STAND_DIR/calls.log"
( export DOCKER_STAND_MODE=stubborn AGENT_KIT_DOCKER_TIMEOUT="$DOCKER_LONG"; cd "$nogit" && exec "$st" stop --session ) >/dev/null 2>&1 &
slow="$!"
n=0; while [ "$(stand_call_count)" -lt 1 ] && [ "$n" -lt "$REACH_TICKS" ]; do sleep "$TICK_SECONDS"; n=$((n+1)); done
pw="$(spawn)"
t="$(secs as "$SESSION_B" run add --session --label while-docker-hangs "$pw")"
[ "$t" -lt "$LOCK_FREE_SECONDS" ] || { echo "  another session's add waited ${t}s while a stop waits for docker"; fails=$((fails+1)); }
[ "$(awk -F'\t' -v s="$SESSION_B" '$1 == s' "$state_file" | grep -c .)" = 1 ] || { echo "  the add during the hung stop was not recorded"; fails=$((fails+1)); }
t="$(secs as "$SESSION_B" run keep --session --why "$WHY")"
[ "$t" -lt "$LOCK_FREE_SECONDS" ] || { echo "  another session's keep waited ${t}s while a stop waits for docker"; fails=$((fails+1)); }
kill -KILL "$slow" 2>/dev/null; wait "$slow" 2>/dev/null
stand_reap
rm -f "$state_file"
pdf="$(sh -c "trap '' TERM; sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; echo "$pdf" >>"$pids"
run add --session --label deaf "$pdf" >/dev/null
( cd "$nogit" && exec "$st" stop --session --grace "$LONG_GRACE" ) >/dev/null 2>&1 &
slow="$!"
sleep "$TICK_SECONDS"; sleep "$TICK_SECONDS"
t="$(secs as "$SESSION_B" run add --session --label while-waiting "$pw")"
[ "$t" -lt "$LOCK_FREE_SECONDS" ] || { echo "  another session's add waited ${t}s while a stop waits for a process"; fails=$((fails+1)); }
kill -KILL "$slow" 2>/dev/null; wait "$slow" 2>/dev/null; kill -KILL "$pdf" 2>/dev/null
rm -f "$state_file"

# --- a holder that died cannot keep the lock for ever (a guard: it passes with no lock too) -------------------------------------------------------
pk="$(spawn)"; run add --session --label alive "$pk" >/dev/null
for i in $(seq 1 "$STALE_KILLS"); do
  ( cd "$nogit" && exec "$st" keep --session --why "$WHY" ) >/dev/null 2>&1 &
  victim="$!"; nap $((SLEEP_STEP_MS * i)); kill -KILL "$victim" 2>/dev/null; wait "$victim" 2>/dev/null
  ( cd "$nogit" && exec "$st" add --session --label again "$pk" ) >/dev/null 2>&1 &
  victim="$!"; nap $((SLEEP_STEP_MS * i)); kill -KILL "$victim" 2>/dev/null; wait "$victim" 2>/dev/null
done
t="$(secs run add --session --label after-the-kills "$pk")"
[ "$t" -lt "$LOCK_FREE_SECONDS" ] || { echo "  an add after killed writers waited ${t}s: a dead holder keeps the lock"; fails=$((fails+1)); }
check "an add after killed writers works" 0 "$(rcof add --session --label after-the-kills "$pk")"
check "the row recorded after the kills is there" 1 "$(run list --session | grep -c after-the-kills | tr -d ' ')"

# --- a failed copy never replaces the file -------------------------------------------------------------------------------------------------------
# An awk that fails after a partial answer (the tool may use another program, then nothing changes and the check holds).
rm -f "$state_file"
pf1="$(spawn)"; pf2="$(spawn)"
run add --session --label f1 "$pf1" >/dev/null; as "$SESSION_B" run add --session --label f2 "$pf2" >/dev/null
shimdir="$tmp/failing-awk"; mkdir -p "$shimdir"
printf '%s\n' '#!/bin/sh' 'for f in "$@"; do :; done' 'head -n 1 "$f" 2>/dev/null' "exit $FAIL_RC" >"$shimdir/awk"; chmod +x "$shimdir/awk"
before="$(cat "$state_file")"
( export PATH="$shimdir:$PATH"; run keep --session --why "$WHY" >/dev/null 2>&1 )
same "keep with a failing copy leaves the file as it was" "$before" "$(cat "$state_file")"
printf '%s\n' "$before" >"$state_file"
( export PATH="$shimdir:$PATH"; run forget --session >/dev/null 2>&1 )
same "forget with a failing copy leaves the file as it was" "$before" "$(cat "$state_file")"

exit "$fails"
