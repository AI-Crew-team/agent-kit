#!/usr/bin/env bash
# kit/bin/slices/slice-run, the merge when something went wrong: a --merge that always ends, a failed merge the parent has
# moved past (it stops every other merge until it is repaired), one merge at a time over all sessions, and a review that
# counts only for the head it names. A revert of a failed merge is no repair, and a review also covers test-only commits
# made after it, and the owner's accepted fixes. Stubs from tests/slice-run/slice-run-lib.sh.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"
sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID AGENT_KIT_SESSION_ID AGENT_KIT_LOOP

readonly BOUND=60 MERGE_WAIT=30 HELD_WAIT=1 SECOND_WAIT=2
readonly CHECK_NAPS=600 CHECK_NAP=0.1 SHORT_SHA=10
readonly WORD_REVERT=revert WORD_RESET=reset CHECK_FAILED='the check failed'
readonly TEST_GLOB='tests/**' LATE_TEST=tests/late.sh SECOND_TEST=tests/more.sh
readonly SESSION_ONE=thr-session-one SESSION_TWO=thr-session-two
readonly VERDICT_MERGE='Verdict: merge' VERDICT_FIX='Verdict: fix first'

# parent_commit FILE|-FILE: a commit on the parent that adds or removes FILE.
parent_commit() {
  sr_own "$pwt"
  case "$1" in
    -*) git -C "$pwt" rm -q "${1#-}" ;;
    *) mkdir -p "$(dirname "$pwt/$1")"; echo x >"$pwt/$1"; git -C "$pwt" add "$1" ;;
  esac
  git -C "$pwt" commit -qm "parent: $1"
}
parent_tip() { git -C "$repo" rev-parse "$PARENT"; }
settle() {   # settle COMMAND...: wait a bounded time until COMMAND succeeds
  local end=$((SECONDS + WAIT_LIMIT))
  while ! "$@" >/dev/null 2>&1; do [ "$SECONDS" -lt "$end" ] || return 1; sleep "$POLL"; done
}
# check_sh BODY: the project's check, committed on the parent, so that every slice branch cut later has it.
check_sh() {
  sr_own "$pwt"
  { printf 'git rev-parse HEAD >>"%s/checks.log"\n' "$S"; printf '%s\n' "$1"; } >"$pwt/check.sh"
  git -C "$pwt" commit -qam 'check of the scene'
  BASE="$(git -C "$pwt" rev-parse HEAD)"
}
readonly BOTH_FAIL='[ ! -f a.txt ] || [ ! -f b.txt ]'
# The check of the merge of slice 13 moves the parent before it fails. $1 is shell run before that.
moving_check() {
  check_sh "${1:-}
if [ -f a.txt ] && [ -f b.txt ]; then
  if [ ! -e \"$S/moved\" ] && git rev-parse -q --verify HEAD^$SECOND_PARENT >/dev/null; then : >\"$S/moved\"; git commit -q --allow-empty -m 'work during the check'; fi
  exit 1
fi"
}
# The check of the merge of slice 13 waits for $S/go.
held_check() {
  export AGENT_KIT_CHECK_LOCK=off   # else the second merge waits for the lock and looks as if it waited for the first
  check_sh "if git log -1 --format=%B | grep -qx 'Slice: $SL_A'; then
  : >\"$S/inmerge\"; i=0
  while [ ! -e \"$S/go\" ] && [ -d \"$S\" ] && [ \"\$i\" -lt $CHECK_NAPS ]; do sleep $CHECK_NAP; i=\$((i + 1)); done
fi
$BOTH_FAIL"
}
claim() { local who="$1"; shift; T3CODE_THREAD_ID="$who" sr "$ITEM" --claim "$@" --parent "$PARENT" --worktree "$pwt" --mode build --snapshot "$S/snapshot"; }
review_of() {   # review_of SLICE HEAD|- VERDICT: the next review-N.md, without a Head line for -
  local k=1
  sr_own "$H"
  while [ -e "$H/$1/review-$k.md" ]; do k=$((k + 1)); done
  { echo Review; [ "$2" = - ] || printf 'Head: %s\n' "$2"; printf '\n%s\n' "$3"; } >"$H/$1/review-$k.md"
}
wt_of() { printf '%s.worktrees/%s' "$repo" "$(tr / - <<<"$PARENT--$1")"; }
head_of() { git -C "$(wt_of "$1")" rev-parse HEAD; }
result_of() { printf 'Result: done\nAttempt: %s\nHead: %s\nQuestion: \n' "$(rec "$1" attempt_id)" "$(head_of "$1")" >"$H/$1/result.md"; }
commit_in() {   # commit_in SLICE FILE|-FILE
  local wt; wt="$(wt_of "$1")"
  sr_own "$wt"
  case "$2" in
    -*) git -C "$wt" rm -q "${2#-}" ;;
    *) mkdir -p "$(dirname "$wt/$2")"; echo "$1" >>"$wt/$2"; git -C "$wt" add "$2" ;;
  esac
  git -C "$wt" commit -qm "slice $1: $2"
}
reviewed() { review_of "$1" "$(head_of "$1")" "$VERDICT_MERGE"; result_of "$1"; }   # reviewed SLICE
built() { claim "$2" "$1"; want_rc "$EXIT_OK"; commit_in "$1" "$3"; reviewed "$1"; }   # built SLICE SESSION FILE
merge_call() { sr_bounded "$BOUND" "$ITEM" --merge "$1" --timeout "$MERGE_WAIT"; }
want_named() { want_in "$1" "${2:0:$SHORT_SHA}" "$out$err"; }   # want_named LABEL SHA
merge_commit_of() { git -C "$repo" log --merges --format=%H --grep "^Slice: $1\$" "$PARENT" | head -n 1; }
checked() { grep -cx "$1" "$S/checks.log" 2>/dev/null; }

