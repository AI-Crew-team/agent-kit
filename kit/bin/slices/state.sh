# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034  # its variables are set and read by slice-run and the other two files
# The files and the order of slices/slice-run: its configuration, lock, records, output and main loop. Source it.

# Every key a record may hold. A record is read back into R_<key>, and no other key of a file is evaluated.
readonly REC_FIELDS="slice state mode runner attempt attempt_id branch from started thread pid pid_start head before merge check
  question reason fixes run kind started_epoch last_epoch tip interrupt failed follow t3_thread claude_session codex_thread accepted check_of check_run checked base answers released"
readonly QUESTION_MAX=400

# --- the lock and the configuration -------------------------------------------------------------------------------------------
take_lock() {
  local dir="$STATE/$LOCK_DIR" pid="" start=""
  mkdir -p "$STATE" || die "cannot write $STATE"
  if ! mkdir "$dir" 2>/dev/null; then
    [ -s "$dir/$LOCK_PID_FILE" ] || sleep "$LOCK_SETTLE"   # the holder may not have written its PID yet
    [ ! -s "$dir/$LOCK_PID_FILE" ] || { IFS= read -r pid; IFS= read -r start; } <"$dir/$LOCK_PID_FILE"
    if [ -n "$pid" ] && [ -n "$start" ] && [ "$(proc_start "$pid")" = "$start" ]; then die_usage "#$n is already running (pid $pid)"; fi
    rm -rf "${STATE:?}/${LOCK_DIR:?}"; mkdir "$dir" 2>/dev/null || die_usage "#$n is already running (the lock $dir is held)"
  fi
  lock="$dir"
  printf '%s\n%s\n' "$$" "$(proc_start "$$")" >"$dir/$LOCK_PID_FILE"
}

# write_file PATH TEXT: whole or not at all.
write_file() {
  local t
  t="$(mktemp "$1.XXXXXX")" && printf '%s\n' "$2" >"$t" && mv -f "$t" "$1"
}

