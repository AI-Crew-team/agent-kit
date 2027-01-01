# shellcheck shell=bash disable=SC2034,SC2154
# Helpers for suites that use tests/started/docker-bin/docker (the docker stand-in). Source after the suite's lib.
# stand_init DIR puts the stand-in first on PATH and points it at DIR. Objects are made with a creation time AGE seconds ago.
readonly STAND_FRACTION=.123456789Z
readonly STAND_ID_HEX=64 STAND_SHA_BITS=256 STAND_ARGS_FIXED=3
stand_init() {
  export DOCKER_STAND_DIR="$1"; unset DOCKER_STAND_MODE
  mkdir -p "$1/containers" "$1/networks" "$1/volumes"; : >"$1/calls.log"
  export PATH="$src/tests/started/docker-bin:$PATH"
  [ "$(command -v docker)" = "$src/tests/started/docker-bin/docker" ] || { echo "  the docker stand-in is not first on PATH"; exit 1; }
}
stand_iso() {   # stand_iso AGE [fraction]
  local at=$(( $(date +%s) - $1 )) t
  t="$(date -u -r "$at" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -d "@$at" +%Y-%m-%dT%H:%M:%S)"
  if [ -n "${2:-}" ]; then printf '%s%s' "$t" "$STAND_FRACTION"; else printf '%sZ' "$t"; fi
}
stand_id() { printf '%s-%s-%s' "$1" "$RANDOM" "$(date +%s%N 2>/dev/null)" | { shasum -a "$STAND_SHA_BITS" 2>/dev/null || sha256sum; } | cut -c1-"$STAND_ID_HEX"; }
# stand_make KIND NAME AGE [LABEL...]: prints the id (a volume: its name).
stand_make() {
  local kind="$1" name="$2" age="$3" key f l; shift "$STAND_ARGS_FIXED"
  case "$kind" in
    container) key="$(stand_id "$name")"; f="$DOCKER_STAND_DIR/containers/$key" ;;
    network) key="$(stand_id "$name")"; f="$DOCKER_STAND_DIR/networks/$key" ;;
    volume) key="$name"; f="$DOCKER_STAND_DIR/volumes/$name" ;;
  esac
  { echo "name=$name"
    if [ "$kind" = volume ]; then echo "created=$(stand_iso "$age")"; else echo "created=$(stand_iso "$age" fraction)"; fi
    for l in "$@"; do echo "label=$l"; done; } >"$f"
  echo "$key"
}
stand_has() { case "$1" in volume) [ -f "$DOCKER_STAND_DIR/volumes/$2" ] ;; *) [ -f "$DOCKER_STAND_DIR/${1}s/$2" ] ;; esac; }   # stand_has KIND ID-OR-NAME
stand_drop() { case "$1" in volume) rm -f "$DOCKER_STAND_DIR/volumes/$2" ;; *) rm -f "$DOCKER_STAND_DIR/${1}s/$2" ;; esac; }
stand_calls() { cat "$DOCKER_STAND_DIR/calls.log" 2>/dev/null; }
stand_call_count() { stand_calls | wc -l | tr -d ' '; }
stand_unsupported() { cat "$DOCKER_STAND_DIR/unsupported.log" 2>/dev/null; }
# The stubborn mode (a docker that ignores SIGALRM and SIGTERM): its PIDs are lines of stubborn.pids. A PID counts only while its
# command is the stand-in's `sleep` of STAND_STUBBORN_SECONDS, so a reused PID is never touched.
readonly STAND_STUBBORN_SECONDS=4244
stand_stubborn_alive() {   # the stubborn PIDs that still run
  local p
  for p in $(cat "$DOCKER_STAND_DIR/stubborn.pids" 2>/dev/null); do
    ps -o command= -p "$p" 2>/dev/null | grep -q "sleep $STAND_STUBBORN_SECONDS" && echo "$p"
  done
  return 0
}
stand_stubborn_count() { cat "$DOCKER_STAND_DIR/stubborn.pids" 2>/dev/null | grep -c . | tr -d ' '; }
stand_reap() {   # the suite's own cleanup: ends what the stubborn mode started, by PID
  local p
  for p in $(stand_stubborn_alive); do kill -KILL "$p" 2>/dev/null; done
  return 0
}
