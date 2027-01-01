#!/usr/bin/env bash
# kit/bin/stages/started against a docker that ignores SIGALRM and SIGTERM, as a Go program does: only SIGKILL ends it. The
# tool's time limit must end the client for real (TERM, then KILL, and reap it), so no docker client is left behind, also when
# the tool itself is ended from outside (the Stop hook's own limit). And an interrupted `stop` loses no row: a row leaves the
# file only once its outcome is stopped, gone or reused. docker is the stand-in in tests/started/docker-bin (mode `stubborn`
# leaves its PID in stubborn.pids); the real docker is never reached. The processes are `sleep 4242`, ended here by PID.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
source "$src/tests/started/docker-stand.sh"
readonly DOCKER_LIMIT=1              # AGENT_KIT_DOCKER_TIMEOUT for the calls that must run out of time
readonly LONG_LIMIT=60               # a limit the suite never waits for
readonly TOOL_BOUND=6                # the tool must be back this soon: the limit, TERM, KILL
readonly SIGNAL_BOUND=4              # and this soon after a signal from outside
readonly FRESH_AGE=60
readonly GRACE=1 LONG_GRACE=30
readonly REACH_TICKS=50              # waits of 0.1 s for the stand-in to be reached
readonly SETTLE_TICKS=20             # waits of 0.1 s for a client to go
readonly KILLED_RC=999
readonly SETTLE_WAIT=1
readonly ROWS_THREE=3
stand_init "$tmp/stand"
export AGENT_KIT_DOCKER_TIMEOUT="$DOCKER_LIMIT"

# bounded LIMIT ARGS...: runs the tool in the background with the docker mode in BMODE and the docker limit in BLIMIT; the tool is
# ended by KILL when it is not back after LIMIT seconds. Sets BRC (its exit code, KILLED_RC when it had to be killed), BSECS and BOUT.
BMODE=ok; BLIMIT="$DOCKER_LIMIT"; BRC=0; BSECS=0; BOUT=""
bounded() {
  local limit="$1" f="$tmp/bounded.out" pid t0; shift
  t0="$(date +%s)"
  ( export DOCKER_STAND_MODE="$BMODE" AGENT_KIT_DOCKER_TIMEOUT="$BLIMIT"; cd "$nogit" && exec "$st" "$@" ) >"$f" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ $(( $(date +%s) - t0 )) -ge "$limit" ]; then kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; BRC="$KILLED_RC"; BSECS=$(( $(date +%s) - t0 )); BOUT="$(cat "$f")"; return 0; fi
    sleep "$TICK_SECONDS"
  done
  wait "$pid"; BRC=$?; BSECS=$(( $(date +%s) - t0 )); BOUT="$(cat "$f")"
}
# ended LABEL: no stubborn docker client is left (the stand-in was reached, and every client it started is gone).
ended() {
  local n=0
  [ "$(stand_stubborn_count)" -ge 1 ] || { echo "  $1: the stand-in's stubborn docker was never started"; fails=$((fails+1)); }
  while [ -n "$(stand_stubborn_alive)" ] && [ "$n" -lt "$SETTLE_TICKS" ]; do sleep "$TICK_SECONDS"; n=$((n+1)); done
  if [ -n "$(stand_stubborn_alive)" ]; then echo "  $1: a docker client is still running (PID $(stand_stubborn_alive | tr '\n' ' '))"; fails=$((fails+1)); stand_reap; fi
}
fresh_start() { stand_reap; : >"$DOCKER_STAND_DIR/stubborn.pids"; : >"$DOCKER_STAND_DIR/calls.log"; }
waits_for_docker() {   # waits for the stand-in to be called (since fresh_start)
  local n=0
  while [ "$(stand_call_count)" -lt 1 ] && [ "$n" -lt "$REACH_TICKS" ]; do sleep "$TICK_SECONDS"; n=$((n+1)); done
}

cid="$(stand_make container web "$FRESH_AGE")"
stand_make container web2 "$FRESH_AGE" >/dev/null
# web_row: the session's one row is the container `web`, recorded while docker answers.
web_row() { rm -f "$state_file"; run add --session --label web-c container:web >/dev/null || { echo "  setup: the container row was not recorded"; fails=$((fails+1)); }; }
web_row

# --- add, list and stop: the time limit ends a client that ignores SIGALRM and SIGTERM -----------------------------------------------------------
fresh_start; BMODE=stubborn
bounded "$TOOL_BOUND" add --session --label web2-c container:web2
check "add with a stubborn docker: exit 2" "$EXIT_USAGE" "$BRC"
lacks "add: not an unknown argument" "unknown argument" "$BOUT"
[ "$BSECS" -lt "$TOOL_BOUND" ] || { echo "  add: back after ${BSECS}s, the limit is ${DOCKER_LIMIT}s (bound $TOOL_BOUND)"; fails=$((fails+1)); }
check "add: nothing recorded" 1 "$(rows_in "$state_file")"
ended "add"

web_row; fresh_start
bounded "$TOOL_BOUND" list --session
check "list with a stubborn docker: exit 0" 0 "$BRC"
[ "$BSECS" -lt "$TOOL_BOUND" ] || { echo "  list: back after ${BSECS}s, the limit is ${DOCKER_LIMIT}s (bound $TOOL_BOUND)"; fails=$((fails+1)); }
case "$(awk -F'\t' '$3 == "web-c" { print $4 }' <<<"$BOUT")" in unknown) ;; *) echo "  list: the container row should read unknown, got [$BOUT]"; fails=$((fails+1)) ;; esac
ended "list"

