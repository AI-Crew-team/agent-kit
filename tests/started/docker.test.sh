#!/usr/bin/env bash
# kit/bin/stages/started with Docker targets: container:, network:, volume: and compose:. docker is the stand-in in
# tests/started/docker-bin (objects are files, every call is logged); the real docker is never reached. The processes are
# `sleep 4242`, started here and stopped here by PID.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
source "$src/tests/started/docker-stand.sh"
readonly FRESH_AGE=60
readonly YOUNG_AGE=$((14 * 60))     # inside the 15 minutes
readonly OLD_AGE=$((16 * 60))       # outside them
readonly VERY_OLD_AGE=$((3 * SECONDS_PER_HOUR))
readonly BOUND_SECONDS=25           # a hung daemon must not hold the tool longer than this
readonly COMPOSE_LABEL=com.docker.compose.project
readonly PROJECT=shop
readonly OTHER_PROJECT=blog
readonly GRACE=1
readonly SHORT_ID=12 ROWS_COMPOSE=4 ROWS_ALL=4 ROWS_TWO=2 ITEM_DOCKER=31 FRESH_SHIFT=30
stand_init "$tmp/stand"
trap 'rm -rf "$tmp/stand"; cleanup' EXIT
short() { printf '%s' "${1:0:$SHORT_ID}"; }
secs() { local t; t="$(date +%s)"; "$@" >/dev/null 2>&1; echo $(( $(date +%s) - t )); }
calls_with() { stand_calls | grep -c -- "$1" | tr -d ' '; }
# gone_or_there KIND KEY WANT(there|gone) LABEL
exists() {
  local has=gone; stand_has "$1" "$2" && has=there
  same "$4" "$3" "$has"
}

# --- add: the identity is stored ---------------------------------------------------------------------------------------------
cid="$(stand_make container web "$FRESH_AGE")"
out="$(run add --session --label web-c "container:web")"; rc=$?; check "add a container by name" 0 "$rc"
check "one row" 1 "$(rows_in "$state_file")"
grep -q "$cid" "$state_file" || { echo "  the row does not hold the container's full id"; fails=$((fails+1)); }
out="$(run list --session)"
line="$(awk -F'\t' '$3 == "web-c" { print $1 "\t" $4 }' <<<"$out")"
case "$line" in "container:$(short "$cid")"*"	alive") ;; *) echo "  list: want container:ID and alive for web-c, got [$line]"; fails=$((fails+1)) ;; esac
nid="$(stand_make network net1 "$FRESH_AGE")"
out="$(run add --session --label net-c "network:net1")"; rc=$?; check "add a network by name" 0 "$rc"
grep -q "$nid" "$state_file" || { echo "  the row does not hold the network's full id"; fails=$((fails+1)); }
stand_make volume data1 "$FRESH_AGE" >/dev/null
vcreated="$(sed -n 's/^created=//p' "$tmp/stand/volumes/data1")"
out="$(run add --session --label vol-c "volume:data1")"; rc=$?; check "add a volume" 0 "$rc"
grep -q "data1" "$state_file" && grep -q "$vcreated" "$state_file" || { echo "  the row lacks the volume's name or its CreatedAt"; fails=$((fails+1)); }
out="$(run list --session)"
same "list: the volume row" "$(printf 'volume:data1\tvol-c\talive')" "$(awk -F'\t' '$3 == "vol-c" { print $1 "\t" $3 "\t" $4 }' <<<"$out")"
case "$(awk -F'\t' '$3 == "net-c" { print $1 }' <<<"$out")" in "network:$(short "$nid")"*) ;; *) echo "  list: the network row does not start with network:ID"; fails=$((fails+1)) ;; esac
# by id
cid2="$(stand_make container by-id "$FRESH_AGE")"
out="$(run add --session --label by-id-c "container:$(short "$cid2")")"; rc=$?; check "add a container by its short id" 0 "$rc"
grep -q "$cid2" "$state_file" || { echo "  a short id is stored in full"; fails=$((fails+1)); }
check "four rows now" "$ROWS_ALL" "$(rows_in "$state_file")"
# item rows take Docker targets too
out="$(DIR="$repo" run add --item "$ITEM_DOCKER" --label item-c "container:web")"; rc=$?; check "add a container to an item" 0 "$rc"
grep -q "$cid" "$repo/.git/agent-kit/started.tsv" || { echo "  the item row does not hold the id"; fails=$((fails+1)); }
DIR="$repo" run forget --item "$ITEM_DOCKER" >/dev/null

