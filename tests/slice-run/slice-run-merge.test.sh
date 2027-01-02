#!/usr/bin/env bash
# kit/bin/slices/slice-run: merging into the parent branch (reviewed head, passed check, one at a time, conflict, failed
# check), and sessions as workers (--ready, --claim, --merge, --answer). Stubs from tests/slice-run/slice-run-lib.sh. The check
# fails on broken.txt, or when a.txt and b.txt are both there: two slices that each pass alone.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"
readonly SETTLE_NAPS=100 NAP=0.2 SESSION_ONE=thr-session-one SESSION_TWO=thr-session-two CHECKS_AFTER_CRASH=1
readonly SENT_BACK_LAUNCHES=3 MERGE_WORDS=3 NAME_ARGS=2 KILL_FLAG=-9
readonly NO_SUCH_SHA=1111111111111111111111111111111111111111
sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository

settle() { local i=0; while ! "$@" >/dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt "$SETTLE_NAPS" ] || return 1; sleep "$NAP"; done; }
# every commit on the parent's own line passes the check: a failed merge is taken out again
parent_passes() {
  local c
  for c in $(git -C "$repo" rev-list --first-parent "$PARENT"); do
    if git -C "$repo" cat-file -e "$c:broken.txt" 2>/dev/null; then say "broken.txt is on the parent branch"; return; fi
    if git -C "$repo" cat-file -e "$c:a.txt" 2>/dev/null && git -C "$repo" cat-file -e "$c:b.txt" 2>/dev/null; then say "the parent branch holds a merge whose check fails"; return; fi
  done
}
checked() { grep -cx "$1" "$S/checks.log" 2>/dev/null; }   # checked SHA: how often the project's check ran on it

# --- the plain merge ---------------------------------------------------------------------------------------------------------
scene_same_tree() {
  scene same
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  [ "$(git -C "$repo" log -1 --format=%s "$(rec ${SL_A} merge)")" = "merge: slice ${SL_A}" ] || say "merge message '$(git -C "$repo" log -1 --format=%s "$(rec ${SL_A} merge)")'"
  [ "$(git -C "$repo" rev-list --parents -n 1 "$(rec ${SL_A} merge)" | wc -w | tr -d ' ')" = "$MERGE_WORDS" ] || say "no merge commit (--no-ff)"
  [ "$(checked "$(rec ${SL_A} head)")" = 1 ] || say "the head was checked $(checked "$(rec ${SL_A} head)") times, want 1"
  [ "$(checked "$(rec ${SL_A} merge)")" = 0 ] || say "the merge has the head's tree and was checked again"
}
scene_other_tree() {
  scene other
  act ${SL_A} hold
  run_claude --timeout "$QUICK_WAIT"
  echo more >"$pwt/more.txt"; git -C "$pwt" add more.txt; git -C "$pwt" commit -qm 'other work on the parent'
  local mine; mine="$(git -C "$pwt" rev-parse HEAD)"
  release
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  git -C "$repo" merge-base --is-ancestor "$mine" "$PARENT" || say "a commit on the parent branch is gone"
  [ "$(checked "$(rec ${SL_A} merge)")" = 1 ] || say "the merged tree differs and the merge was checked $(checked "$(rec ${SL_A} merge)") times"
}

