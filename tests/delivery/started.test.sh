#!/usr/bin/env bash
# kit/bin/stages/started: records PID, start time and item for each server, preview or watcher a stage starts; `stop` signals
# exactly those PIDs, and only while the start time still matches. The processes are `sleep 4242`, started here and
# stopped here by PID. Fixture repo is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SLEEP_SECONDS=4242
readonly MAC_BASH_MAJOR=3
readonly WAIT_TICKS=60
readonly TICK_SECONDS=0.1
readonly SETTLE_SECONDS=0.3
readonly REUSE_SETTLE_SECONDS=0.5
readonly EPOCH_SLACK_SECONDS=60
readonly OLD_LSTART="Mon Jan  1 00:00:00 2001"
readonly ITEM_WEB=7
readonly ITEM_DB=8
readonly ITEM_NO_ROWS=99
readonly ITEM_STUBBORN=9
readonly ITEM_POLITE=14
readonly ITEM_REUSED=10
readonly ITEM_GONE=11
readonly ITEM_FORGOTTEN=12
readonly ITEM_SHARED=13
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
pids="$tmp/pids"; : >"$pids"
# Every process this suite starts is recorded in $pids; the cleanup kills those PIDs, and only while they still run `sleep 4242`.
cleanup() {
  local p
  for p in $(cat "$pids" 2>/dev/null); do
    if ps -o command= -p "$p" 2>/dev/null | grep -q "sleep $SLEEP_SECONDS"; then kill -KILL "$p" 2>/dev/null; fi
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
st="$src/kit/bin/stages/started"
# The kit must work with macOS bash 3.2 (empty arrays under set -u): make "env bash" mean /bin/bash when it is 3.2.
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" = '"$MAC_BASH_MAJOR"' ]'; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
tsv="$repo/.git/agent-kit/started.tsv"

run() { ( cd "${DIR:-$repo}" && "$st" "$@" 2>&1 ); }
rcof() { ( cd "${DIR:-$repo}" && "$st" "$@" >/dev/null 2>&1 ); echo $?; }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
# spawn [ignore-term]: prints the PID of a `sleep 4242` that no shell of this suite is the parent of, so nobody has to reap it.
spawn() {
  local p
  if [ "${1:-}" = ignore-term ]; then p="$(sh -c "trap '' TERM; sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"
  else p="$(sh -c "sleep $SLEEP_SECONDS >/dev/null 2>&1 </dev/null & echo \$!")"; fi
  echo "$p" >>"$pids"; echo "$p"
}
alive() { kill -0 "$1" 2>/dev/null; }
wait_gone() { local i; for i in $(seq 1 "$WAIT_TICKS"); do alive "$1" || return 0; sleep "$TICK_SECONDS"; done; return 1; }
lstart_of() { LC_ALL=C ps -o lstart= -p "$1" | sed 's/^ *//; s/ *$//'; }
rows() { if [ -f "$tsv" ]; then wc -l <"$tsv" | tr -d ' '; else echo 0; fi; }
gone_check() { wait_gone "$2" || { echo "  $1: process $2 still runs"; fails=$((fails+1)); }; }
alive_check() { alive "$2" || { echo "  $1: process $2 was stopped"; fails=$((fails+1)); }; }

# --- help and usage errors -------------------------------------------------------------------------------------------
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help names the tool" "started" "$out"
out="$(run -h)"; rc=$?; check "-h" 0 "$rc"
check "no arguments" "$EXIT_USAGE" "$(rcof)"
check "unknown subcommand" "$EXIT_USAGE" "$(rcof bogus)"
p="$(spawn)"
check "add without --item" "$EXIT_USAGE" "$(rcof add "$p")"
check "add without a PID" "$EXIT_USAGE" "$(rcof add --item "$ITEM_WEB")"
check "add with a PID that is not a number" "$EXIT_USAGE" "$(rcof add --item "$ITEM_WEB" abc)"
check "stop without --item" "$EXIT_USAGE" "$(rcof stop)"
check "forget without --item" "$EXIT_USAGE" "$(rcof forget)"
check "list with an unknown flag" "$EXIT_USAGE" "$(rcof list --bogus)"
check "outside a git worktree" "$EXIT_USAGE" "$(DIR="$tmp" rcof list)"
check "nothing was recorded by the refusals" 0 "$(rows)"

# --- add: the row has item, pid, start time, label and an epoch; a PID that is not running is refused -----------------
p1="$(spawn)"
out="$(run add --item "$ITEM_WEB" --label web "$p1")"; rc=$?; check "add" 0 "$rc"
check "one row" 1 "$(rows)"
row="$(head -n 1 "$tsv" 2>/dev/null)"
same "row: item" "$ITEM_WEB" "$(awk -F'\t' '{print $1}' <<<"$row")"
same "row: pid" "$p1" "$(awk -F'\t' '{print $2}' <<<"$row")"
same "row: start time as ps reports it" "$(lstart_of "$p1")" "$(awk -F'\t' '{print $3}' <<<"$row" | sed 's/^ *//; s/ *$//')"
same "row: label" web "$(awk -F'\t' '{print $4}' <<<"$row")"
epoch="$(awk -F'\t' '{print $5}' <<<"$row")"
case "$epoch" in ''|*[!0-9]*) echo "  row: epoch is not a number: [$epoch]"; fails=$((fails+1)) ;; *) [ "$epoch" -ge "$(( $(date +%s) - EPOCH_SLACK_SECONDS ))" ] || { echo "  row: epoch is old: $epoch"; fails=$((fails+1)); } ;; esac
gone="$(spawn)"; kill -KILL "$gone"; wait_gone "$gone"
out="$(run add --item "$ITEM_WEB" --label dead "$gone")"; rc=$?; check "add refuses a PID that is not running" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  add of a dead PID: no reason printed"; fails=$((fails+1)); }
check "the refusal added no row" 1 "$(rows)"

