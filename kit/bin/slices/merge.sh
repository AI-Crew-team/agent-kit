# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034  # its variables are set and read by slice-run and the other two files
# The merge of slices/slice-run: the only code that changes the parent branch, one slice at a time. Source it.
# check_of says where a slice in `checking` is: empty (not looked at), head (the check of its head runs), passed (the head
# may be merged), merge (the check of the merge commit runs), repair (a failed merge that stayed on the parent is checked
# again, on the parent's present tip), refused (a --merge of another slice found a driver's slice refused: the driver's next
# call hands that to its worker).

readonly REVIEW_VERDICT='Verdict: merge' LOOP_VERDICT_PREFIX='Verdict: merge (autoloop: '
readonly CHECK_HEAD=head CHECK_PASSED=passed CHECK_MERGE=merge CHECK_REPAIR=repair CHECK_REFUSED=refused
readonly CHECK_RC_FAILED=1
readonly CHECK_TOOL=check-commit CHANGED_TOOL=check-changed
readonly REVERTS_PREFIX='This reverts commit ' KEY_TEST_PATHS='.test_paths[]?'
NO_FIX=0 DEFER=0 ROUNDS=0 REFUSAL="" CHECK_SAID=""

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

on_parent() { [ -n "$1" ] && git merge-base --is-ancestor "$1" "$LIB_HEADS_PREFIX$PARENT" 2>/dev/null; }
# checking_merge: a merge commit of the loaded record is under check, so the parent is not yet verified.
checking_merge() { [ "$R_state" = "$ST_CHECKING" ] && { [ "$R_check_of" = "$CHECK_MERGE" ] || [ "$R_check_of" = "$CHECK_REPAIR" ]; }; }
# held_merge [EXCEPT]: `<id> <merge>` of a stopped slice whose failed merge is still on the parent. Until that is repaired,
# nothing else is merged on top of it.
held_merge() {
  local id
  for id in "${IDS[@]}"; do
    [ "$id" != "${1:-}" ] && rec_load "$id" && [ "$R_state" = "$ST_STOPPED" ] && on_parent "$R_merge" || continue
    printf '%s %s' "$id" "$R_merge"
    return 0
  done
  return 1
}
# forget_merge ID: the merge of the record is no longer on the parent.
forget_merge() { rec_set "$1" head "" before "" merge "" check "" check_of "" check_run ""; }

# reverter_of SHA: the commit of the parent that reverts SHA and is not itself reverted; exit 1 without one. Git counts a
# reverted merge as merged for good, so merging again brings none of its code back.
reverter_of() {
  local commit
  for commit in $(git log --format=%H --fixed-strings --grep="$REVERTS_PREFIX$1" "$1..$LIB_HEADS_PREFIX$PARENT" 2>/dev/null); do
    ! reverter_of "$commit" >/dev/null || continue
    printf '%s' "$commit"
    return 0
  done
  return 1
}

# reconcile ID: the record says no more than git shows. A crash after a merge is picked up as a check still to run.
reconcile() {
  local found
  rec_load "$1" || return 0
  [ "$R_state" != "$ST_STOPPED" ] || return 0   # only the owner's answer or a new --merge moves a stopped slice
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
    checking_merge || rec_set "$1" state "$ST_CHECKING" check_of "$CHECK_MERGE" merge "$found" check ""
  elif checking_merge; then
    rec_set "$1" state "$ST_CHECKING" check_of "" merge "" before "" check_run ""
  fi
}

