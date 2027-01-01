# shellcheck shell=bash disable=SC2154
# The Docker half of kit/bin/stages/started. Sourced by it, never run. Every docker call runs under docker-run.pl, which ends a
# client that is slow or ignores SIGALRM and SIGTERM, and `started` ends it too when the tool itself gets a signal. Uses die,
# $here and the constants of `started`.
readonly DEFAULT_DOCKER_SECONDS=5
readonly TIMEOUT_STATUS=142
readonly NOT_FOUND_STATUS=127
readonly FRESH_SECONDS=900
readonly SECONDS_PER_MINUTE=60
readonly MIN_VOLUME_MAJOR=23
readonly DOCKER_RUNNER=docker-run.pl
readonly ISO_READER=iso-epoch.pl
readonly COMPOSE_LABEL=com.docker.compose.project
readonly KINDS="container network volume"
DOCKER_SECONDS="${AGENT_KIT_DOCKER_TIMEOUT:-$DEFAULT_DOCKER_SECONDS}"
case "$DOCKER_SECONDS" in '' | *[!0-9]*) DOCKER_SECONDS="$DEFAULT_DOCKER_SECONDS" ;; esac
DOCKER_DOWN=0; DOCKER_WHY="docker does not answer"
DK_OUT=""; DK_ERR=""; DK_RC=0; DK_CHILD=""; DK_FILES=""
VOLUME_CHECKED=0; VOLUME_REASON=""

