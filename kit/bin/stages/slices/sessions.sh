# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034  # its variables are set and read by slice-run and its other files
# Sessions as workers of stages/slice-run (/build with the autoloop off): what could start, the claim of a slice, and the
# finish claim of the session that does the last step of the build. Source it.

readonly FINISH_FILE=finish.json FINISH_LINE=finish PLAYTEST_HANDOFF=playtest-handoff.md
# Folders whose files say nothing about a session at work.
readonly ACTIVITY_SKIP='.git node_modules'

waiting_for() {   # waiting_for ID: the blockers not done, comma separated
  local b left=""
  for b in $(blockers_of "$1"); do is_done "$b" || left="$left${left:+,}$b"; done
  printf '%s' "$left"
}

show_ready() {
  local id
  for id in "${IDS[@]}"; do reconcile "$id"; done
  for id in "${IDS[@]}"; do [ "$(slice_state "$id")" != "$ST_READY" ] || printf '%s\t%s\n' "$id" "$(slice_title "$id")"; done
  for id in "${IDS[@]}"; do [ "$(slice_state "$id")" != "$ST_WAITING" ] || printf 'waits\t%s\t%s\n' "$id" "$(waiting_for "$id")"; done
  exit "$EXIT_OK"
}

print_claim() {   # the record of the claimed slice is loaded
  local wt
  wt="$(ensure_worktree "$R_branch" "$R_from")" || die "cannot make the worktree for $R_branch: $(head -n 1 "$tmp/wt.out")"
  jq -nc --arg slice "$R_slice" --arg branch "$R_branch" --arg worktree "$wt" --arg base "$R_base" \
    '{slice: $slice, branch: $branch, worktree: $worktree, base: $base}'
}
# hold_slice ID: the record names the ids of the calling session and no other.
hold_slice() {
  rec_set "$1" t3_thread "${T3CODE_THREAD_ID:-}" claude_session "${CLAUDE_CODE_SESSION_ID:-}" codex_thread "${CODEX_THREAD_ID:-}"
}

utc_stamp() { perl -MPOSIX=strftime -e 'print strftime($ARGV[0], gmtime $ARGV[1])' "$LIB_LOOP_STAMP" "$1"; }
# last_activity ID: when the claim of the loaded record last showed work, in epoch seconds: the claim itself, a commit on
# its branch, or a file in its worktree or slice folder.
last_activity() {
  local last="${R_started_epoch:-0}" at wt dir
  local -a dirs=()
  if [ "$(branch_tip "$R_branch")" != "$R_base" ]; then
    at="$(git log -1 --format=%ct "$LIB_HEADS_PREFIX$R_branch" -- 2>/dev/null)"
    [ -z "$at" ] || [ "$at" -le "$last" ] || last="$at"
  fi
  wt="$(worktree_of "$R_branch")"
  for dir in "$wt" "$(slice_folder "$1")"; do [ -z "$dir" ] || [ ! -d "$dir" ] || dirs+=("$dir"); done
  if [ "${#dirs[@]}" -gt 0 ]; then
    at="$(SKIP="$ACTIVITY_SKIP" perl -MFile::Find -MFile::stat -e '
      my %skip = map { $_ => 1 } split " ", $ENV{SKIP}; my $newest = 0;
      find(sub { if ($skip{$_}) { $File::Find::prune = 1; return } my $s = lstat($_); $newest = $s->mtime if $s && $s->mtime > $newest }, @ARGV);
      print $newest' "${dirs[@]}")"
    [ -z "$at" ] || [ "$at" -le "$last" ] || last="$at"
  fi
  echo "$last"
}

# require_gone ID: returns when the session that claimed the slice is gone, else refuses. T3 Code knows its threads; any
# other session counts as gone when its claim showed no work for loop.stall.
require_gone() {
  local list last
  if [ -n "$R_t3_thread" ] && list="$(t3_list)"; then
    [ -z "$(jq -r --arg t "$R_t3_thread" '.[] | select(.threadId == $t) | .threadId' <<<"$list")" ] ||
      die "slice $1 is claimed by the T3 Code thread $R_t3_thread, which is still there"
    return 0
  fi
  last="$(last_activity "$1")"
  [ $(($(now_epoch) - last)) -ge "$STALL" ] ||
    die "slice $1 is claimed by another session, which showed work at $(utc_stamp "$last"); --take-over is refused until $(utc_stamp $((last + STALL)))"
}