# refuse ID REASON: the slice is not merged. It goes back to its worker, at most MAX_FIXES times.
refuse() {
  local id="$1" reason k
  reason="$(clean_text "$2")"
  rec_set "$id" check_of "" check_run "" before "" merge "" check ""
  if [ "$DEFER" -eq 1 ]; then rec_set "$id" check_of "$CHECK_REFUSED" reason "$reason"; return 0; fi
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
# only_tests_since SHA: every commit after SHA up to the head to merge is no merge and changes test files only. test_paths is
# read on the parent's side, so that a slice cannot call its own code a test; no renames, so that moved code counts.
only_tests_since() {
  local glob globs regex="" files file
  globs="$(cd "$PWT" && project_key "$KEY_TEST_PATHS")"
  while IFS= read -r glob; do
    [ -z "$glob" ] || regex="${regex:+$regex|}$(glob_to_regex "$glob")"
  done <<<"$globs"
  [ -n "$regex" ] && [ -z "$(git rev-list --merges "$1..$R_head")" ] || return 1
  files="$(git -c core.quotePath=false log --format= --name-only --no-renames --ignore-submodules=none "$1..$R_head")" || return 1
  while IFS= read -r file; do
    [ -z "$file" ] || [[ "$file" =~ $regex ]] || return 1
  done <<<"$files"
}
# reviewed_head_fault ID: why the last review does not cover the head to merge, or nothing. A review of an earlier commit
# covers what came after it only when that is tests, or when the owner accepted it for a session's slice.
reviewed_head_fault() {
  local file reviewed
  file="$(last_review "$1")" || { printf 'the slice folder has no review-N.md'; return 0; }
  reviewed="$(result_line Head "$file" | sed 's/[[:space:]]*$//')"
  if [ -z "$reviewed" ]; then printf 'the last review-N.md has no Head: line; the head to merge is %s' "$R_head"
  elif [ "$reviewed" != "$R_head" ]; then
    # a full hash only: a name or a short one would resolve to whatever it means now
    if [[ "$reviewed" =~ $HEAD_RE ]] && git merge-base --is-ancestor "$reviewed" "$R_head" 2>/dev/null; then
      [ -z "$R_accepted" ] || [ "$R_runner" != "$RUNNER_SESSION" ] || return 0
      ! { review_passed "$1" && only_tests_since "$reviewed"; } || return 0
    fi
    printf 'the last review-N.md is of the head %s, the head to merge is %s' "$reviewed" "$R_head"
  fi
}
# review_passed ID: that review ends with the verdict to merge.
review_passed() {
  local file verdict
  file="$(last_review "$1")" || return 1
  verdict="$(awk 'NF { line = $0 } END { print line }' "$file" | sed 's/[[:space:]]*$//')"
  [ "$verdict" = "$REVIEW_VERDICT" ] && return 0
  [ "$LOOP" = 1 ] && [[ "$verdict" == "$LOOP_VERDICT_PREFIX"*")" ]]
}

# slice_pass SHA FROM: the check a slice needs passed on SHA, in the folder the caller is in. Where the pipeline is the project's
# check, that is the focused commands for what changed since FROM: the pipeline checks the item once, on its final head.
slice_pass() {
  if check_pipeline_on; then "$here/../checks/$CHANGED_TOOL" "$1" --base "$2" --recorded >/dev/null 2>&1; else check_pass_valid "$1"; fi
}
# start_check ID SHA DIR WHAT FROM: that check of SHA in DIR, in a process that outlives this call.
start_check() {
  local id="$1" base command=("$CHECK_TOOL" "$2")
  ! (cd "$3" && check_pipeline_on) || command=("$CHANGED_TOOL" "$2" --base "$5")
  rm -f "${STATE:?}/${id:?}.check".*
  base="$id.check$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
  rec_set "$id" check_of "$4" check_run "$base"
  launch_detached "$STATE/$base.out" "$STATE/$base.err" "$STATE/$base.rc" \
    bash -c "$EXEC_WRAP" "$TOOL-check" "$STATE/$base.pid" "$3" "$here/../checks/${command[0]}" "${command[@]:1}"
}
# check_outcome SHA DIR FROM: the exit code is one of these; after OUTCOME_UNRUN, CHECK_SAID says why.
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
    if [ -s "$base.rc" ]; then check_outcome "$1" "$2" "$3"; return; fi
  fi
  (cd "$2" && slice_pass "$1" "$3") && return "$OUTCOME_PASSED"
  return "$OUTCOME_LOST"
}

require_parent_worktree() {
  [ "$(git -C "$PWT" symbolic-ref -q HEAD 2>/dev/null)" = "$LIB_HEADS_PREFIX$PARENT" ] || die "the parent worktree $PWT must be on $PARENT"
  (cd "$PWT" && tree_clean) || die "the parent worktree $PWT is not clean: commit or remove the changes there first"
}

merged() {   # merged ID: the merge passed its check. A reverted one stays stopped: the slice's code is not on the parent.
  if reverter_of "$R_merge" >/dev/null; then
    rec_set "$1" check_of "" check_run ""
    stop_slice "$1" "$(stuck_question)"
    return 0
  fi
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
  if [ "$(git rev-parse "$merge^{tree}")" = "$(git rev-parse "$R_head^{tree}")" ] || (cd "$PWT" && slice_pass "$merge" "$before"); then
    merged "$id"
  else
    start_check "$id" "$merge" "$PWT" "$CHECK_MERGE" "$before"
  fi
}

