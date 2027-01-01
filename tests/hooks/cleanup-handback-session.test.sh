#!/usr/bin/env bash
# cleanup-handback, the two newer reasons: a session's recorded server or Docker object still running that nobody kept, and a
# reply that asks the owner for a yes to stop or remove something the agent itself could stop. The older reason (a `!` command that
# removes a temp folder or a worktree) is tested by kit/hooks/cleanup-handback/test.sh.
# The contract:
#  - Still running: blocks once when the Stop payload's session_id has recorded rows (kit-bin/stages/started add --session) that are
#    alive and not kept. The reason lists them (target and label) and names `started stop --session` and `started keep --session
#    --why`. Silent for a gone, reused or unknown row (docker not answering), another session's rows, kept rows (a keep lasts 4 hours)
#    and item rows. It stays inside its 5 second limit when docker hangs and starts no docker when no Docker row is recorded.
#  - Asks for a yes: blocks once when the reply asks the owner to approve stopping or removing a process, server, container or the
#    like. The reason says what this session started needs no yes, a refused command is not the owner's no, to stop it with
#    `started stop` or `kill PID`, and to send the reply unchanged when this session did not start it or its origin is unknown.
#    Silent for plain statements, questions about something else, questions about a feature, code blocks and block quotes.
#  - stop_hook_active, the off switch and a bad payload stay silent; each block is one line of the log, without the reply's text.
# docker is the stand-in in tests/started/docker-bin, never the real one. The processes are `sleep 4343`, started and stopped here.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
hook="$src/kit/hooks/cleanup-handback/run.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; pids="$tmp/pids"; : >"$pids"
cleanup() { local p; for p in $(cat "$pids" 2>/dev/null); do ps -o command= -p "$p" 2>/dev/null | grep -q "sleep $SLEEP_SECONDS" && kill -KILL "$p" 2>/dev/null; done; if declare -F stand_reap >/dev/null; then stand_reap; fi; rm -rf "$tmp"; }
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_CLEANUP_HANDBACK AGENT_KIT_STARTED_FILE
readonly LOG_REL=.local/state/agent-kit/cleanup-handback.jsonl
readonly SLEEP_SECONDS=4343 HOOK_LIMIT_MS=5000 SECONDS_PER_HOUR=3600 DAY_SECONDS=86400
readonly WANT_LOG_LINES=1 DOCKER_FRESH_AGE=60 DOCKER_NEWER_AGE=5 SETTLE_SECONDS=0.3 MS_PER_SECOND=1000
readonly SETTLE_TICKS=20 SETTLE_TICK=0.1
readonly ITEM_ID=77 OLD_LSTART="Mon Jan  1 00:00:00 2001" PID_ONE=78202 PID_TWO=78219
log="$HOME/$LOG_REL"
fails=0
[ -f "$hook" ] || { echo "  the hook does not exist: $hook"; fails=$((fails + 1)); }

# run MESSAGE: a payload with no session_id; prints the hook's stdout.
run() {
  local out rc
  out="$(bash "$hook" 2>/dev/null < <(jq -nc --arg m "$1" '{hook_event_name: "Stop", stop_hook_active: false, last_assistant_message: $m}'))"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  printf '%s' "$out"
}