# write_finish: the calling session holds the finish of the item.
write_finish() {
  write_file "$STATE/$FINISH_FILE" "$(session_ids_json | jq -c --arg time "$(date -u "+$LIB_LOOP_STAMP")" '. + {time: $time}')" ||
    die "cannot write $STATE/$FINISH_FILE"
}
finish_free() { [ ! -f "$STATE/$FINISH_FILE" ] || session_holds "$STATE/$FINISH_FILE"; }
# finish_after_merge MERGED_NOW: after the last slice, the session that merged it goes on to the last step of the build. A
# repeated --merge gets it only while no other session holds it.
finish_after_merge() {
  all_done && [ ! -f "$H/$PLAYTEST_HANDOFF" ] || return 0
  [ "$1" = 1 ] || finish_free || return 0
  write_finish
  echo "$FINISH_LINE"
}
claim_finish() {
  [ "$take_over" -eq 1 ] || finish_free || die "the finish of #$n is held by another session; --claim --take-over replaces it"
  write_finish
  jq -nc --arg branch "$PARENT" --arg worktree "$PWT" '{finish: true, branch: $branch, worktree: $worktree}'
  exit "$EXIT_OK"
}

# renew_claim ID: a new claim of the loaded record, whose old session's result no longer counts.
renew_claim() {
  set_aside_result "$1" "$R_attempt_id"
  rec_set "$1" state "$ST_RUNNING" attempt_id "$(new_attempt_id "$1" "$R_attempt")" started_epoch "$(now_epoch)" question "" released ""
}

# release_slice ID: the session that holds a running claim gives it back.
release_slice() {
  local id="$1" wt
  reconcile "$id"
  rec_load "$id" && [ "$R_state" = "$ST_RUNNING" ] || die "slice $id is ${R_released:+released, }${R_state:-not claimed}: only a claimed, running slice can be released"
  [ "$R_runner" = "$RUNNER_SESSION" ] || die "slice $id is built by the driver ($R_runner): no session claimed it"
  session_holds "$(rec_file "$id")" || die "slice $id is held by another session"
  wt="$(worktree_of "$R_branch")"
  [ -z "$wt" ] || [ ! -d "$wt" ] || (cd "$wt" && tree_clean) || die "the worktree $wt has uncommitted changes: commit them, then release"
  rec_set "$id" state "$ST_READY" released "$(date -u "+$LIB_LOOP_STAMP")" worktree "$wt" t3_thread "" claude_session "" codex_thread ""
  echo "released $id"
  exit "$EXIT_OK"
}

claim() {
  local id="$target" each waits branch
  for each in "${IDS[@]}"; do reconcile "$each"; done
  if all_done; then
    [ ! -f "$H/$PLAYTEST_HANDOFF" ] || die "nothing left to claim; run /playtest $n"
    [ -n "$id" ] || claim_finish
  fi
  if [ -z "$id" ]; then
    for each in "${IDS[@]}"; do [ "$(slice_state "$each")" != "$ST_READY" ] || { id="$each"; break; }; done
    [ -n "$id" ] || die "no slice is ready to claim"
  fi
  [ -n "$(order_field "$id" 1)" ] || die "slice $id is not in the build order"
  ! slice_closed "$id" || die "slice $id is closed"
  git show-ref --verify --quiet "$LIB_HEADS_PREFIX$PARENT" || die_usage "no branch $PARENT"
  if rec_load "$id"; then
    [ "$R_state" != "$ST_MERGED" ] || die "slice $id is merged"
    [ "$R_runner" = "$RUNNER_SESSION" ] || die "slice $id is built by the driver ($R_runner, $R_state)"
    if [ -n "$R_released" ]; then
      [ "$(count_in "$ST_RUNNING" "$ST_CHECKING")" -lt "$MAX_RUNNING" ] || die "$MAX_RUNNING slices already run"
      rec_load "$id"
      renew_claim "$id"
    elif ! session_holds "$(rec_file "$id")"; then
      require_gone "$id"
      [ "$take_over" -eq 1 ] || die "slice $id is claimed by a session that is gone; --claim $id --take-over replaces it"
      renew_claim "$id"
    fi
    hold_slice "$id"
  else
    waits="$(waiting_for "$id")"
    [ -z "$waits" ] || die "slice $id waits for $waits"
    [ "$(count_in "$ST_RUNNING" "$ST_CHECKING")" -lt "$MAX_RUNNING" ] || die "$MAX_RUNNING slices already run"
    branch="$PARENT--$id"
    ! branch_tip "$branch" >/dev/null || die "the branch $branch already exists and no record explains it"
    git check-ref-format --branch "$branch" >/dev/null 2>&1 || die "git refuses the branch name $branch"
    save_config
    rm -f "${STATE:?}/$FINISH_FILE"   # a slice that was not merged yet: no earlier finish claim holds
    rec_load "$id" || true
    rec_set "$id" slice "$id" state "$ST_RUNNING" mode "$MODE" runner "$RUNNER_SESSION" attempt 1 attempt_id "$(new_attempt_id "$id" 1)" \
      branch "$branch" from "$PARENT" base "$(branch_tip "$PARENT")" started "$(date -u "+$LIB_LOOP_STAMP")" started_epoch "$(now_epoch)"
    hold_slice "$id"
  fi
  print_claim
  exit "$EXIT_OK"
}