# keep STORED GIVEN NAME: the stored value, or the given one while nothing is stored; a different one is refused.
keep() {
  [ -z "$2" ] || [ -z "$1" ] || [ "$1" = "$2" ] || die_usage "$3 '$2' contradicts $STATE/$RUN_FILE ('$1')"
  printf '%s' "${2:-$1}"
}
# change STORED GIVEN NAME BUSY: the given value, else the stored one. While a slice runs, what run.json holds (also
# nothing) stays.
change() {
  [ -z "$2" ] || [ "$1" = "$2" ] || [ "$4" -eq 0 ] || die_usage "$3 '$2' contradicts $STATE/$RUN_FILE ('$1') while a slice runs"
  printf '%s' "${2:-$1}"
}
run_busy() {
  local file
  for file in "$STATE"/*.json; do
    [ -f "$file" ] && [ "$file" != "$STATE/$RUN_FILE" ] || continue
    case "$(jq -r '.state // empty' "$file" 2>/dev/null)" in "$ST_RUNNING"|"$ST_CHECKING") return 0 ;; esac
  done
  return 1
}

load_config() {
  local busy=0 f="$STATE/$RUN_FILE" s_parent="" s_worktree="" s_mode="" s_runner="" s_provider="" s_model="" s_loop=""
  if [ -f "$f" ]; then
    eval "$(jq -r 'to_entries[] | select(.key | IN("parent","worktree","mode","runner","provider","model","loop")) | "s_" + .key + "=" + (.value | tostring | @sh)' "$f")" || die "cannot read $f"
  fi
  if [ -n "$o_worktree" ]; then
    o_worktree="$(cd "$CALLER" && cd "$o_worktree" 2>/dev/null && pwd -P)" || die_usage "no folder at --worktree"
  fi
  PARENT="$(keep "$s_parent" "$o_parent" --parent)" || exit "$EXIT_USAGE"
  PWT="$(keep "$s_worktree" "$o_worktree" --worktree)" || exit "$EXIT_USAGE"
  MODE="$(keep "$s_mode" "$o_mode" --mode)" || exit "$EXIT_USAGE"
  [ ! -f "$f" ] || ! run_busy || busy=1
  RUNNER="$(change "$s_runner" "$o_runner" --runner "$busy")" || exit "$EXIT_USAGE"
  PROVIDER="$(change "$s_provider" "$o_provider" --provider "$busy")" || exit "$EXIT_USAGE"
  MODEL="$(change "$s_model" "$o_model" --model "$busy")" || exit "$EXIT_USAGE"
  LOOP="${s_loop:-0}"
  if [ "$o_loop" -eq 1 ]; then
    [ "$LOOP" = 1 ] || [ "$busy" -eq 0 ] || die_usage "--loop contradicts $STATE/$RUN_FILE while a slice runs"
    LOOP=1
  fi
}

save_config() {
  write_file "$STATE/$RUN_FILE" "$(jq -nc --arg parent "$PARENT" --arg worktree "$PWT" --arg mode "$MODE" --arg runner "$RUNNER" \
    --arg provider "$PROVIDER" --arg model "$MODEL" --arg loop "$LOOP" \
    '{parent: $parent, worktree: $worktree, mode: $mode, runner: $runner, provider: $provider, model: $model, loop: $loop}
     | with_entries(select(.value != ""))')" || die "cannot write $STATE/$RUN_FILE"
  [ -z "$o_snapshot" ] || cp "$SNAPSHOT_SOURCE" "$STATE/$SNAPSHOT_FILE" || die "cannot keep the snapshot"
}

require_drive() {
  local size
  [ -n "$PARENT" ] && [ -n "$PWT" ] && [ -n "$MODE" ] && [ -n "$RUNNER" ] || die_usage "needs --mode, --parent, --worktree and --runner"
  git show-ref --verify --quiet "$LIB_HEADS_PREFIX$PARENT" || die_usage "no branch $PARENT"
  size="$(sed -n 's/^Size:[[:space:]]*\([A-Za-z]*\).*/\1/p' "$H/$ITEM_FILE" 2>/dev/null | tail -n 1)"
  [ "$size" != "$SIZE_XL" ] || die_usage "#$n is $SIZE_XL: run each child on its own"
  if [ "$RUNNER" = "$RUNNER_T3" ]; then
    [ -n "$PROVIDER" ] || die_usage "--runner t3 needs --provider"
    [ -n "$MODEL" ] || die_usage "--runner t3 needs --model"
  elif [ -z "$MODEL" ]; then
    [ "$MODE" = "$MODE_BUILD" ] || die_usage "--mode ship needs --model"
  fi
}

