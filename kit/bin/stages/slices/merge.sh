# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034  # its variables are set and read by slice-run and the other two files
# The merge of stages/slice-run: the only code that changes the parent branch, one slice at a time. Source it.
# check_of says where a slice in `checking` is: empty (not looked at), head (the check of its head runs), passed (the head
# may be merged), merge (the check of the merge commit runs).

readonly REVIEW_VERDICT='Verdict: merge' LOOP_VERDICT_PREFIX='Verdict: merge (autoloop: '
readonly CHECK_HEAD=head CHECK_PASSED=passed CHECK_MERGE=merge
readonly CHECK_RC_FAILED=1
readonly CHECK_TOOL=check-commit
NO_FIX=0 REFUSAL="" CHECK_SAID=""

# slice_trailer COMMIT: the Slice: trailer of a merge.
slice_trailer() { git log -1 --format='%(trailers:key=Slice,valueonly)' "$1" 2>/dev/null | tr -d '\n'; }
# merged_true ID: the record says merged and git agrees: the merge is on the parent, has the trailer, and the head as second parent.
merged_true() {
  [ -n "$R_head" ] && [ -n "$R_merge" ] && [ -n "$R_check" ] &&
    git merge-base --is-ancestor "$R_merge" "$LIB_HEADS_PREFIX$PARENT" 2>/dev/null &&
    [ "$(git rev-parse --verify --quiet "$R_merge$SECOND_PARENT")" = "$R_head" ] && [ "$(slice_trailer "$R_merge")" = "$1" ]
}
# merge_of ID HEAD BEFORE: the merge of the slice made on the parent after BEFORE, found by its trailer.
merge_of() {
  local commit
  [ -n "$2" ] && [ -n "$3" ] || return 1
  for commit in $(git rev-list --merges "$3..$LIB_HEADS_PREFIX$PARENT" 2>/dev/null); do
    [ "$(git rev-parse --verify --quiet "$commit$SECOND_PARENT")" = "$2" ] && [ "$(slice_trailer "$commit")" = "$1" ] || continue
    printf '%s' "$commit"
    return 0
  done
  return 1
}

# reconcile ID: the record says no more than git shows. A crash after a merge is picked up as a check still to run.
reconcile() {
  local found
  rec_load "$1" || return 0
  if [ "$R_state" = "$ST_MERGED" ]; then
    merged_true "$1" && return 0
    if found="$(merge_of "$1" "$R_head" "$R_before")"; then
      rec_set "$1" state "$ST_CHECKING" check_of "$CHECK_MERGE" merge "$found" check "" check_run ""
    else
      rec_set "$1" state "$ST_RUNNING" head "" before "" merge "" check "" check_of ""
    fi
    return 0
  fi
  if found="$(merge_of "$1" "$R_head" "$R_before")"; then
    [ "$R_state" = "$ST_CHECKING" ] && [ "$R_check_of" = "$CHECK_MERGE" ] ||
      rec_set "$1" state "$ST_CHECKING" check_of "$CHECK_MERGE" merge "$found" check ""
  elif [ "$R_state" = "$ST_CHECKING" ] && [ "$R_check_of" = "$CHECK_MERGE" ]; then
    rec_set "$1" state "$ST_CHECKING" check_of "" merge "" before "" check_run ""
  fi
}

# refuse ID REASON: the slice is not merged. It goes back to its worker, at most MAX_FIXES times.
refuse() {
  local id="$1" reason k
  reason="$(clean_text "$2")"
  rec_set "$id" check_of "" check_run "" before "" merge "" check ""
  if [ "$NO_FIX" -eq 1 ]; then REFUSAL="$reason"; rec_set "$id" state "$ST_RUNNING" reason "$reason"; return 0; fi
  k=$((${R_fixes:-0} + 1))
  if [ "$k" -gt "$MAX_FIXES" ]; then stop_slice "$id" "not merged after $MAX_FIXES fixes: $reason"; return 0; fi
  rec_set "$id" fixes "$k" reason "$reason"
  if [ "$R_runner" = "$RUNNER_SESSION" ]; then rec_set "$id" state "$ST_RUNNING"; CHANGED=1; return 0; fi
  resume "$id" "f$k" "$(worker_lines "$id")
Reason: $reason
The merge was refused. Bring the parent branch into your branch, repair it, have it reviewed again and write a new $RESULT_FILE." "Reason: $reason"
}

