#!/usr/bin/env bash
# kit/skills/sup/scripts/leftovers.sh: lists agent shells still running under the session, and orphaned processes
# whose working folder is inside the project. The test stands in for the Claude Code process (SUP_SESSION_PID=$$)
# and stops only the processes it started, by PID.
source "$(dirname "$0")/../lib/lib.sh"
readonly SLEEP_AGENT_SHELL=301
readonly SLEEP_SESSION_CHILD=302
readonly SLEEP_ORPHAN_IN_PROJECT=303
readonly SLEEP_ORPHAN_ELSEWHERE=304
readonly SLEEP_LIVE_PARENT=305
readonly SETTLE_SECONDS=3
readonly SECONDS_PER_MINUTE=60
readonly MIN_LOOP_AGE_SECONDS=2
lo="$src/kit/skills/sup/scripts/leftovers.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
pids=()
cleanup() { for p in "${pids[@]}"; do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done; rm -rf "$tmp"; }
trap cleanup EXIT
proj="$tmp/proj"; other="$tmp/other"; empty="$tmp/empty"; mkdir -p "$proj/sub" "$other" "$empty"
orphan() {   # orphan DIR SECONDS: start sleep in DIR and let its parent exit, so its parent becomes PID 1
  (cd "$1" && sleep "$2" >/dev/null 2>&1 & echo $! >"$tmp/pid")
  pids+=("$(cat "$tmp/pid")")
}

out="$(SUP_SESSION_PID=$$ bash "$lo" "$empty")"; check "nothing found exits 0" 0 $?
contains "nothing found says none" "none" "$out"

# An agent shell under the session: its command names a shell snapshot, like the Bash tool's.
bash -c "sleep $SLEEP_AGENT_SHELL; :" shell-snapshots/fake & pids+=("$!")
# An agent shell that loops on short sleeps, written like the Bash tool's (snapshot preamble, then eval).
bash -c "source $tmp/shell-snapshots/s.sh 2>/dev/null || true && eval 'until false; do sleep 1; done'" & loop="$!"; pids+=("$loop")
# A session child that is not an agent shell (an MCP server, say) is left out.
sleep "$SLEEP_SESSION_CHILD" & pids+=("$!")
orphan "$proj/sub" "$SLEEP_ORPHAN_IN_PROJECT"; proj_orphan="${pids[${#pids[@]}-1]}"
orphan "$other" "$SLEEP_ORPHAN_ELSEWHERE"
# A process in the project with a live parent is not an orphan.
(cd "$proj" && exec sleep "$SLEEP_LIVE_PARENT") & pids+=("$!")
sleep "$SETTLE_SECONDS"

out="$(SUP_SESSION_PID=$$ bash "$lo" "$proj")"; check "found exits 0" 0 $?
contains "agent shell's command listed as running" "$(printf 'running\t')" "$out"
contains "agent shell's child listed inside it" "$(printf 'inside\t%s\t' "$(pgrep -P "${pids[0]}" sleep)")" "$out"
loop_line="$(printf '%s\n' "$out" | awk -F'\t' -v p="$loop" '$1=="running" && $2==p')"
loop_secs="$(printf '%s\n' "$loop_line" | awk -F'\t' -v spm="$SECONDS_PER_MINUTE" '{n=split($3,t,":"); print t[n-1]*spm+t[n]}')"
aged=1; [ "${loop_secs:-0}" -ge "$MIN_LOOP_AGE_SECONDS" ] && aged=0
check "a looping shell shows its own age, not its latest sleep's" 0 "$aged"
contains "a looping shell shows the agent's command, not the snapshot preamble" "$(printf '\tuntil false; do sleep 1')" "$loop_line"
contains "the loop's current sleep is listed inside it" "$(printf 'inside\t')" "$out"
lacks "non-agent session child left out" "sleep $SLEEP_SESSION_CHILD" "$out"
contains "orphan inside the project listed" "$(printf 'orphan\t%s\t' "$proj_orphan")" "$out"
lacks "orphan outside the project left out" "sleep $SLEEP_ORPHAN_ELSEWHERE" "$out"
lacks "process with a live parent left out" "sleep $SLEEP_LIVE_PARENT" "$out"
lacks "says none when something was found" "none" "$out"

[ "$fails" = 0 ] && echo "ok" || exit 1