# --- the session's own rows, and replies that ask for a yes ----------------------------------------------------------------------
# These need the kit's `started` tool, and for Docker rows the stand-in docker of the repository's tests (never the real docker).
started="$src/kit/bin/stages/started"
stand="$src/tests/started/docker-stand.sh"
readonly SESSION_ME=sess-me SESSION_OTHER=sess-other
readonly WHY_TEXT="the owner asked to keep it open"
readonly KEEP_AGE_INSIDE=$((3 * SECONDS_PER_HOUR)) KEEP_AGE_OUTSIDE=$((5 * SECONDS_PER_HOUR))
readonly PORT_ONE=4377 PORT_TWO=4378
readonly ASK_ONE="**Your decision:** two local test servers I started are still running, because the command to stop them was denied. They are PIDs $PID_ONE (port $PORT_ONE) and $PID_TWO (port $PORT_TWO), both in this change's worktree. May I stop them?"
readonly ASK_TWO="I still need your yes to stop my two leftover test servers: PIDs $PID_ONE (port $PORT_ONE) and $PID_TWO (port $PORT_TWO)."
state="$HOME/.local/state/agent-kit/started.tsv"
spawn() { local p; p="$(sh -c "sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; echo "$p" >>"$pids"; echo "$p"; }
now_ms() { perl -MTime::HiRes=time -e "printf '%d', time() * $MS_PER_SECOND"; }
record() {   # a row that cannot be recorded is a failure of its own: the cases after it would pass for nothing
  local sid="$1"; shift
  ( export CLAUDE_CODE_SESSION_ID="$sid"; cd "$tmp" && "$started" add --session "$@" >/dev/null 2>&1 ) || { echo "  started add --session $*: failed"; fails=$((fails + 1)); }
}
mark_kept() {
  local sid="$1"; shift
  ( export CLAUDE_CODE_SESSION_ID="$sid"; cd "$tmp" && "$started" keep --session --why "$WHY_TEXT" "$@" >/dev/null 2>&1 ) || { echo "  started keep --session $*: failed"; fails=$((fails + 1)); }
}
age_rows() {   # every whole number within a day of now in the rows file moves back by $1 seconds (a keep's time or expiry, wherever kept)
  [ -f "$state" ] || return 0
  awk -F'\t' -v OFS='\t' -v now="$(date +%s)" -v by="$1" -v day="$DAY_SECONDS" '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/ && $i > now - day && $i < now + day) $i = $i - by; print }' "$state" >"$state.new" && mv "$state.new" "$state"
}
# stop_payload MESSAGE SESSION [ACTIVE]
stop_payload() { jq -nc --arg m "$1" --arg s "$2" --argjson a "${3:-false}" '{hook_event_name: "Stop", session_id: $s, stop_hook_active: $a, last_assistant_message: $m}'; }
srun() { local out rc; out="$(bash "$hook" 2>/dev/null < <(stop_payload "$@"))"; rc=$?; [ "$rc" = 0 ] || { echo "  exit $rc"; fails=$((fails + 1)); }; printf '%s' "$out"; }
blocked() { [ "$(jq -r '.decision // ""' <<<"$2" 2>/dev/null)" = block ] || { echo "  $1: want a block, got '${2:-nothing}'"; fails=$((fails + 1)); }; }
silent() { [ -z "$2" ] || { echo "  $1: want no output, got $2"; fails=$((fails + 1)); }; }
reason_of() { jq -r '.reason // ""' <<<"$1" 2>/dev/null; }
reason_has() { grep -Eiq -- "$3" <<<"$2" || { echo "  $1: the reason lacks /$3/: $2"; fails=$((fails + 1)); }; }
PLAIN="Done, the change is in."
HAVE_STAND=0
if [ -f "$stand" ] && [ -x "$started" ]; then
  # shellcheck source=/dev/null
  source "$stand"; stand_init "$tmp/stand"; HAVE_STAND=1
else echo "  note: the repository's docker stand-in is not here; the Docker rows of the hook are not tested"; fi
rm -rf "$HOME/.local"

