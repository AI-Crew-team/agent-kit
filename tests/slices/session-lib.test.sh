#!/usr/bin/env bash
# kit/bin/slices/session-lib.sh (sourced): launch_detached OUT ERR RC CMD..., and the process tree functions moved out of
# stages/loop (kill_tree by PID and start time). Only processes this suite starts are signalled.
source "$(dirname "$0")/../lib/lib.sh"
readonly CMD_EXIT=7 NAPS=100 NAP=0.1 LONG_SECONDS=20 SOON_SECONDS=5 SPACED='two words'
readonly NOT_ITS_START='Thu Jan  1 00:00:00 1970'
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"
started=()
cleanup() {   # by PID, and only while that PID still runs what this suite started
  local p
  for p in ${started[@]+"${started[@]}"} $(cat "$tmp"/*.pid 2>/dev/null); do
    case "$(ps -p "$p" -o command= 2>/dev/null)" in *"$tmp"* | "sleep $LONG_SECONDS") kill "$p" 2>/dev/null ;; esac
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
lib="$src/kit/bin/slices/session-lib.sh"
[ -f "$lib" ] || { echo "  kit/bin/slices/session-lib.sh is missing"; exit 1; }
# what the loop's own shell has around these functions; a library that brings its own replaces them
# shellcheck disable=SC2034  # the sourced library reads these
hold_signals=0 pending_exit=""
release_signals() { :; }
# shellcheck source=../../kit/bin/slices/session-lib.sh
source "$lib"

settle() { local i=0; while ! "$@" 2>/dev/null; do i=$((i + 1)); [ "$i" -lt "$NAPS" ] || return 1; sleep "$NAP"; done; }
bad() { echo "  $*"; fails=$((fails + 1)); }
gone() { ! kill -0 "$1" 2>/dev/null; }

# --- launch_detached ------------------------------------------------------------------------------------------------------
cat >"$tmp/cmd" <<'S'
#!/usr/bin/env bash
# cmd DIR ARG: says what it got, waits for DIR/go, exits with the code given.
echo "$$" >"$1/cmd.pid"
read -r line && echo "stdin: $line"
printf 'arg: %s\n' "$2"; echo to-err >&2
i=0; while [ ! -e "$1/go" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
exit 7
S
chmod +x "$tmp/cmd"
began=$SECONDS
piped="$(echo from-the-caller | { launch_detached "$tmp/out" "$tmp/err" "$tmp/rc" "$tmp/cmd" "$tmp" "$SPACED"; printf '%s|%s' "${LAUNCHED_PID:-}" "${LAUNCHED_START:-}"; })"
[ $((SECONDS - began)) -lt "$SOON_SECONDS" ] || bad "launch_detached did not return at once"
pid="${piped%%|*}" start="${piped#*|}"
started+=("$pid")
[[ "$pid" =~ ^[0-9]+$ ]] || bad "LAUNCHED_PID is '$pid'"
[ -n "$start" ] && [ "$start" = "$(proc_start "$pid")" ] || bad "LAUNCHED_START '$start' is not the start time of the process"
# the subshell that launched it has ended: the command still runs, leads its own group and has written no code yet
kill -0 "$pid" 2>/dev/null || bad "the command did not survive the end of its caller"
[ "$(ps -o pgid= -p "$pid" 2>/dev/null | tr -d ' ')" = "$pid" ] || bad "the command is not in a session of its own"
[ ! -e "$tmp/rc" ] || bad "an exit code before the command ended"
: >"$tmp/go"
settle test -s "$tmp/rc" || bad "no exit code file"
[ "$(cat "$tmp/rc" 2>/dev/null)" = "$CMD_EXIT" ] || bad "exit code file holds '$(cat "$tmp/rc" 2>/dev/null)', want $CMD_EXIT"
grep -qx "arg: $SPACED" "$tmp/out" 2>/dev/null || bad "an argument with a space was not kept: $(cat "$tmp/out" 2>/dev/null)"
! grep -q '^stdin:' "$tmp/out" 2>/dev/null || bad "the command read the caller's pipe; want /dev/null"
[ "$(cat "$tmp/err" 2>/dev/null)" = to-err ] || bad "stderr: '$(cat "$tmp/err" 2>/dev/null)'"

# --- the process tree -----------------------------------------------------------------------------------------------------
tree() {   # starts a parent with one child; sets parent and child
  rm -f "$tmp/child.pid"
  bash -c 'sleep "$2" & echo $! >"$1/child.pid"; wait' "$tmp/tree" "$tmp" "$LONG_SECONDS" &
  parent=$!; started+=("$parent")
  settle test -s "$tmp/child.pid"
  child="$(cat "$tmp/child.pid")"
}
tree
kill_tree "$parent" "$NOT_ITS_START"
kill -0 "$parent" 2>/dev/null && kill -0 "$child" 2>/dev/null || bad "kill_tree signalled a PID whose start time does not match"
kill_tree "$parent" "$(proc_start "$parent")"
reap "$parent"
settle gone "$parent" || bad "kill_tree left the process"
settle gone "$child" || bad "kill_tree left the child"

[ "$fails" = 0 ] && echo "session-lib: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