# stuck_question: of the loaded record, whose failed merge cannot be taken out. The same words every time it fails.
stuck_question() {
  local reverter
  if reverter="$(reverter_of "$R_merge")"; then   # short enough that clean_text keeps all of it
    printf 'the commit %s reverts the merge %s, so the slice is not merged: revert that commit and repair %s, or reset it to before the merge, then --answer goes on' \
      "$reverter" "$R_merge" "$PARENT"
    return 0
  fi
  printf 'the check failed on the merge with %s, which has moved since: repair it with commits on top, or reset it to before the merge %s (a revert of the merge is no repair), then --answer goes on' \
    "$PARENT" "$R_merge"
}
# undo_merge ID: a merge whose check failed leaves the parent branch, only while it is still its tip.
undo_merge() {
  local id="$1"
  if [ "$(branch_tip "$PARENT")" = "$R_merge" ] && [ "$(git -C "$PWT" symbolic-ref -q HEAD)" = "$LIB_HEADS_PREFIX$PARENT" ]; then
    git -C "$PWT" reset -q --keep "$R_before" || die "cannot take the merge of slice $id out of $PARENT"
    refuse "$id" "the check failed on the merge with $PARENT"
  else
    stop_slice "$id" "$(stuck_question)"
  fi
}

# recheck ID: a failed merge that stayed on the parent, checked again where the parent is now.
recheck() {
  local id="$1" tip rc
  if [ -z "$R_check_run" ]; then
    require_parent_worktree
    tip="$(branch_tip "$PARENT")"
    rec_set "$id" checked "$tip"
    if (cd "$PWT" && slice_pass "$tip" "$R_before"); then merged "$id"; else start_check "$id" "$tip" "$PWT" "$CHECK_REPAIR" "$R_before"; fi
    return 0
  fi
  check_outcome "$R_checked" "$PWT" "$R_before"; rc=$?
  case "$rc" in
    "$OUTCOME_PASSED") merged "$id" ;;
    "$OUTCOME_FAILED") rec_set "$id" check_of "" check_run ""; stop_slice "$id" "$(stuck_question)" ;;
    "$OUTCOME_UNRUN")
      rec_set "$id" check_run ""
      # a parent that moved under the check is no reason to give up: the next round checks the new tip
      [ "$(branch_tip "$PARENT")" != "$R_checked" ] || die "the check of the merge of slice $id could not run: $CHECK_SAID" ;;
    "$OUTCOME_LOST") rec_set "$id" check_run "" ;;
  esac
}

# advance ID: one step of a slice in checking.
advance() {
  local id="$1" wt tip rc fault
  [ -n "$R_head" ] || { rec_set "$id" state "$ST_RUNNING"; return 0; }
  [ "$R_check_of" != "$CHECK_REFUSED" ] || { refuse "$id" "$R_reason"; return 0; }
  if ! checking_merge; then
    tip="$(branch_tip "$R_branch")"
    [ "$tip" = "$R_head" ] || { refuse "$id" "the result names the head $R_head, the branch $R_branch is at ${tip:-nothing}"; return 0; }
  fi
  case "$R_check_of" in
    "")
      # The owner's acceptance stands in for the verdict and for nothing else: there is still a review and a check.
      [ -n "$R_accepted" ] || review_passed "$id" || { refuse "$id" "the last review-N.md of the slice folder does not end with '$REVIEW_VERDICT'"; return 0; }
      fault="$(reviewed_head_fault "$id")"
      [ -z "$fault" ] || { refuse "$id" "$fault"; return 0; }
      wt="$(ensure_worktree "$R_branch" "$R_from")" || { stop_slice "$id" "cannot make the worktree for $R_branch"; return 0; }
      if (cd "$wt" && slice_pass "$R_head" "$PARENT"); then rec_set "$id" check_of "$CHECK_PASSED"; advance "$id"
      else start_check "$id" "$R_head" "$wt" "$CHECK_HEAD" "$PARENT"; fi ;;
    "$CHECK_HEAD")
      wt="$(worktree_of "$R_branch")"
      [ -n "$wt" ] || { rec_set "$id" check_of ""; return 0; }
      check_outcome "$R_head" "$wt" "$PARENT"; rc=$?
      case "$rc" in
        "$OUTCOME_PASSED") rec_set "$id" check_of "$CHECK_PASSED"; advance "$id" ;;
        "$OUTCOME_FAILED") refuse "$id" "the check failed on $R_head" ;;
        "$OUTCOME_UNRUN")
          (cd "$wt" && tree_clean) || { refuse "$id" "the worktree of $R_branch has uncommitted files"; return 0; }
          rec_set "$id" check_of ""; die "the check of slice $id could not run: $CHECK_SAID" ;;
        "$OUTCOME_LOST") start_check "$id" "$R_head" "$wt" "$CHECK_HEAD" "$PARENT" ;;
      esac ;;
    "$CHECK_PASSED") do_merge "$id" ;;
    "$CHECK_MERGE")
      check_outcome "$R_merge" "$PWT" "$R_before"; rc=$?
      case "$rc" in
        "$OUTCOME_PASSED") merged "$id" ;;
        "$OUTCOME_FAILED") undo_merge "$id" ;;
        "$OUTCOME_UNRUN")
          if [ "$(branch_tip "$PARENT")" != "$R_merge" ]; then undo_merge "$id"
          else rec_set "$id" check_run ""; die "the check of the merge of slice $id could not run: $CHECK_SAID"; fi ;;
        "$OUTCOME_LOST") require_parent_worktree; start_check "$id" "$R_merge" "$PWT" "$CHECK_MERGE" "$R_before" ;;
      esac ;;
    "$CHECK_REPAIR") recheck "$id" ;;
  esac
}