# --- a failed merge the parent has moved past ---------------------------------------------------------------------------------
# stuck NAME: slices 13 (a.txt) and 14 (c.txt) are built; b.txt comes on the parent; the merge of 13 fails its check, and the
# parent moves during that check. $2 is shell that every check runs first. Sets BEFORE and MERGE.
stuck() {
  scene "$1" ${SL_A}:- ${SL_B}:-
  moving_check "${2:-}"
  built ${SL_A} "$SESSION_ONE" a.txt
  built ${SL_B} "$SESSION_TWO" c.txt
  parent_commit b.txt
  BEFORE="$(parent_tip)"
  merge_call ${SL_A}
  MERGE="$(merge_commit_of ${SL_A})"
  want_rc "$EXIT_FAIL"
  [ -n "$MERGE" ] || say "the failed merge is not on the parent: the scene proves nothing"
  want_named "the refusal of 13" "$MERGE"
  want_state ${SL_A} stopped
  want_in "the question of 13" "${MERGE:0:$SHORT_SHA}" "$(rec ${SL_A} question)"
}
scene_merge_ends() {
  stuck mergeends
  local q; q="$(rec ${SL_A} question)"
  sr_bounded "$BOUND" "$ITEM" --status
  want_state ${SL_A} stopped
  [ "$(rec ${SL_A} question)" = "$q" ] || say "--status changed the question: $(rec ${SL_A} question)"
}
scene_blocks_others() {
  stuck blocks
  # repaired on the parent, not checked again yet: the failed merge is still there, so it still blocks
  parent_commit -b.txt; parent_commit fixed.txt   # a tree the check has not seen, so that it really runs
  local tip; tip="$(parent_tip)"
  merge_call ${SL_B}
  want_rc "$EXIT_FAIL"
  want_in "the refusal of 14 names the slice" "$SL_A" "$out$err"
  want_named "the refusal of 14" "$MERGE"
  never_merged ${SL_B}
  [ "$(parent_tip)" = "$tip" ] || say "the parent moved"
  # a session's slice goes on through --merge: the check runs on the parent's present tip
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  [ "$(rec ${SL_A} merge)" = "$MERGE" ] || say "13 was merged a second time"
  [ "$(checked "$tip")" -ge 1 ] || say "the parent's tip was not checked"
  sr_bounded "$BOUND" "$ITEM" --status
  want_state ${SL_A} merged
  merge_call ${SL_B}
  want_rc "$EXIT_OK"; merged_really ${SL_B}; parent_kept
}
scene_answer_passes() {
  stuck answerpass
  parent_commit -b.txt; parent_commit fixed.txt   # a tree the check has not seen, so that it really runs
  local tip; tip="$(parent_tip)"
  answer_to ${SL_A} 'b.txt is gone.'
  want_rc "$EXIT_OK"
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  [ "$(rec ${SL_A} merge)" = "$MERGE" ] || say "13 was merged a second time"
  [ "$(checked "$tip")" -ge 1 ] || say "the parent's tip was not checked"
  sr_bounded "$BOUND" "$ITEM" --status
  want_state ${SL_A} merged
}
scene_answer_fails_again() {
  stuck answerfail
  local q tip; q="$(rec ${SL_A} question)" tip="$(parent_tip)"
  local ran; ran="$(checked "$tip")"
  answer_to ${SL_A} 'Try again.'
  want_rc "$EXIT_OK"
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"
  want_state ${SL_A} stopped
  [ "$(rec ${SL_A} question)" = "$q" ] || say "the question changed: '$(rec ${SL_A} question)', was '$q'"
  [ "$(checked "$tip")" -gt "${ran:-0}" ] || say "the check did not run again on the parent's tip"
  merge_call ${SL_B}
  want_rc "$EXIT_FAIL"; never_merged ${SL_B}
}
scene_reset_then_answer() {
  stuck resetanswer
  sr_own "$pwt"
  git -C "$pwt" reset -q --hard "$BEFORE"
  parent_commit -b.txt
  answer_to ${SL_A} 'I reset the parent.'
  want_rc "$EXIT_OK"
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  [ "$(rec ${SL_A} merge)" != "$MERGE" ] || say "the record still names the merge that was reset"
}
scene_reset_then_merge() {
  stuck resetmerge
  sr_own "$pwt"
  git -C "$pwt" reset -q --hard "$BEFORE"
  parent_commit -b.txt
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  merge_call ${SL_B}
  want_rc "$EXIT_OK"; merged_really ${SL_B}
}