# --- the order --------------------------------------------------------------------------------------------------------------
# $tmp/order holds `id TAB open|closed TAB blockers TAB title` in build order; IDS has the ids in that order.
load_order() {
  local out rc=0 source="" id state blockers title b
  out="$("$here/build-order" "$n" 2>"$tmp/order.err")" || rc=$?
  case "$rc" in
    0) awk -F'\t' -v OFS='\t' -v open="$OPEN" '{ print $1, open, $3, $4 }' <<<"$out" >"$tmp/order" ;;
    "$ORDER_NONE")
      if [ -n "$o_snapshot" ]; then
        case "$o_snapshot" in /*) source="$o_snapshot" ;; *) source="$CALLER/$o_snapshot" ;; esac
      else source="$STATE/$SNAPSHOT_FILE"; fi
      [ -f "$source" ] || die_usage "no build order: no ## Build order in the planning handoff, and no --snapshot file"
      cp "$source" "$tmp/order" ;;
    "$ORDER_BROKEN") die_usage "$(cat "$tmp/order.err")" ;;
    *) die_usage "build-order failed: $(cat "$tmp/order.err")" ;;
  esac
  SNAPSHOT_SOURCE="$source"
  IDS=()
  while IFS=$'\t' read -r id state blockers title; do
    [ -n "$id" ] || continue
    valid_item_id "$id" || die_usage "'$id' in the build order is not a slice id"
    case "$state" in "$OPEN"|"$CLOSED") ;; *) die_usage "slice $id is '$state' in the snapshot: $OPEN or $CLOSED" ;; esac
    IDS+=("$id")
  done <"$tmp/order"
  [ "${#IDS[@]}" -gt 0 ] || die_usage "the build order has no slice"
  for id in "${IDS[@]}"; do
    for b in $(blockers_of "$id"); do
      [ -n "$(order_field "$b" 1)" ] || die_usage "slice $id comes after $b, which the file does not list"
    done
  done
}
order_field() { awk -F'\t' -v id="$1" -v col="$2" '$1 == id { print $col; exit }' "$tmp/order"; }   # order_field ID COLUMN
blockers_of() { local b; b="$(order_field "$1" "$COL_BLOCKERS")"; [ "$b" = "$NO_BLOCKERS" ] || printf '%s' "${b//,/ }"; }
slice_title() { clean_text "$(order_field "$1" "$COL_TITLE")"; }
slice_closed() { [ "$(order_field "$1" "$COL_STATE")" = "$CLOSED" ]; }

# clean_text TEXT: one line, no control characters, at most QUESTION_MAX characters. A worker's words go through it.
clean_text() {
  local t
  t="$(printf '%s' "$1" | tr '\n\r\t' '   ' | LC_ALL=C tr -d '\000-\037\177')"
  printf '%s' "${t:0:$QUESTION_MAX}"
}

# --- records ------------------------------------------------------------------------------------------------------------------
rec_file() { printf '%s/%s.json' "$STATE" "$1"; }
rec_load() {   # rec_load ID: fills R_<key>; all empty, and exit 1, without a record
  local k
  for k in $REC_FIELDS; do printf -v "R_$k" '%s' ''; done
  [ -f "$(rec_file "$1")" ] || return 1
  eval "$(jq -r --arg keys "$REC_FIELDS" '[$keys | splits("[ \n]+")] as $ok
    | to_entries[] | select(.key as $k | any($ok[]; . == $k)) | select(.value != null) | "R_" + .key + "=" + (.value | tostring | @sh)' "$(rec_file "$1")")" ||
    die "cannot read $(rec_file "$1")"
}
# rec_set ID KEY VALUE...: writes the pairs into the record and into R_<key>.
rec_set() {
  local id="$1" file filter="." i=0 doc='{}'
  shift
  file="$(rec_file "$id")"
  [ ! -f "$file" ] || doc="$(cat "$file")"
  local -a args=()
  while [ $# -gt 0 ]; do
    args+=(--arg "k$i" "$1" --arg "v$i" "$2")
    filter="$filter | .[\$k$i] = \$v$i"
    printf -v "R_$1" '%s' "$2"
    i=$((i + 1)); shift "$PAIR_WORDS"
  done
  doc="$(jq -c "${args[@]}" "$filter"' | if .attempt then .attempt |= tonumber else . end' <<<"$doc")" && write_file "$file" "$doc" || die "cannot write $file"
}

# --- output -------------------------------------------------------------------------------------------------------------------
INTERRUPTS="" T3_DOWN=0 CHANGED=0

is_done() {   # is_done ID: merged or closed. It leaves R_<key> alone.
  slice_closed "$1" || [ "$(jq -r '.state // empty' "$(rec_file "$1")" 2>/dev/null)" = "$ST_MERGED" ]
}
slice_state() {   # slice_state ID: the state the output shows
  local b
  if rec_load "$1"; then printf '%s' "$R_state"; return; fi
  if slice_closed "$1"; then printf '%s' "$ST_CLOSED"; return; fi
  for b in $(blockers_of "$1"); do is_done "$b" || { printf '%s' "$ST_WAITING"; return; }; done
  printf '%s' "$ST_READY"
}

print_slices() {
  local id state who
  for id in "${IDS[@]}"; do
    state="$(slice_state "$id")"
    rec_load "$id" || true
    who="${R_thread:-${R_pid:--}}"
    printf '%s %s %s %s\n' "$id" "$state" "$who" "$(slice_title "$id")"
  done
}
count_in() {   # count_in STATE...: the slices whose record is in one of the states
  local id s k=0
  for id in "${IDS[@]}"; do
    rec_load "$id" || continue
    for s in "$@"; do [ "$R_state" != "$s" ] || k=$((k + 1)); done
  done
  echo "$k"
}
all_done() { local id; for id in "${IDS[@]}"; do is_done "$id" || return 1; done; }
print_stopped() {
  local id
  for id in "${IDS[@]}"; do
    rec_load "$id" || continue
    [ "$R_state" != "$ST_STOPPED" ] || printf 'stopped %s %s %s\n' "$id" "${R_thread:--}" "$R_question"
  done
}
# finish EXIT: the slices, then the last line of that exit.
finish() {
  print_slices
  [ "$T3_DOWN" -eq 0 ] || echo "T3 does not answer"
  case "$1" in
    "$EXIT_OK") echo "all done" ;;
    "$EXIT_AGAIN") echo "run again" ;;
    "$EXIT_INTERRUPT") printf '%s' "$INTERRUPTS" ;;
    "$EXIT_STOPPED") print_stopped ;;
  esac
  exit "$1"
}
# nothing_moves: no call of the driver can change a record: no worker runs, and nothing waits for a merge that may happen.
nothing_moves() { [ "$(count_in "$ST_RUNNING")" -eq 0 ] && { [ "$(count_in "$ST_CHECKING")" -eq 0 ] || held_merge >/dev/null; }; }
finish_from_state() {
  if all_done; then finish "$EXIT_OK"; fi
  if nothing_moves && [ "$(count_in "$ST_STOPPED")" -gt 0 ]; then finish "$EXIT_STOPPED"; fi
  finish "$EXIT_AGAIN"
}

# --- the main loop --------------------------------------------------------------------------------------------------------------
drive() {
  local id began=$SECONDS
  while :; do
    INTERRUPTS=""; T3_DOWN=0
    for id in "${IDS[@]}"; do reconcile "$id"; done
    for id in "${IDS[@]}"; do
      rec_load "$id" || continue
      [ "$R_state" != "$ST_RUNNING" ] || watch "$id"
    done
    merge_step
    start_ready
    [ -z "$INTERRUPTS" ] || finish "$EXIT_INTERRUPT"
    if all_done; then finish "$EXIT_OK"; fi
    if nothing_moves; then
      [ "$(count_in "$ST_STOPPED")" -gt 0 ] || die "nothing runs and nothing can start$(released_note)"
      finish "$EXIT_STOPPED"
    fi
    if [ "$CHANGED" -ne 0 ] || [ $((SECONDS - began)) -ge "$timeout" ]; then finish "$EXIT_AGAIN"; fi
    sleep "$poll"
  done
}
start_ready() {
  local id
  for id in "${IDS[@]}"; do
    [ "$(count_in "$ST_RUNNING" "$ST_CHECKING")" -lt "$MAX_RUNNING" ] || return 0
    [ "$(slice_state "$id")" = "$ST_READY" ] || continue
    ! released "$id" || continue   # its branch holds a session's work: only a claim goes on with it
    start_slice "$id"
  done
}
released() { rec_load "$1" && [ -n "$R_released" ]; }
released_note() {
  local id
  for id in "${IDS[@]}"; do
    ! released "$id" || { printf ': a session released slice %s, and /build %s slice:%s takes it over' "$id" "$n" "$id"; return 0; }
  done
}
# stop_slice ID QUESTION: the slice waits for the owner.
stop_slice() {
  rec_set "$1" state "$ST_STOPPED" question "$(clean_text "$2")" interrupt "" failed ""
  CHANGED=1
}

check_briefs() {
  local id missing=""
  for id in "${IDS[@]}"; do
    is_done "$id" || [ -f "$H/$id/$BRIEF_FILE" ] || missing="$missing $H/$id/$BRIEF_FILE"
  done
  [ -z "$missing" ] || die_usage "no brief:$missing"
}