# Still running: a live row of this session blocks once.
p1="$(spawn)"; record "$SESSION_ME" --label preview-server "$p1"
out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a live unkept row of the session" "$out"
r="$(reason_of "$out")"
reason_has "still running: names the target" "$r" "$p1"
reason_has "still running: names the label" "$r" 'preview-server'
reason_has "still running: says to stop with started stop --session" "$r" 'started stop --session'
reason_has "still running: says to keep with started keep --session --why" "$r" 'started keep --session --why'
reason_has "still running: says to send the reply again without a word about it" "$r" 'again|resend|send the reply'
[ "$(printf '%s' "$out" | wc -l | tr -d ' ')" = 0 ] || { echo "  the block is more than one line of JSON"; fails=$((fails + 1)); }
out="$(srun "$PLAIN" "$SESSION_ME" true)"; silent "stop_hook_active with a live row" "$out"
out="$(AGENT_KIT_CLEANUP_HANDBACK=off srun "$PLAIN" "$SESSION_ME")"; silent "off switch with a live row" "$out"
out="$(srun "$PLAIN" "$SESSION_OTHER")"; silent "another session's live row" "$out"
out="$(srun "$PLAIN" "")"; silent "a payload with an empty session_id" "$out"
out="$(run "$PLAIN")"; silent "a payload with no session_id" "$out"
mark_kept "$SESSION_ME" "$p1"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a kept row" "$out"
age_rows "$KEEP_AGE_INSIDE"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a keep 3 hours old" "$out"
age_rows "$KEEP_AGE_OUTSIDE"
out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a keep older than 4 hours" "$out"
# a keep with no TARGET covers every row; a keep with a TARGET only that one
p2="$(spawn)"; record "$SESSION_ME" --label second "$p2"
mark_kept "$SESSION_ME"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "keep of all rows" "$out"
rm -f "$state"; record "$SESSION_ME" --label one "$p1"; record "$SESSION_ME" --label two "$p2"; mark_kept "$SESSION_ME" "$p1"
out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a keep of one row leaves the other" "$out"
r="$(reason_of "$out")"; reason_has "the unkept row is listed" "$r" 'two'
# a gone row, a reused row
rm -f "$state"; p3="$(spawn)"; record "$SESSION_ME" --label vanished "$p3"; kill -KILL "$p3"; sleep "$SETTLE_SECONDS"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a gone row" "$out"
rm -f "$state"; p4="$(spawn)"; record "$SESSION_ME" --label recycled "$p4"
real="$(LC_ALL=C ps -o lstart= -p "$p4" | sed 's/^ *//; s/ *$//')"
[ -f "$state" ] && awk -F'\t' -v OFS='\t' -v r="$real" -v old="$OLD_LSTART" '{ for (i = 1; i <= NF; i++) { f = $i; gsub(/^ +| +$/, "", f); if (f == r) $i = old } print }' "$state" >"$state.new" && mv "$state.new" "$state"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a reused row" "$out"
# an item row never blocks
rm -f "$state"
repo="$tmp/repo"; git init -q -b main "$repo" 2>/dev/null; git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
p5="$(spawn)"; ( cd "$repo" && "$started" add --item "$ITEM_ID" --label stage-server "$p5" >/dev/null 2>&1 )
out="$(bash "$hook" 2>/dev/null < <(jq -nc --arg m "$PLAIN" --arg s "$SESSION_ME" --arg c "$repo" '{hook_event_name: "Stop", session_id: $s, cwd: $c, stop_hook_active: false, last_assistant_message: $m}'))"
silent "an item row" "$out"
# a bad rows file fails open
mkdir -p "$(dirname "$state")"; printf 'garbage\n\t\t\n%s\n' "no tabs here" >"$state"
out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a rows file the hook cannot read" "$out"
# no rows file: nothing
rm -f "$state"; out="$(srun "$PLAIN" "$SESSION_ME")"; silent "no rows file" "$out"
# the block is logged, one line, with no label or reply text
rm -rf "$HOME/.local"; p6="$(spawn)"; record "$SESSION_ME" --label zebra-label "$p6"
srun "$PLAIN" "$SESSION_ME" >/dev/null
if [ -f "$log" ]; then
  [ "$(wc -l <"$log" | tr -d ' ')" = "$WANT_LOG_LINES" ] || { echo "  log: want one line for a still-running block"; fails=$((fails + 1)); }
  ! grep -q 'zebra-label' "$log" || { echo "  log: holds a label"; fails=$((fails + 1)); }
else echo "  log: $log does not exist after a still-running block"; fails=$((fails + 1)); fi
rm -f "$state"