web_row; fresh_start
bounded "$TOOL_BOUND" stop --session --grace "$GRACE"
check "stop with a stubborn docker: exit 0" 0 "$BRC"
[ "$BSECS" -lt "$TOOL_BOUND" ] || { echo "  stop: back after ${BSECS}s, the limit is ${DOCKER_LIMIT}s (bound $TOOL_BOUND)"; fails=$((fails+1)); }
grep -Eq "^kept container:[0-9a-f]+ web-c: ." <<<"$BOUT" || { echo "  stop: want a kept line with a reason, got [$BOUT]"; fails=$((fails+1)); }
check "stop: the row stays" 1 "$(rows_in "$state_file")"
ended "stop"
stand_has container "$cid" || { echo "  the container was removed although docker never answered"; fails=$((fails+1)); }

# --- the tool is ended from outside (the Stop hook's limit is a SIGALRM, a caller's may be a SIGTERM): no client stays -------------------------------
for sig in TERM ALRM; do
  web_row; fresh_start
  ( export DOCKER_STAND_MODE=stubborn AGENT_KIT_DOCKER_TIMEOUT="$LONG_LIMIT"; cd "$nogit" && exec "$st" list --session ) >"$tmp/outer.out" 2>&1 &
  tool=$!
  waits_for_docker
  [ "$(stand_stubborn_count)" -ge 1 ] || { echo "  outer $sig: the docker client never started"; fails=$((fails+1)); }
  kill -"$sig" "$tool" 2>/dev/null
  t0="$(date +%s)"
  while kill -0 "$tool" 2>/dev/null && [ $(( $(date +%s) - t0 )) -lt "$SIGNAL_BOUND" ]; do sleep "$TICK_SECONDS"; done
  if kill -0 "$tool" 2>/dev/null; then echo "  outer $sig: the tool is still running ${SIGNAL_BOUND}s after the signal"; fails=$((fails+1)); kill -KILL "$tool" 2>/dev/null; fi
  wait "$tool" 2>/dev/null
  ended "the tool ended by $sig"
done

# --- an interrupted stop loses no row ------------------------------------------------------------------------------------------------------------------
rm -f "$state_file"
cB="$(stand_make container keep-c "$FRESH_AGE")"; nB="$(stand_make network keep-n "$FRESH_AGE")"; stand_make volume keep-v "$FRESH_AGE" >/dev/null
run add --session --label c-row container:keep-c >/dev/null; run add --session --label n-row network:keep-n >/dev/null; run add --session --label v-row volume:keep-v >/dev/null
check "setup: three Docker rows" "$ROWS_THREE" "$(rows_in "$state_file")"
fresh_start
( export DOCKER_STAND_MODE=stubborn AGENT_KIT_DOCKER_TIMEOUT="$LONG_LIMIT"; cd "$nogit" && exec "$st" stop --session ) >"$tmp/interrupted.out" 2>&1 &
tool=$!
waits_for_docker
kill -TERM "$tool" 2>/dev/null
t0="$(date +%s)"
while kill -0 "$tool" 2>/dev/null && [ $(( $(date +%s) - t0 )) -lt "$SIGNAL_BOUND" ]; do sleep "$TICK_SECONDS"; done
kill -KILL "$tool" 2>/dev/null; wait "$tool" 2>/dev/null
check "a stop ended by TERM while docker hangs: the Docker rows are all still there" "$ROWS_THREE" "$(rows_in "$state_file")"
ended "the interrupted stop"
stand_has container "$cB" && stand_has network "$nB" && stand_has volume keep-v || { echo "  the interrupted stop removed an object"; fails=$((fails+1)); }
out="$(run stop --session)"
grep -Eq "^stopped container:.* c-row" <<<"$out" && grep -Eq "^stopped network:.* n-row" <<<"$out" && grep -Eq "^stopped volume:keep-v v-row" <<<"$out" || { echo "  a later stop did not take the rows: [$out]"; fails=$((fails+1)); }
check "the rows are gone once they were stopped" 0 "$(rows_in "$state_file")"

# A process row stays while its outcome is not reached: the process ignores TERM and the stop waits for it when it is ended.
spawn_deaf() { local p; p="$(sh -c "trap '' TERM; sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; echo "$p" >>"$pids"; echo "$p"; }
rm -f "$state_file"
pd="$(spawn_deaf)"; run add --session --label deaf "$pd" >/dev/null
check "setup: the process row" 1 "$(rows_in "$state_file")"
( cd "$nogit" && exec "$st" stop --session --grace "$LONG_GRACE" ) >"$tmp/deaf.out" 2>&1 &
tool=$!
sleep "$SETTLE_WAIT"
kill -TERM "$tool" 2>/dev/null
t0="$(date +%s)"
while kill -0 "$tool" 2>/dev/null && [ $(( $(date +%s) - t0 )) -lt "$SIGNAL_BOUND" ]; do sleep "$TICK_SECONDS"; done
kill -KILL "$tool" 2>/dev/null; wait "$tool" 2>/dev/null
alive_check "the process that ignores TERM" "$pd"
check "a stop ended by TERM while it waits for a process: the row is still there" 1 "$(rows_in "$state_file")"
out="$(run list --session)"; same "list: the process is still alive and recorded" "$(printf '%s\tdeaf\talive' "$pd")" "$(list_line "$out" "$pd")"
kill -KILL "$pd" 2>/dev/null; wait_gone "$pd"
out="$(run stop --session --grace "$GRACE")"; contains "a later stop names it" "$pd deaf" "$out"
check "its row is gone after that" 0 "$(rows_in "$state_file")"

exit "$fails"