# --- the same, under the driver -------------------------------------------------------------------------------------------------
want_merge_named() { want_in "$1" "${2:0:$SHORT_SHA}" "$(rec ${SL_A} question)"; }
# driver_stuck NAME [ID:BLOCKERS]...: the driver merges 13 (a.txt) after b.txt came on the parent, and the parent moves.
driver_stuck() {
  local name="$1"; shift
  scene "$name" "$@"
  moving_check
  act ${SL_A} holdfile
  echo a.txt >"$S/file.$SL_A"
  local s; for s in "$@"; do [ "${s%%:*}" = ${SL_A} ] || act "${s%%:*}" hold; done
  run_claude --timeout "$SHORT_WAIT"
  parent_commit b.txt
  BEFORE="$(parent_tip)"
  release ${SL_A}
  local i=0
  while [ "$(rec ${SL_A} state)" != stopped ] && [ "$i" -lt "$MAX_CALLS" ]; do run_claude --timeout "$SHORT_WAIT"; i=$((i + 1)); done
  MERGE="$(merge_commit_of ${SL_A})"
  want_state ${SL_A} stopped
  [ -n "$MERGE" ] || say "the failed merge is not on the parent: the scene proves nothing"
  want_merge_named "the question of 13" "$MERGE"
}
scene_driver_blocks() {
  driver_stuck driverblocks ${SL_A}:- ${SL_B}:-
  local q; q="$(rec ${SL_A} question)"
  sr "$ITEM" --status
  want_state ${SL_A} stopped
  release ${SL_B}
  calls_until_end claude
  want_rc "$EXIT_STOPPED"
  want_state ${SL_A} stopped; want_state ${SL_B} checking; never_merged ${SL_B}
  want_in "the stopped line" "${MERGE:0:$SHORT_SHA}" "$out"
  [ "$(rec ${SL_A} question)" = "$q" ] || say "the question changed: $(rec ${SL_A} question)"
  parent_commit -b.txt
  answer_to ${SL_A} 'b.txt is gone.'
  want_rc "$EXIT_OK"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; merged_really ${SL_B}; parent_kept
  [ "$(rec ${SL_A} merge)" = "$MERGE" ] || say "13 was merged a second time"
  want_launches ${SL_A} 1; want_launches ${SL_B} 1
}
scene_driver_fails_again() {
  driver_stuck driveragain ${SL_A}:-
  local q; q="$(rec ${SL_A} question)"
  answer_to ${SL_A} 'Try again.'
  want_rc "$EXIT_OK"
  calls_until_end claude
  want_rc "$EXIT_STOPPED"; want_state ${SL_A} stopped; want_launches ${SL_A} 1
  [ "$(rec ${SL_A} question)" = "$q" ] || say "the question changed: '$(rec ${SL_A} question)', was '$q'"
}
scene_driver_reset() {
  driver_stuck driverreset ${SL_A}:-
  sr_own "$pwt"
  git -C "$pwt" reset -q --hard "$BEFORE"
  parent_commit -b.txt
  answer_to ${SL_A} 'I reset the parent.'
  want_rc "$EXIT_OK"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  want_launches ${SL_A} "$MAX_ATTEMPTS"
  [ "$(rec ${SL_A} merge)" != "$MERGE" ] || say "the record still names the merge that was reset"
}

