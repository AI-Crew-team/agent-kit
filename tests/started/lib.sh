# shellcheck shell=bash disable=SC2034,SC2154
# Helpers for the suites of kit/bin/stages/started that use session rows. Source after tests/lib/lib.sh.
# Sets up a throwaway HOME, a repo, a folder outside any repo, a bash 3.2 shim and the cleanup of the processes it starts.
readonly EXIT_USAGE=2
readonly SLEEP_SECONDS=4242
readonly MAC_BASH_MAJOR=3
readonly WAIT_TICKS=60
readonly TICK_SECONDS=0.1
readonly SECONDS_PER_HOUR=3600
readonly OLD_LSTART="Mon Jan  1 00:00:00 2001"
readonly SESSION_A=sess-alpha
readonly SESSION_B=sess-beta
readonly DAY_SECONDS=86400
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
pids="$tmp/pids"; : >"$pids"
# Every process this suite starts is recorded in $pids; the cleanup kills those PIDs, and only while they still run `sleep 4242`.
cleanup() {
  local p
  for p in $(cat "$pids" 2>/dev/null); do
    if ps -o command= -p "$p" 2>/dev/null | grep -q "sleep $SLEEP_SECONDS"; then kill -KILL "$p" 2>/dev/null; fi
  done
  if declare -F stand_reap >/dev/null; then stand_reap; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_STARTED_FILE CODEX_THREAD_ID GROK_SESSION_ID ANTIGRAVITY_CONVERSATION_ID
export CLAUDE_CODE_SESSION_ID="$SESSION_A"
st="$src/kit/bin/stages/started"
state_file="$HOME/.local/state/agent-kit/started.tsv"
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" = '"$MAC_BASH_MAJOR"' ]'; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi
repo="$tmp/repo"; nogit="$tmp/nogit"; mkdir -p "$nogit"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first

run() { ( cd "${DIR:-$nogit}" && "$st" "$@" 2>&1 ); }
rcof() { ( cd "${DIR:-$nogit}" && "$st" "$@" >/dev/null 2>&1 ); echo $?; }
# usage CODE-LABEL ARGS...: exit 2, and for a reason that is not an unknown argument.
usage() { local l="$1" o rc; shift; o="$( ( cd "${DIR:-$nogit}" && "$st" "$@" 2>&1 ) )"; rc=$?; check "$l" "$EXIT_USAGE" "$rc"; lacks "$l: not an unknown argument" "unknown argument" "$o"; }
as() { local sid="$1"; shift; ( export CLAUDE_CODE_SESSION_ID="$sid"; "$@" ); }   # as SESSION FUNCTION ARGS...
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
spawn() {
  local p
  p="$(sh -c "sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"
  echo "$p" >>"$pids"; echo "$p"
}
alive() { kill -0 "$1" 2>/dev/null; }
wait_gone() { for _ in $(seq 1 "$WAIT_TICKS"); do alive "$1" || return 0; sleep "$TICK_SECONDS"; done; return 1; }
lstart_of() { LC_ALL=C ps -o lstart= -p "$1" | sed 's/^ *//; s/ *$//'; }
gone_check() { wait_gone "$2" || { echo "  $1: process $2 still runs"; fails=$((fails+1)); }; }
alive_check() { alive "$2" || { echo "  $1: process $2 was stopped"; fails=$((fails+1)); }; }
rows_in() { if [ -f "$1" ]; then grep -c . "$1" | tr -d ' '; else echo 0; fi; }
# col N TEXT: column N (tab separated) of every line, one per line.
col() { awk -F'\t' -v n="$1" '{ print $n }' <<<"$2"; }
# list_line TEXT FIRST-COLUMN: the line of a `list` whose first column is FIRST-COLUMN, columns 1, 3 and 4 only (column 2 is the item or session).
list_line() { awk -F'\t' -v k="$2" '$1 == k { print $1 "\t" $3 "\t" $4 }' <<<"$1"; }
# age_rows SECONDS FILE: every field that is a whole number within a day of now moves back by SECONDS (the row's epoch, a keep's time or expiry),
# whatever column the tool keeps it in; a start time as `ps` prints it is not a number and stays.
age_rows() {
  [ -f "$2" ] || return 0
  local now; now="$(date +%s)"
  awk -F'\t' -v OFS='\t' -v now="$now" -v by="$1" -v day="$DAY_SECONDS" '{
    for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/ && $i > now - day && $i < now + day) $i = $i - by
    print }' "$2" >"$2.new" && mv "$2.new" "$2"
}
# fake_lstart PID FILE: the start time recorded for PID becomes an old one, so the PID reads as reused.
fake_lstart() {
  [ -f "$2" ] || return 0
  local real; real="$(lstart_of "$1")"
  awk -F'\t' -v OFS='\t' -v r="$real" -v old="$OLD_LSTART" '{
    for (i = 1; i <= NF; i++) { f = $i; gsub(/^ +| +$/, "", f); if (f == r) $i = old }
    print }' "$2" >"$2.new" && mv "$2.new" "$2"
}