# last_review ID: the highest-numbered review-N.md of the slice folder.
last_review() {
  local file number last=-1 found=""
  for file in "$(slice_folder "$1")"/review-[0-9]*.md; do
    number="${file##*/review-}"; number="${number%.md}"
    [[ "$number" =~ $WHOLE_RE ]] && [ -f "$file" ] || continue
    [ "$number" -le "$last" ] || { last="$number"; found="$file"; }
  done
  [ -n "$found" ] && printf '%s' "$found"
}
# review_passed ID: that review ends with the verdict to merge.
review_passed() {
  local file verdict
  file="$(last_review "$1")" || return 1
  verdict="$(awk 'NF { line = $0 } END { print line }' "$file" | sed 's/[[:space:]]*$//')"
  [ "$verdict" = "$REVIEW_VERDICT" ] && return 0
  [ "$LOOP" = 1 ] && [[ "$verdict" == "$LOOP_VERDICT_PREFIX"*")" ]]
}

# start_check ID SHA DIR WHAT: check-commit of SHA in DIR, in a process that outlives this call.
start_check() {
  local id="$1" base
  rm -f "${STATE:?}/${id:?}.check".*
  base="$id.check$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
  rec_set "$id" check_of "$4" check_run "$base"
  launch_detached "$STATE/$base.out" "$STATE/$base.err" "$STATE/$base.rc" \
    bash -c "$EXEC_WRAP" "$TOOL-check" "$STATE/$base.pid" "$3" "$here/../checks/$CHECK_TOOL" "$2"
}
# check_outcome SHA DIR: the exit code is one of these; after OUTCOME_UNRUN, CHECK_SAID says why.
readonly OUTCOME_PASSED=0 OUTCOME_FAILED=1 OUTCOME_RUNNING=2 OUTCOME_UNRUN=3 OUTCOME_LOST=4
check_outcome() {
  local base="$STATE/$R_check_run" rc pid="" start=""
  if [ -s "$base.rc" ]; then
    rc="$(cat "$base.rc")"
    [ "$rc" != 0 ] || return "$OUTCOME_PASSED"
    [ "$rc" != "$CHECK_RC_FAILED" ] || return "$OUTCOME_FAILED"
    CHECK_SAID="$(tail -n 1 "$base.err" 2>/dev/null)"
    return "$OUTCOME_UNRUN"
  fi
  if [ -s "$base.pid" ]; then
    { IFS= read -r pid; IFS= read -r start; } <"$base.pid"
    if [ -n "$start" ] && [ "$(proc_start "$pid")" = "$start" ]; then return "$OUTCOME_RUNNING"; fi
    if [ -s "$base.rc" ]; then check_outcome "$1" "$2"; return; fi
  fi
  (cd "$2" && check_pass_valid "$1") && return "$OUTCOME_PASSED"
  return "$OUTCOME_LOST"
}

require_parent_worktree() {
  [ "$(git -C "$PWT" symbolic-ref -q HEAD 2>/dev/null)" = "$LIB_HEADS_PREFIX$PARENT" ] || die "the parent worktree $PWT must be on $PARENT"
  (cd "$PWT" && tree_clean) || die "the parent worktree $PWT is not clean: commit or remove the changes there first"
}

merged() {   # merged ID: the merge passed its check
  rec_set "$1" state "$ST_MERGED" check "$(date -u "+$LIB_LOOP_STAMP")" check_of "" check_run ""
  CHANGED=1
  "$here/../landing/sweep" --merged-into "$PARENT" --just-landed "$R_branch" "$R_head" >/dev/null 2>&1 </dev/null || true
}