# merge_step: the one slice that is in the merge now, else the next one in build order. A merge under check comes first:
# a --merge of a session may have left one behind a slice that is only at its head check.
merge_step() {
  local id next="" busy=""
  ! held_merge >/dev/null || return 0
  for id in "${IDS[@]}"; do
    rec_load "$id" && [ "$R_state" = "$ST_CHECKING" ] || continue
    ! checking_merge || { next="$id"; break; }
    [ -z "$R_check_of" ] || [ -n "$busy" ] || busy="$id"
    [ -n "$next" ] || next="$id"
  done
  checking_merge || next="${busy:-$next}"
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

# next_round BEGAN: every further round of a --merge needs time left, whatever the last one changed.
next_round() {
  [ "$ROUNDS" -eq 0 ] || [ $((SECONDS - $1)) -lt "$timeout" ] || { echo "run again"; exit "$EXIT_AGAIN"; }
  ROUNDS=$((ROUNDS + 1))
}

# end_other_merge ID BEGAN: one merge at a time over all sessions: the merge of another slice that is under check is brought
# to its end first. A refusal there is that slice's: a driver's slice waits for the driver to hand it to its worker.
end_other_merge() {
  local id="$1"
  reconcile "$id"
  rec_load "$id" && checking_merge || return 0
  [ "$R_runner" = "$RUNNER_SESSION" ] || DEFER=1
  while checking_merge; do
    next_round "$2"
    advance "$id"
    ! checking_merge || sleep "$poll"
    reconcile "$id"
  done
  DEFER=0 REFUSAL=""
}

# merge_one ID: --merge, which waits for the checks in the call and hands nothing back to a worker.
merge_one() {
  local id="$1" began=$SECONDS each head held merged_now=1
  NO_FIX=1
  for each in "${IDS[@]}"; do reconcile "$each"; done
  rec_load "$id" || die "no record of slice $id"
  [ -z "$o_accepted" ] || [ "$R_runner" = "$RUNNER_SESSION" ] || die_usage "--accepted is for a slice a session builds"
  if [ "$R_state" != "$ST_MERGED" ]; then
    for each in "${IDS[@]}"; do [ "$each" = "$id" ] || end_other_merge "$each" "$began"; done
    if held="$(held_merge "$id")"; then
      die "slice $id is not merged: the failed merge ${held#* } of slice ${held%% *} is still on $PARENT"
    fi
    rec_load "$id"
  fi
  if [ "$R_state" = "$ST_STOPPED" ] && [ -n "$R_merge" ]; then
    if ! on_parent "$R_merge"; then forget_merge "$id"
    elif [ "$R_runner" = "$RUNNER_SESSION" ]; then rec_set "$id" state "$ST_CHECKING" check_of "$CHECK_REPAIR" check_run "" question ""
    else stop_slice "$id" "$(stuck_question)"; die "slice $id is not merged: $R_question"; fi
  fi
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
      "$ST_CHECKING") next_round "$began"; advance "$id" ;;
      *) die "slice $id is not merged: ${REFUSAL:-${R_question:-$R_state}}" ;;
    esac
    [ "$R_state" != "$ST_CHECKING" ] || sleep "$poll"
  done
}