# --- never merged without a reviewed head and a passed check ----------------------------------------------------------------
refused_merge() {   # refused_merge NAME ACTION [ARGS...]: the worker says done, the driver must not merge
  local name="$1" what="$2"; shift "$NAME_ARGS"
  scene "$name"
  act ${SL_A} "$what"
  finish claude "$@"
  want_rc "$EXIT_STOPPED"; want_state ${SL_A} stopped; never_merged ${SL_A}; want_last "stopped ${SL_A} *"; parent_kept
  [ "$(git -C "$repo" rev-parse "$PARENT")" = "$BASE" ] || say "the parent branch moved"
  [ "$(launches ${SL_A})" -le $((MAX_FIXES + 1)) ] || say "$(launches ${SL_A}) sessions, want at most the first and $MAX_FIXES fixes"
}
scene_wrong_head() { refused_merge wronghead wronghead; }
scene_no_review() { refused_merge noreview noreview; [ "$(launches ${SL_A})" = $((MAX_FIXES + 1)) ] || say "no review: $(launches ${SL_A}) sessions, want $((MAX_FIXES + 1))"; }
scene_fix_first() { refused_merge fixfirst fixfirst; }
scene_last_review() { refused_merge lastreview lastfixfirst; }
scene_broken_head() { refused_merge broken broken; }
scene_loop_verdict() {
  scene loopverdict
  act ${SL_A} autoloopverdict
  finish claude --loop
  want_rc "$EXIT_OK"; merged_really ${SL_A}
}
scene_fix_t3() {   # a failed fix goes back to the same thread
  scene fixt3
  act ${SL_A} noreview
  finish t3
  want_rc "$EXIT_STOPPED"; never_merged ${SL_A}; want_launches ${SL_A} 1
  [ "$(sends ${SL_A})" = "$MAX_FIXES" ] || say "$(sends ${SL_A}) messages to the thread, want $MAX_FIXES"
}

# --- tampered records --------------------------------------------------------------------------------------------------------
scene_false_merged() {
  scene falsemerged ${SL_A}:- ${SL_B}:${SL_A}
  act ${SL_A} hold
  run_claude --timeout "$QUICK_WAIT"
  jq ".state = \"merged\" | .head = \"${NO_SUCH_SHA}\" | .merge = \"\" | .check = \"\"" "$H/slice-run/13.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/13.json"
  run_claude --timeout "$QUICK_WAIT"
  want_launches ${SL_B} 0
  [ "$rc" != "$EXIT_OK" ] || say "a record that says merged, with no merge in git, ends as all done"
  [ "$(rec ${SL_A} state)" != merged ] || say "the record still says merged"
  release
}
scene_reset_merge() {
  scene resetmerge
  finish claude
  want_rc "$EXIT_OK"
  git -C "$pwt" reset -q --hard "$BASE"
  sr "$ITEM" --status
  [ "$(rec ${SL_A} state)" != merged ] || run_claude --timeout "$QUICK_WAIT"
  if [ "$(rec ${SL_A} state)" = merged ]; then merged_really ${SL_A}; fi
}

# --- conflict and failed check -----------------------------------------------------------------------------------------------
scene_conflict() {
  scene conflict ${SL_A}:- ${SL_B}:-
  act ${SL_A} shared; act ${SL_B} shared
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; merged_really ${SL_B}; parent_kept
  [ "$(($(launches ${SL_A}) + $(launches ${SL_B})))" = ${SENT_BACK_LAUNCHES} ] || say "want one slice sent back once: $(launches ${SL_A}) and $(launches ${SL_B}) sessions"
  [ -z "$(git -C "$pwt" status --porcelain)" ] || say "the parent worktree is left dirty"
}
semantic() {   # two slices that pass alone and fail together
  act ${SL_A} file; act ${SL_B} file
  echo a.txt >"$S/file.13"; echo b.txt >"$S/file.14"
}
scene_failed_check() {
  scene failedcheck ${SL_A}:- ${SL_B}:-
  semantic
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; merged_really ${SL_B}; parent_kept; parent_passes
  [ "$(($(launches ${SL_A}) + $(launches ${SL_B})))" = ${SENT_BACK_LAUNCHES} ] || say "want one slice sent back once: $(launches ${SL_A}) and $(launches ${SL_B}) sessions"
}
scene_failed_check_t3() {
  scene failedt3 ${SL_A}:- ${SL_B}:-
  semantic
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; merged_really ${SL_B}; parent_passes
  [ "$(($(sends ${SL_A}) + $(sends ${SL_B})))" = 1 ] || say "want one message to one thread"
}