# dk ARGS...: runs docker for at most DOCKER_SECONDS. Sets DK_OUT (stdout), DK_ERR (first line of stderr) and DK_RC; a call that
# cannot start or runs out of time marks docker as down. The runner is a background job that is waited for, so a signal to this
# tool ends it at once (end_docker, set as the trap of `started`).
dk() {
  local outf errf
  if ! command -v docker >/dev/null 2>&1 || ! command -v perl >/dev/null 2>&1; then
    DK_OUT=""; DK_ERR="docker is not installed"; DK_RC="$NOT_FOUND_STATUS"; DOCKER_DOWN=1; DOCKER_WHY="$DK_ERR"; return 0
  fi
  outf="$(mktemp)" || { DK_OUT=""; DK_ERR="no temporary file"; DK_RC=1; return 0; }
  errf="$(mktemp)" || { rm -f "$outf"; DK_OUT=""; DK_ERR="no temporary file"; DK_RC=1; return 0; }
  DK_FILES="$outf $errf"
  perl "$here/../started/$DOCKER_RUNNER" "$DOCKER_SECONDS" docker "$@" >"$outf" 2>"$errf" &
  DK_CHILD=$!
  wait "$DK_CHILD"; DK_RC=$?
  DK_CHILD=""
  DK_OUT="$(cat "$outf")"; DK_ERR="$(head -n 1 "$errf")"; rm -f "$outf" "$errf"; DK_FILES=""
  if [ "$DK_RC" -eq "$TIMEOUT_STATUS" ]; then DOCKER_DOWN=1; DOCKER_WHY="docker did not answer within $DOCKER_SECONDS seconds"; fi
}
# end_docker: ends the docker call in flight and removes its files; the trap of `started` runs it before the tool exits.
end_docker() {
  if [ -n "$DK_CHILD" ]; then kill -TERM "$DK_CHILD" 2>/dev/null; wait "$DK_CHILD" 2>/dev/null; fi
  # shellcheck disable=SC2086
  [ -z "$DK_FILES" ] || rm -f $DK_FILES
}
for kind in $KINDS; do eval "loaded_$kind=0; ids_$kind="; done   # read through eval in load_ids and has_id
# load_ids KIND: the ids (volumes: names) that exist now, listed once per run. A failed list means docker does not answer.
load_ids() {
  local args
  [ "$DOCKER_DOWN" = 0 ] || return 1
  eval "[ \"\$loaded_$1\" = 1 ]" && return 0
  case "$1" in
    container) args="container ls -a -q --no-trunc" ;;
    network) args="network ls -q --no-trunc" ;;
    volume) args="volume ls -q" ;;
  esac
  # shellcheck disable=SC2086
  dk $args
  if [ "$DK_RC" -ne 0 ]; then
    DOCKER_DOWN=1
    [ "$DK_RC" -eq "$TIMEOUT_STATUS" ] || [ "$DK_RC" -eq "$NOT_FOUND_STATUS" ] || DOCKER_WHY="docker does not answer: $DK_ERR"
    return 1
  fi
  eval "ids_$1=\$DK_OUT; loaded_$1=1"
}
# has_id KIND KEY: is KEY in the listed ids of KIND.
has_id() {
  local list
  eval "list=\$ids_$1"
  case $'\n'"$list"$'\n' in *$'\n'"$2"$'\n'*) return 0 ;; esac
  return 1
}
# docker_state KIND KEY IDENTITY: sets ROW_STATE. Only a listing that docker answered can say gone.
docker_state() {
  load_ids "$1" || { ROW_STATE="$STATE_UNKNOWN"; return 0; }
  if ! has_id "$1" "$2"; then ROW_STATE="$STATE_GONE"; return 0; fi
  ROW_STATE="$STATE_ALIVE"
  [ "$1" = volume ] || return 0
  dk volume inspect --format '{{.CreatedAt}}' "$2"
  if [ "$DK_RC" -ne 0 ]; then ROW_STATE="$STATE_UNKNOWN"; return 0; fi
  [ "$DK_OUT" = "$3" ] || ROW_STATE="$STATE_REUSED"
}
# check_volumes: sets VOLUME_REASON, empty when a volume's CreatedAt can be trusted. Before Docker 23 it changes with the volume's
# data, so an old database volume can look fresh; an unreadable version counts as older.
check_volumes() {
  local major
  [ "$VOLUME_CHECKED" = 0 ] || return 0
  VOLUME_CHECKED=1
  dk version --format '{{.Server.Version}}'
  major="${DK_OUT%%.*}"
  if [ "$DK_RC" -ne 0 ]; then VOLUME_REASON="cannot read the Docker server version (${DK_ERR:-no reason given}), and before Docker $MIN_VOLUME_MAJOR a volume's creation time changes with its data"
  else case "$major" in
    '' | *[!0-9]*) VOLUME_REASON="the Docker server version '$DK_OUT' is unreadable, and before Docker $MIN_VOLUME_MAJOR a volume's creation time changes with its data" ;;
    *) [ "$major" -ge "$MIN_VOLUME_MAJOR" ] || VOLUME_REASON="the Docker server is older than $MIN_VOLUME_MAJOR ($DK_OUT), where a volume's creation time changes with its data" ;;
  esac; fi
}
# iso_epoch TEXT: epoch seconds of a docker time (iso-epoch.pl); exit 1 for a time it cannot read.
iso_epoch() { perl "$here/../started/$ISO_READER" "$1" 2>/dev/null; }
# docker_target KIND KEY: reads an existing object that is no older than FRESH_SECONDS; sets OBJ_TARGET and OBJ_IDENTITY, or
# returns 1 with the reason in OBJ_PROBLEM (it does not exist, docker does not answer, unreadable time, older, a volume on an old server).
docker_target() {
  local id name created epoch age
  case "$2" in -* | '') OBJ_PROBLEM="$1 target '$2' is not a name or an id"; return 1 ;; esac
  if [ "$1" = volume ]; then
    check_volumes
    [ -z "$VOLUME_REASON" ] || { OBJ_PROBLEM="volume $2 is not recorded: $VOLUME_REASON"; return 1; }
  fi
  case "$1" in
    volume) dk volume inspect --format '{{.Name}}|{{.CreatedAt}}' "$2" ;;
    *) dk "$1" inspect --format '{{.Id}}|{{.Name}}|{{.Created}}' "$2" ;;
  esac
  if [ "$DK_RC" -ne 0 ] || [ -z "$DK_OUT" ]; then OBJ_PROBLEM="cannot read $1 $2, it does not exist or docker does not answer: ${DK_ERR:-no reason given}"; return 1; fi
  if [ "$1" = volume ]; then IFS='|' read -r name created <<<"$DK_OUT"; id="$name"
  else IFS='|' read -r id name created <<<"$DK_OUT"; name="${name#/}"; fi
  epoch="$(iso_epoch "$created")" || { OBJ_PROBLEM="cannot read the creation time of $1 $2 ('$created')"; return 1; }
  age=$(( $(date +%s) - epoch ))
  if [ "$age" -gt "$FRESH_SECONDS" ]; then
    OBJ_PROBLEM="$1 $name was created $((age / SECONDS_PER_MINUTE)) minutes ago, so it looks like something that was there before; not recorded"
    return 1
  fi
  OBJ_TARGET="$1:$id"; OBJ_IDENTITY="$created"
  [ "$1" = volume ] || OBJ_IDENTITY="$name"
}
# docker_remove KIND KEY: removes one recorded object by its id or name; DK_RC and DK_ERR tell the outcome.
docker_remove() {
  case "$1" in
    container) dk container rm -f -v "$2" ;;
    network) dk network rm "$2" ;;
    volume) dk volume rm "$2" ;;
  esac
}
add_docker_target() { # KIND KEY
  docker_target "$1" "$2" || die "$OBJ_PROBLEM"
  append_row "$OBJ_TARGET" "$OBJ_IDENTITY"
}
# add_compose PROJECT: one row for each fresh container, network and volume of the project; old ones are named on stderr.
add_compose() {
  local kind key listed recorded=0 seen=0
  [ -n "$1" ] || die "compose: needs a project name"
  case "$1" in -*) die "compose: '$1' is not a project name" ;; esac
  for kind in $KINDS; do
    case "$kind" in
      container) dk container ls -a -q --no-trunc --filter "label=$COMPOSE_LABEL=$1" ;;
      network) dk network ls -q --no-trunc --filter "label=$COMPOSE_LABEL=$1" ;;
      volume) dk volume ls -q --filter "label=$COMPOSE_LABEL=$1" ;;
    esac
    [ "$DK_RC" -eq 0 ] || die "cannot list the ${kind}s of compose project $1: ${DK_ERR:-docker does not answer}"
    listed="$DK_OUT"
    while IFS= read -r key; do
      [ -n "$key" ] || continue
      seen=$((seen + 1))
      if docker_target "$kind" "$key"; then append_row "$OBJ_TARGET" "$OBJ_IDENTITY"; recorded=$((recorded + 1))
      else echo "started: compose $1: skipped $kind $key: $OBJ_PROBLEM" >&2; fi
    done <<<"$listed"
  done
  [ "$seen" -gt 0 ] || die "compose project $1 has no container, network or volume"
  [ "$recorded" -gt 0 ] || die "compose project $1: nothing was fresh, so nothing is recorded"
}
# stop_docker_rows KIND: removes the owner's rows of one kind (ROWS) that are still there, one line each. A row leaves the file
# once it is stopped, gone or reused; one docker would not answer for or refused (a volume on an old server too) stays.
stop_docker_rows() {
  local row t id lb key why
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    IFS="$FIELD_SEP" read -r _ t id lb _ <<<"$row"
    [ "$(kind_of "$t")" = "$1" ] || continue
    why=""
    key="${t#*:}"
    if [ "$1" = volume ]; then
      check_volumes
      if [ -n "$VOLUME_REASON" ]; then echo "kept $(display "$t") $lb: $VOLUME_REASON"; continue; fi
    fi
    docker_state "$1" "$key" "$id"
    if [ "$ROW_STATE" = "$STATE_ALIVE" ]; then
      docker_remove "$1" "$key"
      if [ "$DK_RC" -eq 0 ]; then echo "stopped $(display "$t") $lb"; remove_row "$row"; continue; fi
      why="${DK_ERR:-docker refused}"
      eval "loaded_$1=0"
      docker_state "$1" "$key" "$id"
      if [ "$ROW_STATE" = "$STATE_ALIVE" ]; then echo "kept $(display "$t") $lb: $why"; continue; fi
    fi
    case "$ROW_STATE" in
      "$STATE_GONE") echo "gone $(display "$t") $lb"; remove_row "$row" ;;
      "$STATE_REUSED") echo "reused $(display "$t") $lb: created at another time than recorded, left alone"; remove_row "$row" ;;
      *) echo "kept $(display "$t") $lb: ${why:-$DOCKER_WHY}" ;;
    esac
  done <<<"$ROWS"
}