# --- add refuses what was there before ---------------------------------------------------------------------------------------------
before="$(rows_in "$state_file")"
stand_make container young "$YOUNG_AGE" >/dev/null
check "a container created 14 minutes ago is fresh" 0 "$(rcof add --session container:young)"
stand_make container old "$OLD_AGE" >/dev/null
out="$(run add --session --label old-c container:old)"; rc=$?
check "a container created 16 minutes ago is refused" "$EXIT_USAGE" "$rc"
lacks "...not as an unknown argument" "unknown argument" "$out"
contains "the line says it was there before" "before" "$out"
check "...as one line" 1 "$(printf '%s\n' "$out" | grep -c .)"
check "nothing recorded for it" $((before + 1)) "$(rows_in "$state_file")"
stand_make network oldnet "$VERY_OLD_AGE" >/dev/null
usage "an old network is refused" add --session network:oldnet
stand_make volume dbdata "$VERY_OLD_AGE" >/dev/null
usage "an old volume is refused" add --session volume:dbdata
check "still nothing for the old ones" $((before + 1)) "$(rows_in "$state_file")"
usage "an object that does not exist" add --session container:no-such
usage "a network that does not exist" add --session network:no-such
usage "a volume that does not exist" add --session volume:no-such
usage "an empty target" add --session container:
usage "an unknown kind" add --session image:web
check "no row for the refusals" $((before + 1)) "$(rows_in "$state_file")"
# no docker on PATH at all
nodocker="$tmp/nodocker-bin"; mkdir -p "$nodocker"
for t in bash sh env git sed awk grep ps date mktemp mv rm mkdir cat tr cut head tail sort uniq wc sleep kill dirname basename seq perl jq id readlink touch cp ls printf expr test tee xargs python3; do
  b="$(command -v "$t" 2>/dev/null)"; [ -n "$b" ] && [ -x "$b" ] && ln -sf "$b" "$nodocker/$t"
done
out="$( ( export PATH="$nodocker"; cd "$nogit" && "$st" add --session container:web 2>&1 ) )"; rc=$?
check "no docker command: exit 2" "$EXIT_USAGE" "$rc"
lacks "no docker: not an unknown argument" "unknown argument" "$out"
check "no docker command: nothing recorded" $((before + 1)) "$(rows_in "$state_file")"
# the daemon does not answer
out="$(DOCKER_STAND_MODE=down run add --session container:web)"; rc=$?
check "daemon down: add exits 2" "$EXIT_USAGE" "$rc"
lacks "down: not an unknown argument" "unknown argument" "$out"
check "daemon down: nothing recorded" $((before + 1)) "$(rows_in "$state_file")"
t="$(secs env DOCKER_STAND_MODE=hang "$st" add --session container:web)"
[ "$t" -le "$BOUND_SECONDS" ] || { echo "  add with a hung daemon took ${t}s (bound $BOUND_SECONDS)"; fails=$((fails+1)); }
out="$( ( export DOCKER_STAND_MODE=hang; cd "$nogit" && "$st" add --session container:web 2>&1 ) )"; rc=$?
check "daemon hung: add exits 2" "$EXIT_USAGE" "$rc"; lacks "hung: not an unknown argument" "unknown argument" "$out"
check "daemon hung: nothing recorded" $((before + 1)) "$(rows_in "$state_file")"