# --- list: PID, item, label, alive|gone|reused, tab separated --------------------------------------------------------
p2="$(spawn)"; run add --item "$ITEM_DB" --label db "$p2" >/dev/null
p3="$(spawn)"; run add --item "$ITEM_WEB" --label watcher "$p3" >/dev/null
p4="$(spawn)"   # a bystander: the same command line, never recorded
out="$(run list)"; rc=$?; check "list" 0 "$rc"
contains "list: web alive" "$(printf '%s\t%s\tweb\talive' "$p1" "$ITEM_WEB")" "$out"
contains "list: db alive" "$(printf '%s\t%s\tdb\talive' "$p2" "$ITEM_DB")" "$out"
out="$(run list --item "$ITEM_WEB")"
contains "list --item $ITEM_WEB: watcher" "$(printf '%s\t%s\twatcher\talive' "$p3" "$ITEM_WEB")" "$out"
lacks "list --item $ITEM_WEB: not item 8" "db" "$out"
out="$(run list --item "$ITEM_NO_ROWS")"; rc=$?; check "list of an item with no rows" 0 "$rc"; same "prints nothing" "" "$out"

# --- stop: TERM to the recorded PIDs of one item, only while the start time matches ---------------------------------------
out="$(run stop --item "$ITEM_WEB" --grace 1)"; rc=$?; check "stop item $ITEM_WEB" 0 "$rc"
contains "stop: web" "stopped $p1 web" "$out"
contains "stop: watcher" "stopped $p3 watcher" "$out"
lacks "stop: not the other item" "$p2" "$out"
gone_check "stop: web" "$p1"; gone_check "stop: watcher" "$p3"
alive_check "stop: item 8 is untouched" "$p2"
alive_check "stop: a process with the same command line but no row is untouched" "$p4"
out="$(run list)"
lacks "the rows of item 7 are gone" "web" "$out"; lacks "watcher row gone" "watcher" "$out"
contains "item 8 keeps its row" "$(printf '%s\t%s\tdb\talive' "$p2" "$ITEM_DB")" "$out"