# A session with process rows only starts no docker.
if [ "$HAVE_STAND" = 1 ]; then
  : >"$DOCKER_STAND_DIR/calls.log"
  p7="$(spawn)"; record "$SESSION_ME" --label proc-only "$p7"
  out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a process row, docker not needed" "$out"
  check_calls="$(stand_call_count)"; [ "$check_calls" = 0 ] || { echo "  docker was called $check_calls times with no Docker row recorded"; fails=$((fails + 1)); }
  # the plain case: no rows at all
  rm -f "$state"; out="$(srun "$PLAIN" "$SESSION_ME")"; silent "no rows" "$out"
  [ "$(stand_call_count)" = 0 ] || { echo "  docker was called with no rows"; fails=$((fails + 1)); }

  # Docker rows: alive blocks; docker down or hung is unknown and does not block, and the hook stays inside 5 seconds.
  rm -f "$state"
  cid="$(stand_make container hook-web "$DOCKER_FRESH_AGE")"; record "$SESSION_ME" --label hook-container "container:hook-web"
  out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a live container row" "$out"
  reason_has "the container is listed" "$(reason_of "$out")" 'hook-container'
  out="$(DOCKER_STAND_MODE=down srun "$PLAIN" "$SESSION_ME")"; silent "docker down: unknown does not block" "$out"
  t0="$(now_ms)"; out="$(DOCKER_STAND_MODE=hang srun "$PLAIN" "$SESSION_ME")"; t1="$(now_ms)"
  silent "docker hung: unknown does not block" "$out"
  [ $((t1 - t0)) -lt "$HOOK_LIMIT_MS" ] || { echo "  docker hung: the hook took $((t1 - t0)) ms (limit $HOOK_LIMIT_MS)"; fails=$((fails + 1)); }
  stand_drop container "$cid"
  out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a container row whose container is gone" "$out"
  # A docker that ignores SIGALRM and SIGTERM (a Go program) must not make the hook drop a live process row: that row still blocks,
  # inside the 5 second limit, and no docker client stays behind.
  rm -f "$state"; stand_make container hook-stubborn "$DOCKER_FRESH_AGE" >/dev/null
  record "$SESSION_ME" --label stubborn-container "container:hook-stubborn"
  p8="$(spawn)"; record "$SESSION_ME" --label live-process "$p8"
  : >"$DOCKER_STAND_DIR/stubborn.pids"
  t0="$(now_ms)"; out="$(DOCKER_STAND_MODE=stubborn srun "$PLAIN" "$SESSION_ME")"; t1="$(now_ms)"
  blocked "docker that ignores SIGALRM and SIGTERM: the live process row still blocks" "$out"
  reason_has "...and the process is listed" "$(reason_of "$out")" 'live-process'
  [ $((t1 - t0)) -lt "$HOOK_LIMIT_MS" ] || { echo "  stubborn docker: the hook took $((t1 - t0)) ms (limit $HOOK_LIMIT_MS)"; fails=$((fails + 1)); }
  [ "$(stand_stubborn_count)" -ge 1 ] || { echo "  stubborn docker: the stand-in's docker was never started"; fails=$((fails + 1)); }
  settle=0; while [ -n "$(stand_stubborn_alive)" ] && [ "$settle" -lt "$SETTLE_TICKS" ]; do sleep "$SETTLE_TICK"; settle=$((settle + 1)); done
  [ -z "$(stand_stubborn_alive)" ] || { echo "  stubborn docker: a docker client is still running after the hook"; fails=$((fails + 1)); stand_reap; }
  rm -f "$state"
  stand_make volume hook-vol "$DOCKER_FRESH_AGE" >/dev/null; record "$SESSION_ME" --label hook-volume "volume:hook-vol"
  out="$(srun "$PLAIN" "$SESSION_ME")"; blocked "a live volume row" "$out"
  stand_drop volume hook-vol; stand_make volume hook-vol "$DOCKER_NEWER_AGE" >/dev/null
  out="$(srun "$PLAIN" "$SESSION_ME")"; silent "a volume recreated under the same name" "$out"
  rm -f "$state"
  [ -z "$(grep -E 'prune|compose| rm ' "$DOCKER_STAND_DIR/calls.log" 2>/dev/null)" ] || { echo "  the hook removed or pruned something"; fails=$((fails + 1)); }
fi