# --- compose: every fresh object of the project --------------------------------------------------------------------------------------
rm -f "$state_file"
c1="$(stand_make container shop-web-1 "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT")"
c2="$(stand_make container shop-db-1 "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT")"
cold="$(stand_make container shop-old-1 "$VERY_OLD_AGE" "$COMPOSE_LABEL=$PROJECT")"
n1="$(stand_make network shop_default "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT")"
v1="shop_cache"; stand_make volume "$v1" "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT" >/dev/null
vold="shop_pgdata"; stand_make volume "$vold" "$VERY_OLD_AGE" "$COMPOSE_LABEL=$PROJECT" >/dev/null
cother="$(stand_make container blog-web-1 "$FRESH_AGE" "$COMPOSE_LABEL=$OTHER_PROJECT")"
cplain="$(stand_make container plain "$FRESH_AGE")"
out="$(run add --session --label stack "compose:$PROJECT")"; rc=$?
check "compose: some objects are fresh, exit 0" 0 "$rc"
check "compose: one row per fresh object (2 containers, 1 network, 1 volume)" "$ROWS_COMPOSE" "$(rows_in "$state_file")"
for want in "$c1" "$c2" "$n1" "$v1"; do grep -q "$want" "$state_file" || { echo "  compose: no row for $want"; fails=$((fails+1)); }; done
for unwant in "$cold" "$vold" "$cother" "$cplain"; do ! grep -q "$unwant" "$state_file" || { echo "  compose: a row for $unwant, which is old or not of the project"; fails=$((fails+1)); }; done
contains "compose: a skipped old container is named on stderr" "before" "$out"
contains "compose: the old volume is named" "$vold" "$out"
[ "$(awk -F'\t' '$3 == "stack"' <<<"$(run list --session)" | grep -c .)" = "$ROWS_COMPOSE" ] || { echo "  compose: the rows do not all carry the label"; fails=$((fails+1)); }
stand_make container blog-old "$VERY_OLD_AGE" "$COMPOSE_LABEL=$OTHER_PROJECT" >/dev/null
stand_drop container "$cother"
stand_drop container "$cother"; usage "compose: only old objects exits 2" add --session "compose:$OTHER_PROJECT"; cother="$(stand_make container blog-web-3 "$FRESH_AGE" "$COMPOSE_LABEL=$OTHER_PROJECT")"
usage "compose: a project with nothing" add --session "compose:nothing-here"
check "compose: nothing added by the refusals" "$ROWS_COMPOSE" "$(rows_in "$state_file")"

# --- stop: processes first, then containers, networks, volumes -----------------------------------------------------------------------------
pp="$(spawn)"; run add --session --label proc "$pp" >/dev/null
: >"$tmp/stand/calls.log"
out="$(run stop --session --grace "$GRACE")"; rc=$?; check "stop --session with docker rows" 0 "$rc"
contains "stop: the process" "stopped $pp proc" "$out"
for id in "$c1" "$c2"; do
  grep -Eq "^stopped container:$(short "$id")[0-9a-f]* stack" <<<"$out" || { echo "  stop: no 'stopped container:ID stack' for $id"; fails=$((fails+1)); }
  exists container "$id" gone "stop removed the container $id"
done
grep -Eq "^stopped network:$(short "$n1")[0-9a-f]* stack" <<<"$out" || { echo "  stop: no 'stopped network:ID stack'"; fails=$((fails+1)); }
exists network "$n1" gone "stop removed the network"
contains "stop: the volume" "stopped volume:$v1 stack" "$out"
exists volume "$v1" gone "stop removed the volume"
exists container "$cold" there "an old container of the project is untouched"
exists volume "$vold" there "an old volume of the project is untouched"
exists container "$cother" there "another project's container is untouched"
exists container "$cplain" there "an unlabelled container is untouched"
exists container "$cid" there "a container recorded by another run is untouched"
first_line() { printf '%s\n' "$out" | grep -n -E "$1" | head -n 1 | cut -d: -f1; }
lp="$(first_line "^stopped $pp ")"; lc="$(first_line '^stopped container:')"; ln="$(first_line '^stopped network:')"; lv="$(first_line '^stopped volume:')"
[ "${lp:-0}" -gt 0 ] && [ "$lp" -lt "${lc:-0}" ] && [ "$lc" -lt "${ln:-0}" ] && [ "$ln" -lt "${lv:-0}" ] || { echo "  stop: order is not process, container, network, volume (lines $lp $lc $ln $lv)"; fails=$((fails+1)); }
check "stop: the session's rows are gone" 0 "$(run list --session | grep -c .)"
rmcalls="$(stand_calls | grep -E '(^| )rm( |$)')"
check "stop: removals are by id or name, never a filter" 0 "$(grep -c -- '--filter' <<<"$rmcalls")"
check "stop: no prune" 0 "$(calls_with prune)"
check "stop: no compose" 0 "$(calls_with compose)"
[ "$(stand_calls | grep -n -E '^(container )?rm ' | head -n 1 | cut -d: -f1)" -lt "$(stand_calls | grep -n -E '^network rm ' | head -n 1 | cut -d: -f1)" ] || { echo "  stop: a network was removed before the containers"; fails=$((fails+1)); }
[ "$(stand_calls | grep -n -E '^network rm ' | head -n 1 | cut -d: -f1)" -lt "$(stand_calls | grep -n -E '^volume rm ' | head -n 1 | cut -d: -f1)" ] || { echo "  stop: a volume was removed before the networks"; fails=$((fails+1)); }
check "stop: the volume is not forced" 0 "$(stand_calls | grep -E '^volume rm' | grep -c -- ' -f')"
check "stop: nothing the stand-in does not know" 0 "$(stand_unsupported | grep -c .)"