# a process that ignores TERM is killed after the grace period
pt="$(spawn ignore-term)"; run add --item "$ITEM_STUBBORN" --label stubborn "$pt" >/dev/null
kill -TERM "$pt"; sleep "$SETTLE_SECONDS"
alive "$pt" || { echo "  precondition: the process did not ignore TERM"; fails=$((fails+1)); }
out="$(run stop --item "$ITEM_STUBBORN" --grace 1)"; rc=$?; check "stop of a process that ignores TERM" 0 "$rc"
contains "stopped, after KILL" "stopped $pt stubborn" "$out"
gone_check "stubborn process" "$pt"

# the default grace period (3 seconds) is enough for a process that stops on TERM
pq="$(spawn)"; run add --item "$ITEM_POLITE" --label polite "$pq" >/dev/null
out="$(run stop --item "$ITEM_POLITE")"; rc=$?; check "stop with the default grace" 0 "$rc"; contains "stopped" "stopped $pq polite" "$out"
gone_check "polite process" "$pq"

# --- a reused PID: same number, other start time; left alone ----------------------------------------------------------------
p5="$(spawn)"; run add --item "$ITEM_REUSED" --label svc "$p5" >/dev/null
awk -F'\t' -v OFS='\t' -v p="$p5" -v old="$OLD_LSTART" '$2 == p { $3 = old } { print }' "$tsv" >"$tsv.new" && mv "$tsv.new" "$tsv"
out="$(run list --item "$ITEM_REUSED")"; contains "list: reused" "$(printf '%s\t%s\tsvc\treused' "$p5" "$ITEM_REUSED")" "$out"
out="$(run stop --item "$ITEM_REUSED" --grace 1)"; rc=$?; check "stop of a reused PID" 0 "$rc"
contains "reused is named" "reused $p5 svc: start time differs, left alone" "$out"
lacks "reused is not reported as stopped" "stopped $p5" "$out"
sleep "$REUSE_SETTLE_SECONDS"
alive_check "the process with a reused PID" "$p5"
out="$(run list --item "$ITEM_REUSED")"; same "the row of the reused PID is gone" "" "$out"

# --- a PID that is gone -------------------------------------------------------------------------------------------------------
p6="$(spawn)"; run add --item "$ITEM_GONE" --label tmp "$p6" >/dev/null
kill -KILL "$p6"; wait_gone "$p6"
out="$(run list --item "$ITEM_GONE")"; contains "list: gone" "$(printf '%s\t%s\ttmp\tgone' "$p6" "$ITEM_GONE")" "$out"
out="$(run stop --item "$ITEM_GONE")"; rc=$?; check "stop of a gone PID" 0 "$rc"; contains "gone is named" "gone $p6 tmp" "$out"
out="$(run list --item "$ITEM_GONE")"; same "its row is gone" "" "$out"

# --- forget: drop the rows, never touch a process ------------------------------------------------------------------------------
p7="$(spawn)"; run add --item "$ITEM_FORGOTTEN" --label keepme "$p7" >/dev/null
out="$(run forget --item "$ITEM_FORGOTTEN")"; rc=$?; check "forget" 0 "$rc"
alive_check "forget leaves the process running" "$p7"
out="$(run list --item "$ITEM_FORGOTTEN")"; same "forget removed the rows" "" "$out"
contains "forget leaves other items' rows" "$p2" "$(run list)"

# --- the records live in the common git dir: a linked worktree shares them ------------------------------------------------------
git -C "$repo" worktree add -q --detach "$tmp/wt" HEAD
p8="$(spawn)"
out="$(DIR="$tmp/wt" run add --item "$ITEM_SHARED" --label shared "$p8")"; rc=$?; check "add from a linked worktree" 0 "$rc"
contains "the main folder sees it" "$(printf '%s\t%s\tshared\talive' "$p8" "$ITEM_SHARED")" "$(run list)"
out="$(run stop --item "$ITEM_SHARED" --grace 1)"; contains "stopped from the main folder" "stopped $p8 shared" "$out"
gone_check "shared process" "$p8"
[ -f "$tsv" ] || { echo "  no started.tsv in the common git dir"; fails=$((fails+1)); }

exit "$fails"