# --- a revert of a failed merge is no repair ------------------------------------------------------------------------------------
# revert_merge: takes MERGE out with `git revert`: it stays an ancestor, and the code of 13 is gone. Sets REVERT.
revert_merge() {
  sr_own "$pwt"
  git -C "$pwt" revert --no-edit -m 1 "$MERGE" >/dev/null
  REVERT="$(parent_tip)"
}
revert_commit() { sr_own "$pwt"; git -C "$pwt" revert --no-edit "$1" >/dev/null; }   # revert_commit SHA: of a plain commit
code_there() { git -C "$repo" cat-file -e "$PARENT:a.txt" 2>/dev/null; }
# want_reverted: 13 is not counted as merged, and its question says which commit is in the way and what to do.
want_reverted() {
  local q; q="$(rec ${SL_A} question)"
  want_state ${SL_A} stopped
  want_in "the question names the reverting commit" "${REVERT:0:$SHORT_SHA}" "$q"
  want_in "the question says to revert that commit" "$WORD_REVERT" "$q"
  want_in "the question says a reset works" "$WORD_RESET" "$q"
}
# want_counted: 13 is merged by the record, and its code really is on the parent.
want_counted() {
  merged_really ${SL_A}; parent_kept
  code_there || say "13 counts as merged and its code is not on the parent"
}
scene_stuck_question() {
  stuck stuckquestion
  local q; q="$(rec ${SL_A} question)"
  want_in "the question says a reset works" "$WORD_RESET" "$q"
  want_in "the question says a revert does not work" "$WORD_REVERT" "$q"
}
scene_revert_answer() {
  stuck revertanswer
  revert_merge
  answer_to ${SL_A} 'I reverted the merge.'
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
  sr_bounded "$BOUND" "$ITEM" --status
  want_state ${SL_A} stopped
  local tip; tip="$(parent_tip)"
  merge_call ${SL_B}
  want_rc "$EXIT_FAIL"; never_merged ${SL_B}
  [ "$(parent_tip)" = "$tip" ] || say "the parent moved"
}
scene_revert_merge() {
  stuck revertmerge
  revert_merge
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted; want_named "the refusal names the reverting commit" "$REVERT"
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
}
# The check of the repair passes, and the merge is reverted before a call has read that pass.
check_ended() { test -s "$H/slice-run/$(rec ${SL_A} check_run).rc"; }
scene_revert_before_pass_read() {
  stuck revertlate "if [ -e \"$tmp/revertlate/hold\" ]; then
  i=0; while [ ! -e \"$tmp/revertlate/go\" ] && [ -d \"$tmp/revertlate\" ] && [ \"\$i\" -lt $CHECK_NAPS ]; do sleep $CHECK_NAP; i=\$((i + 1)); done
fi"
  parent_commit -b.txt; parent_commit fixed.txt
  : >"$S/hold"
  sr_bounded "$BOUND" "$ITEM" --merge ${SL_A} --timeout "$HELD_WAIT"
  want_rc "$EXIT_AGAIN"
  : >"$S/go"
  settle check_ended || say "the check of the repair did not end: the scene proves nothing"
  revert_merge
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
}
scene_revert_reverted() {
  stuck revertagain
  revert_merge
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
  revert_commit "$REVERT"
  parent_commit -b.txt; parent_commit fixed.txt
  answer_to ${SL_A} 'I reverted the revert and repaired the parent.'
  want_rc "$EXIT_OK"
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; want_counted
  [ "$(rec ${SL_A} merge)" = "$MERGE" ] || say "13 was merged a second time"
  merge_call ${SL_B}
  want_rc "$EXIT_OK"; merged_really ${SL_B}
}
scene_revert_then_reset() {
  stuck revertreset
  revert_merge
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
  sr_own "$pwt"
  git -C "$pwt" reset -q --hard "$BEFORE"
  parent_commit -b.txt
  answer_to ${SL_A} 'I reset the parent.'
  want_rc "$EXIT_OK"
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; want_counted
  [ "$(rec ${SL_A} merge)" != "$MERGE" ] || say "the record still names the merge that was reset"
}
# A revert of another commit is an ordinary repair on top.
scene_revert_of_other() {
  stuck revertother
  revert_commit "$BEFORE"
  answer_to ${SL_A} 'I reverted what broke the parent.'
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; want_counted
}
scene_driver_revert() {
  driver_stuck driverrevert ${SL_A}:- ${SL_B}:-
  release ${SL_B}
  calls_until_end claude
  revert_merge
  answer_to ${SL_A} 'I reverted the merge.'
  calls_until_end claude
  want_rc "$EXIT_STOPPED"; want_reverted; never_merged ${SL_B}
  want_in "the stopped line" "${REVERT:0:$SHORT_SHA}" "$out"
  revert_commit "$REVERT"
  parent_commit -b.txt
  answer_to ${SL_A} 'I reverted the revert and repaired the parent.'
  want_rc "$EXIT_OK"
  finish claude
  want_rc "$EXIT_OK"; want_counted; merged_really ${SL_B}
  want_launches ${SL_A} 1
}
scene_driver_revert_merge() {
  driver_stuck driverrevertmerge ${SL_A}:-
  revert_merge
  answer_to ${SL_A} 'I reverted the merge.'
  merge_call ${SL_A}
  want_rc "$EXIT_FAIL"; want_reverted
}

# --- one merge at a time over all sessions ------------------------------------------------------------------------------------
# first_checking NAME: 13 and 14 are built, the parent has moved on, and session one's --merge of 13 has run out of time while
# the check of its merge runs.
first_checking() {
  scene "$1" ${SL_A}:- ${SL_B}:-
  held_check
  built ${SL_A} "$SESSION_ONE" a.txt
  built ${SL_B} "$SESSION_TWO" c.txt
  parent_commit "$2"
  BEFORE="$(parent_tip)"
  local i=0
  while [ "$(rec ${SL_A} check_of)" != merge ] && [ "$i" -lt "$MAX_CALLS" ]; do
    sr_bounded "$BOUND" "$ITEM" --merge ${SL_A} --timeout "$HELD_WAIT"; i=$((i + 1))
  done
  want_rc "$EXIT_AGAIN"
  settle test -e "$S/inmerge" || say "no check of the merge of 13 runs: the scene proves nothing"
}
scene_second_waits() {
  first_checking waits other.txt
  local tip; tip="$(parent_tip)"
  sr_bounded "$BOUND" "$ITEM" --merge ${SL_B} --timeout "$SECOND_WAIT"
  want_rc "$EXIT_AGAIN"; want_last 'run again'
  never_merged ${SL_B}
  [ "$(parent_tip)" = "$tip" ] || say "the parent moved while 13 was checked"
  : >"$S/go"
  merge_call ${SL_B}
  want_rc "$EXIT_OK"
  merged_really ${SL_A}; merged_really ${SL_B}; parent_kept
  git -C "$repo" merge-base --is-ancestor "$(rec ${SL_A} merge)" "$(rec ${SL_B} merge)" 2>/dev/null || say "14 was merged before 13"
}
scene_first_fails() {
  first_checking firstfails b.txt
  : >"$S/go"
  merge_call ${SL_B}
  want_rc "$EXIT_OK"
  merged_really ${SL_B}
  never_merged ${SL_A}
  case "$(rec ${SL_A} state)" in merged|stopped) say "13 is $(rec ${SL_A} state): it cannot go on through --merge" ;; esac
  commit_in ${SL_A} -a.txt; commit_in ${SL_A} d.txt; reviewed ${SL_A}
  merge_call ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
}
scene_first_is_the_drivers() {
  scene drivers ${SL_A}:- ${SL_B}:-
  held_check
  # claimed and released first: the driver then leaves 14 alone, and run.json takes its runner while nothing runs
  claim "$SESSION_TWO" ${SL_B}; want_rc "$EXIT_OK"
  T3CODE_THREAD_ID="$SESSION_TWO" sr "$ITEM" --release ${SL_B}; want_rc "$EXIT_OK"
  act ${SL_A}.1 holdfile; act ${SL_A}.2 file
  echo a.txt >"$S/file.$SL_A"
  run_claude --timeout "$SHORT_WAIT"
  claim "$SESSION_TWO" ${SL_B}; want_rc "$EXIT_OK"
  commit_in ${SL_B} c.txt; reviewed ${SL_B}
  parent_commit b.txt
  release ${SL_A}
  local i=0
  while [ ! -e "$S/inmerge" ] && [ "$i" -lt "$MAX_CALLS" ]; do run_claude --timeout "$SHORT_WAIT"; i=$((i + 1)); done
  settle test -e "$S/inmerge" || { say "no check of the merge of 13: the scene proves nothing"; return; }
  : >"$S/go"
  merge_call ${SL_B}
  want_rc "$EXIT_OK"; merged_really ${SL_B}; never_merged ${SL_A}
  want_launches ${SL_A} 1
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  want_launches ${SL_A} "$MAX_ATTEMPTS"
  want_in "the refusal handed to the worker of 13" 'the check failed on the merge' "$(cat "$S/prompt-c2" 2>/dev/null)"
}