# --- a crash after the merge and before the check ----------------------------------------------------------------------------
scene_crash_in_check() {
  scene crash
  act ${SL_A} hold
  # the check kills the driver the first time it runs on a merge, then goes on
  printf "if git rev-parse -q --verify HEAD^${SECOND_PARENT} >/dev/null && [ ! -e \"%s/killed\" ]; then : >\"%s/killed\"; kill ${KILL_FLAG} \"\$(cat \"%s/driver.pid\")\"; fi\\n" "$S" "$S" "$S" >>"$pwt/check.sh"
  git -C "$pwt" commit -qam 'check kills'
  BASE="$(git -C "$pwt" rev-parse HEAD)"
  run_claude --timeout "$QUICK_WAIT"
  echo more >"$pwt/more.txt"; git -C "$pwt" add more.txt; git -C "$pwt" commit -qm 'other work on the parent'
  release
  local i=0
  while [ ! -e "$S/killed" ] && [ "$i" -lt "$MAX_CALLS" ]; do run_claude; i=$((i + 1)); done
  [ -e "$S/killed" ] || { say "no check ran on the merge"; return; }
  [ "$(rec ${SL_A} state)" != merged ] || say "merged before its check passed"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  [ "$(git -C "$repo" log --merges --format=%H "$PARENT" | grep -c .)" = 1 ] || say "the slice was merged a second time"
  [ "$(checked "$(rec ${SL_A} merge)")" -ge "$CHECKS_AFTER_CRASH" ] || say "no check of the merge"
}

# the process that checked the merge is gone and left no result: the recorded pass is read, and the run goes on
scene_lost_check() {
  scene lostcheck
  act ${SL_A} hold
  printf "if git rev-parse -q --verify HEAD^${SECOND_PARENT} >/dev/null && [ ! -e \"%s/killed\" ]; then : >\"%s/killed\"; kill ${KILL_FLAG} \"\$(cat \"%s/driver.pid\")\"; fi\\n" "$S" "$S" "$S" >>"$pwt/check.sh"
  git -C "$pwt" commit -qam 'check kills'
  BASE="$(git -C "$pwt" rev-parse HEAD)"
  run_claude --timeout "$QUICK_WAIT"
  echo more >"$pwt/more.txt"; git -C "$pwt" add more.txt; git -C "$pwt" commit -qm 'other work on the parent'
  release
  local i=0 left
  while [ ! -e "$S/killed" ] && [ "$i" -lt "$MAX_CALLS" ]; do run_claude; i=$((i + 1)); done
  left="$H/slice-run/$(rec ${SL_A} check_run)"
  settle test -s "$left.rc" || { say "the check of the merge left no result to lose"; return; }
  rm -f "$left.rc" "$left.pid"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  case "$err$out" in *'unbound variable'*) say "a lost check breaks the run" ;; esac
  [ "$(checked "$(rec ${SL_A} merge)")" = 1 ] || say "the merge had a recorded pass and was checked again"
}

# --- the parent worktree -----------------------------------------------------------------------------------------------------
scene_dirty_parent() {
  scene dirty
  act ${SL_A} hold
  run_claude --timeout "$QUICK_WAIT"
  echo stray >"$pwt/stray.txt"
  release
  finish claude
  want_rc "$EXIT_FAIL"; never_merged ${SL_A}; want_in "the reason" clean "$out$err"
  rm "$pwt/stray.txt"
  git -C "$pwt" switch -q -c elsewhere
  finish claude
  want_rc "$EXIT_FAIL"; never_merged ${SL_A}; want_in "the reason" "$PARENT" "$out$err"
  git -C "$pwt" switch -q "$PARENT"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} 1
}