do_merge() {
  local id="$1" before merge said
  require_parent_worktree
  before="$(branch_tip "$PARENT")"
  if git merge-base --is-ancestor "$R_head" "$before" 2>/dev/null; then refuse "$id" "the branch has no commit that $PARENT lacks"; return 0; fi
  rec_set "$id" before "$before"
  if ! said="$(git -C "$PWT" merge -q --no-ff -m "merge: slice $id" -m "Slice: $id" "$R_head" 2>&1)"; then
    said="$(git -C "$PWT" diff --name-only --diff-filter=U 2>/dev/null | tr '\n' ' ')${said%%$'\n'*}"
    git -C "$PWT" merge --abort 2>/dev/null
    refuse "$id" "the merge into $PARENT failed: $said"
    return 0
  fi
  merge="$(branch_tip "$PARENT")"
  rec_set "$id" merge "$merge"
  if [ "$(git rev-parse "$merge^{tree}")" = "$(git rev-parse "$R_head^{tree}")" ] || (cd "$PWT" && check_pass_valid "$merge"); then
    merged "$id"
  else
    start_check "$id" "$merge" "$PWT" "$CHECK_MERGE"
  fi
}

# undo_merge ID: a merge whose check failed leaves the parent branch, only while it is still its tip.
undo_merge() {
  local id="$1" why="the check failed on the merge with $PARENT"
  if [ "$(branch_tip "$PARENT")" = "$R_merge" ] && [ "$(git -C "$PWT" symbolic-ref -q HEAD)" = "$LIB_HEADS_PREFIX$PARENT" ]; then
    git -C "$PWT" reset -q --keep "$R_before" || die "cannot take the merge of slice $id out of $PARENT"
    refuse "$id" "$why"
  else
    stop_slice "$id" "$why, and $PARENT has moved since: take the merge $R_merge out by hand"
  fi
}

# advance ID: one step of a slice in checking.
advance() {
  local id="$1" wt tip rc
  [ -n "$R_head" ] || { rec_set "$id" state "$ST_RUNNING"; return 0; }
  if [ "$R_check_of" != "$CHECK_MERGE" ]; then
    tip="$(branch_tip "$R_branch")"
    [ "$tip" = "$R_head" ] || { refuse "$id" "the result names the head $R_head, the branch $R_branch is at ${tip:-nothing}"; return 0; }
  fi
  case "$R_check_of" in
    "")
      # The owner's acceptance stands in for the verdict and for nothing else: there is still a review and a check.
      if [ -n "$R_accepted" ]; then
        last_review "$id" >/dev/null || { refuse "$id" "the slice folder has no review-N.md"; return 0; }
      else
        review_passed "$id" || { refuse "$id" "the last review-N.md of the slice folder does not end with '$REVIEW_VERDICT'"; return 0; }
      fi
      wt="$(ensure_worktree "$R_branch" "$R_from")" || { stop_slice "$id" "cannot make the worktree for $R_branch"; return 0; }
      if (cd "$wt" && check_pass_valid "$R_head"); then rec_set "$id" check_of "$CHECK_PASSED"; advance "$id"
      else start_check "$id" "$R_head" "$wt" "$CHECK_HEAD"; fi ;;
    "$CHECK_HEAD")
      wt="$(worktree_of "$R_branch")"
      [ -n "$wt" ] || { rec_set "$id" check_of ""; return 0; }
      check_outcome "$R_head" "$wt"; rc=$?
      case "$rc" in
        "$OUTCOME_PASSED") rec_set "$id" check_of "$CHECK_PASSED"; advance "$id" ;;
        "$OUTCOME_FAILED") refuse "$id" "the check failed on $R_head" ;;
        "$OUTCOME_UNRUN")
          (cd "$wt" && tree_clean) || { refuse "$id" "the worktree of $R_branch has uncommitted files"; return 0; }
          rec_set "$id" check_of ""; die "the check of slice $id could not run: $CHECK_SAID" ;;
        "$OUTCOME_LOST") start_check "$id" "$R_head" "$wt" "$CHECK_HEAD" ;;
      esac ;;
    "$CHECK_PASSED") do_merge "$id" ;;
    "$CHECK_MERGE")
      check_outcome "$R_merge" "$PWT"; rc=$?
      case "$rc" in
        "$OUTCOME_PASSED") merged "$id" ;;
        "$OUTCOME_FAILED") undo_merge "$id" ;;
        "$OUTCOME_UNRUN")
          if [ "$(branch_tip "$PARENT")" != "$R_merge" ]; then undo_merge "$id"
          else rec_set "$id" check_run ""; die "the check of the merge of slice $id could not run: $CHECK_SAID"; fi ;;
        "$OUTCOME_LOST") require_parent_worktree; start_check "$id" "$R_merge" "$PWT" "$CHECK_MERGE" ;;
      esac ;;
  esac
}