# --- a recorded id only: a container recreated under the same name is not ours; a recreated volume is reused -----------------------------------
rm -f "$state_file"
r1="$(stand_make container reborn "$FRESH_AGE")"
run add --session --label reborn-c container:reborn >/dev/null
stand_drop container "$r1"; r2="$(stand_make container reborn "$FRESH_AGE")"
out="$(run list --session)"
case "$(awk -F'\t' '$3 == "reborn-c" { print $4 }' <<<"$out")" in gone) ;; *) echo "  list: a container recreated under the same name should read gone"; fails=$((fails+1)) ;; esac
out="$(run stop --session)"; rc=$?; check "stop of a recreated container" 0 "$rc"
grep -Eq "^gone container:" <<<"$out" || { echo "  stop: want a 'gone container:' line, got [$out]"; fails=$((fails+1)); }
exists container "$r2" there "the new container with the same name is left alone"
check "its row is gone" 0 "$(rows_in "$state_file")"
stand_make volume reborn-vol "$FRESH_AGE" >/dev/null
run add --session --label reborn-v volume:reborn-vol >/dev/null
stand_drop volume reborn-vol; stand_make volume reborn-vol "$((FRESH_AGE - FRESH_SHIFT))" >/dev/null
out="$(run list --session)"
case "$(awk -F'\t' '$3 == "reborn-v" { print $4 }' <<<"$out")" in reused) ;; *) echo "  list: a recreated volume should read reused"; fails=$((fails+1)) ;; esac
out="$(run stop --session)"; rc=$?; check "stop of a recreated volume" 0 "$rc"
grep -Eq "^reused volume:reborn-vol reborn-v" <<<"$out" || { echo "  stop: want 'reused volume:reborn-vol reborn-v', got [$out]"; fails=$((fails+1)); }
exists volume reborn-vol there "the volume of that name with another CreatedAt is left alone"
# gone by hand
g1="$(stand_make container vanish "$FRESH_AGE")"; run add --session --label vanish-c container:vanish >/dev/null
stand_drop container "$g1"
out="$(run stop --session)"; grep -Eq "^gone container:.* vanish-c" <<<"$out" || { echo "  stop: want gone for a container removed by hand, got [$out]"; fails=$((fails+1)); }

# --- other sessions' objects ------------------------------------------------------------------------------------------------------------------
rm -f "$state_file"
ca="$(stand_make container mine "$FRESH_AGE")"; cb="$(stand_make container theirs "$FRESH_AGE")"
run add --session --label mine container:mine >/dev/null
as "$SESSION_B" run add --session --label theirs container:theirs >/dev/null
run stop --session >/dev/null
exists container "$ca" gone "session A's container"; exists container "$cb" there "session B's container"
out="$(as "$SESSION_B" run list --session)"; contains "session B keeps its row" theirs "$out"
as "$SESSION_B" run stop --session >/dev/null; exists container "$cb" gone "session B's container after its own stop"

# --- docker refuses (in use): kept, row stays, later stop takes it ---------------------------------------------------------------------------------
rm -f "$state_file"
k1="$(stand_make container busy-c "$FRESH_AGE")"; run add --session --label busy-label container:busy-c >/dev/null
stand_make volume busy-v "$FRESH_AGE" >/dev/null; run add --session --label busy-vol volume:busy-v >/dev/null
out="$(DOCKER_STAND_MODE=busy run stop --session)"; rc=$?; check "stop while docker refuses: exit 0" 0 "$rc"
grep -Eq "^kept container:[0-9a-f]+ busy-label: .*in use" <<<"$out" || { echo "  stop: want 'kept container:ID busy-label: ...in use', got [$out]"; fails=$((fails+1)); }
grep -Eq "^kept volume:busy-v busy-vol: " <<<"$out" || { echo "  stop: want 'kept volume:busy-v busy-vol: REASON', got [$out]"; fails=$((fails+1)); }
check "the rows stay" "$ROWS_TWO" "$(rows_in "$state_file")"
exists container "$k1" there "the container is still there"
out="$(run stop --session)"
grep -Eq "^stopped container:.* busy-label" <<<"$out" || { echo "  a later stop did not take the container: [$out]"; fails=$((fails+1)); }
exists container "$k1" gone "the container, after the later stop"; exists volume busy-v gone "the volume, after the later stop"
check "the rows are gone after" 0 "$(rows_in "$state_file")"