# --- sessions as workers -----------------------------------------------------------------------------------------------------
claim() { local who="$1"; shift; T3CODE_THREAD_ID="$who" sr "$ITEM" --claim "$@" --parent "$PARENT" --worktree "$pwt" --mode build --snapshot "$S/snapshot"; }
work_in() {   # work_in SLICE FILE WORKTREE: what a session does in its claim: a commit, a review and a result
  sr_own "$3"
  echo "$1" >"$3/$2"; git -C "$3" add "$2"; git -C "$3" commit -qm "slice $1"
  printf 'Head: %s\nVerdict: merge\n' "$(git -C "$3" rev-parse HEAD)" >"$H/$1/review-1.md"
  printf 'Result: done\nAttempt: %s\nHead: %s\nQuestion: \n' "$(rec "$1" attempt_id)" "$(git -C "$3" rev-parse HEAD)" >"$H/$1/result.md"
}
scene_sessions() {
  scene sessions ${SL_A}:- ${SL_B}:${SL_A} ${SL_C}:- ${SL_D}:- ${SL_E}:-
  export AGENT_KIT_SLICE_T3="$tmp/bin/t3"
  sr "$ITEM" --ready --parent "$PARENT" --worktree "$pwt" --mode build --snapshot "$S/snapshot"
  want_rc "$EXIT_OK"
  grep -qxF "13	$TITLE_MARK slice 13" <<<"$out" || say "--ready lacks the line of 13: $out"
  grep -qxF "waits	14	13" <<<"$out" || say "--ready lacks 'waits 14 13': $out"
  claim "$SESSION_ONE"
  want_rc "$EXIT_OK"
  local wt; wt="$(jq -r .worktree <<<"$out" 2>/dev/null)"
  [ "$(jq -r .slice <<<"$out" 2>/dev/null)" = ${SL_A} ] || say "--claim did not take the first ready slice: $out"
  [ "$(jq -r .branch <<<"$out" 2>/dev/null)" = "$PARENT--13" ] || say "the claim's branch: $out"
  [ -n "$(jq -r .base <<<"$out" 2>/dev/null)" ] || say "the claim has no base: $out"
  [ -d "$wt" ] && [ "$(git -C "$wt" branch --show-current)" = "$PARENT--13" ] || say "the claim made no worktree on its branch"
  want_state ${SL_A} running; [ "$(rec ${SL_A} runner)" = session ] || say "runner '$(rec ${SL_A} runner)', want session"
  claim "$SESSION_ONE" ${SL_A}
  want_rc "$EXIT_OK"; [ "$(jq -r .worktree <<<"$out" 2>/dev/null)" = "$wt" ] || say "its own claim is not printed again: $out"
  claim "$SESSION_TWO" ${SL_A}
  want_rc "$EXIT_FAIL"; want_in "a claimed slice" --take-over "$out$err"
  claim "$SESSION_TWO" ${SL_B}
  want_rc "$EXIT_FAIL"; want_in "a waiting slice" ${SL_A} "$out$err"
  claim "$SESSION_TWO" ${SL_A} --take-over
  want_rc "$EXIT_OK"
  wt="$(jq -r .worktree <<<"$out" 2>/dev/null)"
  claim "$SESSION_TWO" ${SL_C}; want_rc "$EXIT_OK"
  claim "$SESSION_TWO" ${SL_D}; want_rc "$EXIT_OK"
  claim "$SESSION_TWO" ${SL_E}; want_rc "$EXIT_FAIL"
  [ "$(starts)" = 0 ] || say "a claim launched a worker"
  sr "$ITEM" --merge ${SL_A}
  [ "$rc" != "$EXIT_OK" ] || say "--merge of a slice with no commit and no review ended 0"
  never_merged ${SL_A}
  work_in ${SL_A} thirteen.txt "$wt"
  sr "$ITEM" --merge ${SL_A}
  want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
  claim "$SESSION_TWO" ${SL_A}; want_rc "$EXIT_FAIL"
  claim "$SESSION_TWO" ${SL_B}; want_rc "$EXIT_OK"
  # a session's stop: --answer only sets it running again
  jq '.state = "stopped" | .question = "which?"' "$H/slice-run/14.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/14.json"
  printf 'This one.\n' | (cd "$repo" && perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --answer ${SL_B} >"$S/answer.out" 2>&1) || say "--answer failed: $(cat "$S/answer.out")"
  want_state ${SL_B} running
  [ "$(starts)" = 0 ] && [ "$(sends ${SL_B})" = 0 ] || say "--answer of a session's slice launched or sent something"
}

scenes same_tree other_tree wrong_head no_review fix_first last_review broken_head loop_verdict fix_t3 false_merged reset_merge \
  conflict failed_check failed_check_t3 crash_in_check lost_check dirty_parent sessions

[ "$fails" = 0 ] && echo "slice-run-merge: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