# merge_step: the one slice that is in the merge now, else the next one in build order.
merge_step() {
  local id next=""
  for id in "${IDS[@]}"; do
    rec_load "$id" && [ "$R_state" = "$ST_CHECKING" ] || continue
    [ -n "$next" ] || next="$id"
    [ -z "$R_check_of" ] || { next="$id"; break; }
  done
  [ -n "$next" ] || return 0
  rec_load "$next"
  advance "$next"
}

# head_to_merge ID: a session's slice is merged at the tip of its branch; a driver's at the head its worker's result names.
head_to_merge() {
  local id="$1" file head tip
  file="$(slice_folder "$id")/$RESULT_FILE"
  head="$(result_line Head "$file")"
  if [ "$R_runner" = "$RUNNER_SESSION" ]; then
    tip="$(branch_tip "$R_branch")" || die "slice $id is not merged: no branch $R_branch"
    [ ! -f "$file" ] || [ "$head" = "$tip" ] || die "slice $id is not merged: $RESULT_FILE names the head ${head:-nothing}, the branch $R_branch is at $tip"
    printf '%s' "$tip"
    return 0
  fi
  [ -f "$file" ] && [ "$(result_line Attempt "$file")" = "$R_attempt_id" ] && [ "$(head -n 1 "$file")" = "Result: $RESULT_DONE" ] && [[ "$head" =~ $HEAD_RE ]] ||
    die "slice $id is not merged: no $RESULT_FILE of this claim says done with its head"
  printf '%s' "$head"
}

# merge_one ID: --merge, which waits for the checks in the call and hands nothing back to a worker.
merge_one() {
  local id="$1" began=$SECONDS each head merged_now=1
  NO_FIX=1
  for each in "${IDS[@]}"; do reconcile "$each"; done
  rec_load "$id" || die "no record of slice $id"
  [ -z "$o_accepted" ] || [ "$R_runner" = "$RUNNER_SESSION" ] || die_usage "--accepted is for a slice a session builds"
  if [ "$R_state" = "$ST_MERGED" ]; then merged_now=0
  elif [ "$R_state" != "$ST_CHECKING" ]; then
    head="$(head_to_merge "$id")" || exit "$EXIT_FAILED"
    rec_set "$id" state "$ST_CHECKING" head "$head" check_of "" question "" accepted "$o_accepted"
  elif [ -n "$o_accepted" ]; then rec_set "$id" accepted "$o_accepted"
  fi
  while :; do
    reconcile "$id"
    case "$R_state" in
      "$ST_MERGED") echo "$TOOL: slice $id is merged"; finish_after_merge "$merged_now"; exit "$EXIT_OK" ;;
      "$ST_CHECKING") advance "$id" ;;
      *) die "slice $id is not merged: ${REFUSAL:-${R_question:-$R_state}}" ;;
    esac
    [ "$R_state" = "$ST_CHECKING" ] || continue
    [ $((SECONDS - began)) -lt "$timeout" ] || { echo "run again"; exit "$EXIT_AGAIN"; }
    sleep "$poll"
  done
}