# --- a review counts only for the head it reviewed ------------------------------------------------------------------------------
# moved_on NAME: slice 13 is built and reviewed at OLD, then committed again (NEW) with a new result.
moved_on() {
  scene "$1"
  built ${SL_A} "$SESSION_ONE" a.txt
  OLD="$(head_of ${SL_A})"
  commit_in ${SL_A} repair.txt; result_of ${SL_A}
  NEW="$(head_of ${SL_A})"
  TIP="$(parent_tip)"
}
not_merged() {   # the refusal, with the parent as it was
  want_rc "$EXIT_FAIL"; never_merged ${SL_A}
  [ "$(parent_tip)" = "$TIP" ] || say "the parent branch moved"
}
scene_old_review() {
  moved_on oldreview
  merge_call ${SL_A}; not_merged
  want_named "the reason names the reviewed head" "$OLD"; want_named "the reason names the head to merge" "$NEW"
  review_of ${SL_A} "$NEW" "$VERDICT_MERGE"
  merge_call ${SL_A}; want_rc "$EXIT_OK"; merged_really ${SL_A}
}
scene_highest_review() {   # an older review of the present head does not count when the last one is of another
  moved_on highest
  review_of ${SL_A} "$NEW" "$VERDICT_MERGE"; review_of ${SL_A} "$OLD" "$VERDICT_MERGE"
  merge_call ${SL_A}; not_merged
}
scene_no_head_line() {
  moved_on nohead
  review_of ${SL_A} - "$VERDICT_MERGE"
  merge_call ${SL_A}; not_merged
  want_in "the reason" 'Head:' "$out$err"
}
scene_short_head() {
  moved_on short
  review_of ${SL_A} "${NEW:0:$SHORT_SHA}" "$VERDICT_MERGE"
  merge_call ${SL_A}; not_merged
}
accepted() { sr_bounded "$BOUND" "$ITEM" --merge ${SL_A} --accepted 'the owner takes it' --timeout "$MERGE_WAIT"; }
scene_accepted_after_fix() {   # the owner accepts the fix made after the review
  moved_on acceptfix
  review_of ${SL_A} "$OLD" "$VERDICT_FIX"
  accepted; want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
}
scene_accepted_unrelated() {   # a review of a commit the head does not come from covers nothing
  moved_on acceptunrelated
  local other; other="$(git -C "$(wt_of ${SL_A})" commit-tree "$OLD^{tree}" -p "$OLD" -m sibling)"
  review_of ${SL_A} "$other" "$VERDICT_MERGE"
  accepted; not_merged
  want_named "the reason names the reviewed head" "$other"; want_named "the reason names the head to merge" "$NEW"
}
scene_accepted_red() {
  moved_on acceptred
  commit_in ${SL_A} broken.txt; result_of ${SL_A}
  accepted; not_merged
  want_in "the check still has to pass" "$CHECK_FAILED" "$out$err"
}
scene_accepted_no_head() {
  moved_on acceptnohead
  review_of ${SL_A} - "$VERDICT_FIX"
  accepted; not_merged
}
scene_accepted_current() {   # the acceptance still replaces the verdict
  moved_on acceptcurrent
  review_of ${SL_A} "$NEW" "$VERDICT_FIX"
  accepted; want_rc "$EXIT_OK"; merged_really ${SL_A}
}
# --- which commits after a review may merge -------------------------------------------------------------------------------------
# names_tests: the project says which files are its tests, on the main branch and on the parent.
names_tests() {
  local dir
  for dir in "$repo" "$pwt"; do
    sr_own "$dir"
    printf '{"check": "sh check.sh", "test_paths": ["%s"], "environments": {"dev": {"branch": "main"}}}\n' "$TEST_GLOB" >"$dir/agent-kit.json"
    git -C "$dir" commit -qam 'names the tests'
  done
  BASE="$(git -C "$pwt" rev-parse HEAD)"
}
# reviewed_then NAME: 13 is built and reviewed at OLD; the caller commits on, then calls later.
reviewed_then() {
  scene "$1"
  names_tests
  built ${SL_A} "$SESSION_ONE" a.txt
  OLD="$(head_of ${SL_A})"
}
later() { result_of ${SL_A}; NEW="$(head_of ${SL_A})"; TIP="$(parent_tip)"; }
refused_later() {
  later
  merge_call ${SL_A}; not_merged
  want_named "the reason names the reviewed head" "$OLD"; want_named "the reason names the head to merge" "$NEW"
}
scene_tests_after() {
  reviewed_then testsafter
  commit_in ${SL_A} "$LATE_TEST"; commit_in ${SL_A} "$SECOND_TEST"
  later
  merge_call ${SL_A}; want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
}
scene_tests_and_code() {
  reviewed_then testsandcode
  local wt; wt="$(wt_of ${SL_A})"
  sr_own "$wt"
  mkdir -p "$(dirname "$wt/$LATE_TEST")"
  echo x >"$wt/$LATE_TEST"; echo x >"$wt/repair.txt"
  git -C "$wt" add "$LATE_TEST" repair.txt; git -C "$wt" commit -qm 'a test and code'
  refused_later
}
scene_code_then_gone() {   # each commit counts, not only what is left of them
  reviewed_then codegone
  commit_in ${SL_A} repair.txt; commit_in ${SL_A} -repair.txt; commit_in ${SL_A} "$LATE_TEST"
  refused_later
}
scene_code_moved_to_tests() {
  reviewed_then codemoved
  local wt; wt="$(wt_of ${SL_A})"
  sr_own "$wt"
  mkdir -p "$(dirname "$wt/$LATE_TEST")"
  git -C "$wt" mv a.txt "$LATE_TEST"; git -C "$wt" commit -qm 'code moves into the tests'
  refused_later
}
scene_merge_after() {   # every file the merge brings is a test file, and it is still a merge commit
  reviewed_then mergeafter
  parent_commit "$SECOND_TEST"
  local wt; wt="$(wt_of ${SL_A})"
  sr_own "$wt"
  git -C "$wt" merge -q --no-ff --no-edit "$PARENT"
  refused_later
}
scene_slice_widens_tests() {   # a slice cannot name its own code a test
  reviewed_then widens
  local wt; wt="$(wt_of ${SL_A})"
  sr_own "$wt"
  printf '{"check": "sh check.sh", "test_paths": ["**"], "environments": {"dev": {"branch": "main"}}}\n' >"$wt/agent-kit.json"
  git -C "$wt" commit -qam 'everything is a test'
  commit_in ${SL_A} repair.txt
  refused_later
}
scene_no_test_paths() {
  scene notestpaths
  built ${SL_A} "$SESSION_ONE" a.txt
  OLD="$(head_of ${SL_A})"
  commit_in ${SL_A} "$LATE_TEST"
  refused_later
}
scene_review_not_ancestor() {
  reviewed_then notancestor
  local wt; wt="$(wt_of ${SL_A})"
  sr_own "$wt"
  git -C "$wt" reset -q --hard HEAD~1
  commit_in ${SL_A} "$LATE_TEST"
  refused_later
}
scene_tests_after_fix_first() {
  reviewed_then testsfixfirst
  review_of ${SL_A} "$OLD" "$VERDICT_FIX"
  commit_in ${SL_A} "$LATE_TEST"; later
  merge_call ${SL_A}; not_merged
}
scene_tests_after_red() {
  scene testsred
  names_tests
  check_sh "[ ! -f $LATE_TEST ]"
  built ${SL_A} "$SESSION_ONE" a.txt
  commit_in ${SL_A} "$LATE_TEST"; later
  merge_call ${SL_A}; not_merged
  want_in "the check still has to pass" "$CHECK_FAILED" "$out$err"
}
scene_driver_tests_after() {
  scene drivertests
  names_tests
  act ${SL_A} testsafter
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  want_launches ${SL_A} 1
}
scene_driver_accepted() {
  scene driveraccepted
  act ${SL_A} stalereview
  finish claude
  want_rc "$EXIT_STOPPED"
  accepted
  want_rc "$EXIT_USAGE"; never_merged ${SL_A}
}
# driver_review NAME ACTION: the worker says done with a review that does not count; the driver must not merge.
driver_review() {
  scene "$1"
  act ${SL_A} "$2"
  finish claude
  want_rc "$EXIT_STOPPED"; want_state ${SL_A} stopped; never_merged ${SL_A}; parent_kept
  [ "$(parent_tip)" = "$BASE" ] || say "the parent branch moved"
}
scene_driver_stale() { driver_review driverstale stalereview; }
scene_driver_no_head() { driver_review drivernohead noheadreview; want_in "the question" 'Head:' "$(rec ${SL_A} question)"; }
scene_driver_short() { driver_review drivershort shortreview; }

scenes merge_ends blocks_others answer_passes answer_fails_again reset_then_answer reset_then_merge driver_blocks \
  driver_fails_again driver_reset second_waits first_fails first_is_the_drivers old_review highest_review no_head_line \
  short_head accepted_after_fix accepted_unrelated accepted_red accepted_no_head accepted_current driver_stale driver_no_head \
  driver_short stuck_question revert_answer revert_merge revert_before_pass_read revert_reverted revert_then_reset revert_of_other \
  driver_revert driver_revert_merge tests_after tests_and_code code_then_gone code_moved_to_tests merge_after slice_widens_tests \
  no_test_paths review_not_ancestor tests_after_fix_first tests_after_red driver_tests_after driver_accepted

[ "$fails" = 0 ] && echo "slice-run-repair: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