# --- docker down: unknown in list; kept in stop; the rows stay --------------------------------------------------------------------------------------
k2="$(stand_make container down-c "$FRESH_AGE")"; run add --session --label down-label container:down-c >/dev/null
pd="$(spawn)"; run add --session --label down-proc "$pd" >/dev/null
out="$(DOCKER_STAND_MODE=down run list --session)"; rc=$?; check "list while docker is down" 0 "$rc"
case "$(awk -F'\t' '$3 == "down-label" { print $4 }' <<<"$out")" in unknown) ;; *) echo "  list: a container row while docker is down should read unknown, got [$out]"; fails=$((fails+1)) ;; esac
case "$(awk -F'\t' '$3 == "down-proc" { print $4 }' <<<"$out")" in alive) ;; *) echo "  list: a process row does not depend on docker"; fails=$((fails+1)) ;; esac
out="$(DOCKER_STAND_MODE=down run stop --session --grace "$GRACE")"; rc=$?; check "stop while docker is down: exit 0" 0 "$rc"
grep -Eq "^kept container:[0-9a-f]+ down-label: ." <<<"$out" || { echo "  stop: want a kept line with a reason, got [$out]"; fails=$((fails+1)); }
contains "the process is still stopped" "stopped $pd down-proc" "$out"
check "the container row stays" 1 "$(rows_in "$state_file")"
exists container "$k2" there "the container is untouched"

# --- docker hangs: bounded, the row stays -------------------------------------------------------------------------------------------------------------
t="$(secs env DOCKER_STAND_MODE=hang bash -c "cd '$nogit' && '$st' stop --session")"
[ "$t" -le "$BOUND_SECONDS" ] || { echo "  stop with a hung daemon took ${t}s (bound $BOUND_SECONDS)"; fails=$((fails+1)); }
out="$( ( export DOCKER_STAND_MODE=hang; cd "$nogit" && "$st" stop --session 2>&1 ) )"
grep -Eq "^kept container:" <<<"$out" || { echo "  hung stop: want a kept line, got [$out]"; fails=$((fails+1)); }
check "hung: the row stays" 1 "$(rows_in "$state_file")"
t="$(secs env DOCKER_STAND_MODE=hang bash -c "cd '$nogit' && '$st' list --session")"
[ "$t" -le "$BOUND_SECONDS" ] || { echo "  list with a hung daemon took ${t}s (bound $BOUND_SECONDS)"; fails=$((fails+1)); }
out="$( ( export DOCKER_STAND_MODE=hang; cd "$nogit" && "$st" list --session 2>&1 ) )"
case "$(awk -F'\t' '$3 == "down-label" { print $4 }' <<<"$out")" in unknown) ;; *) echo "  hung list: want unknown, got [$out]"; fails=$((fails+1)) ;; esac
out="$(run stop --session)"; grep -Eq "^stopped container:.* down-label" <<<"$out" || { echo "  the row did not survive for a later stop: [$out]"; fails=$((fails+1)); }
exists container "$k2" gone "the container, once docker answers"

# --- no Docker row: docker is not started ----------------------------------------------------------------------------------------------------------------
: >"$tmp/stand/calls.log"
pn="$(spawn)"; run add --session --label plain "$pn" >/dev/null; run list --session >/dev/null; run stop --session --grace "$GRACE" >/dev/null
check "no docker call for a session with process rows only" 0 "$(stand_call_count)"

# --- never touch what was not recorded, over the whole suite -----------------------------------------------------------------------------------------------
check "no prune in any call" 0 "$(calls_with prune)"
check "no compose in any call" 0 "$(calls_with compose)"
check "no call the stand-in does not know" 0 "$(stand_unsupported | grep -c .)"

exit "$fails"
