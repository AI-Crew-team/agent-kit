#!/usr/bin/env bash
# kit/bin/stages/started and volumes on Docker servers older than 23: there a volume's CreatedAt changes with its data, so an old
# database volume can look fresh. `add volume:` is refused (exit 2) and `compose:` skips volumes (a line on stderr) when the server's
# version is older than 23 or cannot be read (`docker version --format '{{.Server.Version}}'`); containers and networks are not
# affected; `stop` leaves a volume alone (`kept`, the row stays) in that case. docker is the stand-in in tests/started/docker-bin,
# whose version is DOCKER_STAND_VERSION (default 29.10.1); the real docker is never reached.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
source "$src/tests/started/docker-stand.sh"
readonly FRESH_AGE=60
readonly V_OLD=20.10.24 V_EDGE=23.0.0 V_NEW=29.10.1 V_UNREADABLE=unreadable V_GARBAGE=garbage
readonly COMPOSE_LABEL=com.docker.compose.project
readonly PROJECT=shop
readonly MIN_MAJOR=23 ROWS_TWO=2 ROWS_THREE=3
stand_init "$tmp/stand"

# --- add volume: ---------------------------------------------------------------------------------------------------------------------------------
n=0
for v in "$V_OLD" "$V_UNREADABLE" "$V_GARBAGE"; do
  n=$((n+1)); stand_make volume "v-refused-$n" "$FRESH_AGE" >/dev/null
  out="$(DOCKER_STAND_VERSION="$v" run add --session --label vol "volume:v-refused-$n")"; rc=$?
  check "add volume: with a server version of $v is refused" "$EXIT_USAGE" "$rc"
  lacks "...not as an unknown argument ($v)" "unknown argument" "$out"
  check "...nothing recorded ($v)" 0 "$(rows_in "$state_file")"
done
for v in "$V_EDGE" "$V_NEW"; do
  n=$((n+1)); stand_make volume "v-ok-$n" "$FRESH_AGE" >/dev/null
  out="$(DOCKER_STAND_VERSION="$v" run add --session --label vol "volume:v-ok-$n")"; rc=$?
  check "add volume: with a server version of $v works" 0 "$rc"
done
check "the two volumes are recorded" "$ROWS_TWO" "$(rows_in "$state_file")"
# the version is asked with the call the brief names
stand_calls | grep -q "^version .*Server.Version" || { echo "  the tool did not ask docker version --format '{{.Server.Version}}'"; fails=$((fails+1)); }
check "the stand-in knows every call" 0 "$(stand_unsupported | grep -c .)"

# --- containers and networks are not affected ------------------------------------------------------------------------------------------------------
rm -f "$state_file"
stand_make container old-server-c "$FRESH_AGE" >/dev/null; stand_make network old-server-n "$FRESH_AGE" >/dev/null
for v in "$V_OLD" "$V_UNREADABLE"; do
  out="$(DOCKER_STAND_VERSION="$v" run add --session --label c container:old-server-c)"; rc=$?; check "add container: with $v" 0 "$rc"
  out="$(DOCKER_STAND_VERSION="$v" run add --session --label n network:old-server-n)"; rc=$?; check "add network: with $v" 0 "$rc"
done
rm -f "$state_file"

# --- compose: -------------------------------------------------------------------------------------------------------------------------------------------
mk_project() {
  c="$(stand_make container shop-web-1 "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT")"
  n1="$(stand_make network shop_default "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT")"
  stand_make volume shop_cache "$FRESH_AGE" "$COMPOSE_LABEL=$PROJECT" >/dev/null
}
mk_project
for v in "$V_OLD" "$V_UNREADABLE"; do
  rm -f "$state_file"
  out="$(DOCKER_STAND_VERSION="$v" run add --session --label stack "compose:$PROJECT")"; rc=$?
  check "compose: with a server version of $v still works, without the volume" 0 "$rc"
  check "...two rows, container and network ($v)" "$ROWS_TWO" "$(rows_in "$state_file")"
  ! grep -q shop_cache "$state_file" || { echo "  compose ($v): the volume was recorded"; fails=$((fails+1)); }
  contains "...a line names the skipped volume ($v)" "shop_cache" "$out"
  grep -Eqi "docker|version|$MIN_MAJOR" <<<"$out" || { echo "  compose ($v): the line does not say why [$out]"; fails=$((fails+1)); }
done
rm -f "$state_file"
out="$(DOCKER_STAND_VERSION="$V_EDGE" run add --session --label stack "compose:$PROJECT")"; rc=$?
check "compose: with 23.0.0" 0 "$rc"; check "...records the volume too" "$ROWS_THREE" "$(rows_in "$state_file")"
rm -f "$state_file"
stand_drop container "$c"; stand_drop network "$n1"
out="$(DOCKER_STAND_VERSION="$V_OLD" run add --session "compose:$PROJECT")"; rc=$?
check "compose: a project with only a volume, on an old server, records nothing: exit 2" "$EXIT_USAGE" "$rc"
check "...no row" 0 "$(rows_in "$state_file")"

# --- stop leaves a volume alone on an old server or an unreadable one ----------------------------------------------------------------------------
for v in "$V_OLD" "$V_UNREADABLE" "$V_GARBAGE"; do
  rm -f "$state_file"; stand_drop volume shop_cache
  stand_make volume stop-vol "$FRESH_AGE" >/dev/null; stand_make container stop-c "$FRESH_AGE" >/dev/null
  : >"$DOCKER_STAND_DIR/calls.log"
  run add --session --label sv volume:stop-vol >/dev/null; run add --session --label sc container:stop-c >/dev/null
  check "setup ($v): two rows" "$ROWS_TWO" "$(rows_in "$state_file")"
  out="$(DOCKER_STAND_VERSION="$v" run stop --session)"; rc=$?
  check "stop with a server version of $v: exit 0" 0 "$rc"
  grep -Eq "^kept volume:stop-vol sv: ." <<<"$out" || { echo "  stop ($v): want 'kept volume:stop-vol sv: REASON', got [$out]"; fails=$((fails+1)); }
  contains "stop ($v): the container is still removed" "stopped container:" "$out"
  stand_has volume stop-vol || { echo "  stop ($v): the volume was removed"; fails=$((fails+1)); }
  check "stop ($v): the volume's row stays" 1 "$(rows_in "$state_file")"
  [ -z "$(stand_calls | grep -E '^volume rm')" ] || { echo "  stop ($v): docker was asked to remove a volume"; fails=$((fails+1)); }
  out="$(DOCKER_STAND_VERSION="$V_NEW" run stop --session)"
  contains "a later stop on a server of $V_NEW takes it" "stopped volume:stop-vol sv" "$out"
  stand_has volume stop-vol && { echo "  later stop ($v): the volume is still there"; fails=$((fails+1)); }
done
check "no call the stand-in does not know" 0 "$(stand_unsupported | grep -c .)"

exit "$fails"