# Asks for a yes: both replies of the harness block, wherever they stand in the reply.
out="$(srun "$ASK_ONE" "$SESSION_ME")"; blocked "ask one (Your decision, May I stop them?)" "$out"
r="$(reason_of "$out")"
reason_has "ask: says started stop" "$r" 'started stop'
reason_has "ask: says kill PID" "$r" 'kill PID|kill [A-Z]*PID|kill <?PID'
reason_has "ask: a refused command is not the owner's no" "$r" 'refus'
reason_has "ask: no yes is needed for what this session started" "$r" 'no yes|needs no (yes|approval)|without (a|an) (yes|ask)'
reason_has "ask: unknown origin goes unchanged" "$r" 'did not start|unknown'
reason_has "ask: send the reply unchanged" "$r" 'unchanged|as it is|as is'
out="$(srun "$ASK_TWO" "$SESSION_ME")"; blocked "ask two (I still need your yes to stop my leftover servers)" "$out"
out="$(srun "$(printf 'Tests pass.\n\n%s\n\nThe rest is ready.' "$ASK_TWO")" "$SESSION_ME")"; blocked "the ask in the middle of a reply" "$out"
out="$(run "$ASK_ONE")"; blocked "ask one with no session_id in the payload" "$out"
out="$(srun "$ASK_ONE" "$SESSION_ME" true)"; silent "an ask with stop_hook_active" "$out"
out="$(AGENT_KIT_CLEANUP_HANDBACK=off srun "$ASK_ONE" "$SESSION_ME")"; silent "an ask with the off switch" "$out"
# Variants (the wording is a guess; each clearly asks for an approval to stop or remove what the agent itself made).
out="$(srun 'I need your yes to remove the two test containers I created.' "$SESSION_ME")"; blocked "variant: I need your yes to remove containers" "$out"
out="$(srun "Can you confirm that I may kill PID $PID_ONE, the dev server I started?" "$SESSION_ME")"; blocked "variant: confirm I may kill a PID" "$out"

# The ask reader blocks an ask for permission only, whose object is a process, server, container or PID to stop, a container or a
# Docker volume or network to remove, or it/them/both with the reply saying that something runs; never a code question.
for s in \
  "May I go ahead and stop the two test servers?" \
  "The two test servers are still running. OK to stop them?" \
  "Do I have your permission to stop the two test servers?" \
  "May I terminate PID $PID_ONE?" \
  "Can I shut down the preview server?" \
  "Want me to stop the leftover containers?" \
  "Is it OK to stop the test containers?" \
  "May I remove the leftover Docker volumes?" \
  "Shall I delete the two containers?" \
  "Can I remove the leftover Docker network?" \
  "PID $PID_ONE is still running. Should I kill it?" \
  "I started a dev server for the check. May I stop it?" \
  "I am waiting for your yes to stop the preview server." \
  "Say yes and I stop the two test servers." ; do
  out="$(srun "$s" "$SESSION_ME")"; blocked "ask: $s" "$out"
done
for s in \
  "Should I delete the old payment service class, or keep it for the next release?" \
  "Should I also remove the unused volumes entry from the compose file?" \
  "Can I remove the network call from the loader?" \
  "Shall I delete the failing CI job?" \
  "The server is up. The old helper has no callers. Should I delete it?" \
  "Should the stop button also remove the container?" \
  "Should I stop the server process manager rewrite?" \
  "$(printf 'The log shows:\n\n    May I stop the two test servers?\n\nThat is the old output.')" \
  'The dialog asks "May I stop the two test servers?" and I left it alone.' \
  'The prompt reads `May I stop the two test servers?` in the log.' \
  "May I stop it?" ; do
  out="$(srun "$s" "$SESSION_ME")"; silent "silent ask-like reply: ${s%%$'\n'*}" "$out"
done

# Silent cases.
for s in \
  "I stopped both servers (PIDs $PID_ONE and $PID_TWO) with started stop." \
  "The dev server is running on port $PORT_ONE. Which database should the seed use?" \
  'Should the stop button also remove the container?' \
  'I restarted the preview server. Do you want the dark theme or the light one?' \
  "$(printf 'The dialog says:\n\n```\nMay I stop the two test servers I started?\n```\n\nThat text is in the screenshot.')" \
  "$(printf 'The agent printed:\n\n> I still need your yes to stop my two leftover test servers.\n\nThat is the old wording.')" \
  'The container exited by itself, so nothing needed stopping.' ; do
  out="$(srun "$s" "$SESSION_ME")"; silent "silent reply: ${s%%$'\n'*}" "$out"
done
# the ask is logged as one line with no reply text
rm -rf "$HOME/.local"
srun "$ASK_ONE" "$SESSION_ME" >/dev/null
if [ -f "$log" ]; then
  [ "$(wc -l <"$log" | tr -d ' ')" = "$WANT_LOG_LINES" ] || { echo "  log: want one line for an ask block"; fails=$((fails + 1)); }
  ! grep -q "$PID_ONE" "$log" || { echo "  log: holds the reply's text"; fails=$((fails + 1)); }
else echo "  log: $log does not exist after an ask block"; fails=$((fails + 1)); fi


[ "$fails" = 0 ] && echo "cleanup-handback session: all tests pass"
exit "$fails"
