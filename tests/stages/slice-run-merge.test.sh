#!/usr/bin/env bash
# kit/bin/stages/slice-run: merging into the parent branch (reviewed head, passed check, one at a time, conflict, failed
# check), and sessions as workers (--ready, --claim, --merge, --answer). Stubs from tests/lib/slice-run-lib.sh. The check
# fails on broken.txt, or when a.txt and b.txt are both there: two slices that each pass alone.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/slice-run-lib.sh"
readonly SETTLE_NAPS=100 NAP=0.2 SESSION_ONE=thr-session-one SESSION_TWO=thr-session-two CHECKS_AFTER_CRASH=1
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
  want_rc "$EXIT_OK"; merged_really 13; parent_kept
  [ "$(git -C "$repo" log -1 --format=%s "$(rec 13 merge)")" = "merge: slice 13" ] || say "merge message '$(git -C "$repo" log -1 --format=%s "$(rec 13 merge)")'"
  [ "$(git -C "$repo" rev-list --parents -n 1 "$(rec 13 merge)" | wc -w | tr -d ' ')" = 3 ] || say "no merge commit (--no-ff)"
  [ "$(checked "$(rec 13 head)")" = 1 ] || say "the head was checked $(checked "$(rec 13 head)") times, want 1"
  [ "$(checked "$(rec 13 merge)")" = 0 ] || say "the merge has the head's tree and was checked again"
}
scene_other_tree() {
  scene other
  act 13 hold
  run_claude --timeout "$QUICK_WAIT"
  echo more >"$pwt/more.txt"; git -C "$pwt" add more.txt; git -C "$pwt" commit -qm 'other work on the parent'
  local mine; mine="$(git -C "$pwt" rev-parse HEAD)"
  release
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; parent_kept
  git -C "$repo" merge-base --is-ancestor "$mine" "$PARENT" || say "a commit on the parent branch is gone"
  [ "$(checked "$(rec 13 merge)")" = 1 ] || say "the merged tree differs and the merge was checked $(checked "$(rec 13 merge)") times"
}

# --- never merged without a reviewed head and a passed check ----------------------------------------------------------------
refused_merge() {   # refused_merge NAME ACTION [ARGS...]: the worker says done, the driver must not merge
  local name="$1" what="$2"; shift 2
  scene "$name"
  act 13 "$what"
  finish claude "$@"
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; never_merged 13; want_last 'stopped 13 *'; parent_kept
  [ "$(git -C "$repo" rev-parse "$PARENT")" = "$BASE" ] || say "the parent branch moved"
  [ "$(launches 13)" -le $((MAX_FIXES + 1)) ] || say "$(launches 13) sessions, want at most the first and $MAX_FIXES fixes"
}
scene_wrong_head() { refused_merge wronghead wronghead; }
scene_no_review() { refused_merge noreview noreview; [ "$(launches 13)" = $((MAX_FIXES + 1)) ] || say "no review: $(launches 13) sessions, want $((MAX_FIXES + 1))"; }
scene_fix_first() { refused_merge fixfirst fixfirst; }
scene_last_review() { refused_merge lastreview lastfixfirst; }
scene_broken_head() { refused_merge broken broken; }
scene_loop_verdict() {
  scene loopverdict
  act 13 autoloopverdict
  finish claude --loop
  want_rc "$EXIT_OK"; merged_really 13
}
scene_fix_t3() {   # a failed fix goes back to the same thread
  scene fixt3
  act 13 noreview
  finish t3
  want_rc "$EXIT_STOPPED"; never_merged 13; want_launches 13 1
  [ "$(sends 13)" = "$MAX_FIXES" ] || say "$(sends 13) messages to the thread, want $MAX_FIXES"
}

# --- tampered records --------------------------------------------------------------------------------------------------------
scene_false_merged() {
  scene falsemerged 13:- 14:13
  act 13 hold
  run_claude --timeout "$QUICK_WAIT"
  jq '.state = "merged" | .head = "1111111111111111111111111111111111111111" | .merge = "" | .check = ""' "$H/slice-run/13.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/13.json"
  run_claude --timeout "$QUICK_WAIT"
  want_launches 14 0
  [ "$rc" != "$EXIT_OK" ] || say "a record that says merged, with no merge in git, ends as all done"
  [ "$(rec 13 state)" != merged ] || say "the record still says merged"
  release
}
scene_reset_merge() {
  scene resetmerge
  finish claude
  want_rc "$EXIT_OK"
  git -C "$pwt" reset -q --hard "$BASE"
  sr "$ITEM" --status
  [ "$(rec 13 state)" != merged ] || run_claude --timeout "$QUICK_WAIT"
  if [ "$(rec 13 state)" = merged ]; then merged_really 13; fi
}

# --- conflict and failed check -----------------------------------------------------------------------------------------------
scene_conflict() {
  scene conflict 13:- 14:-
  act 13 shared; act 14 shared
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; merged_really 14; parent_kept
  [ "$(($(launches 13) + $(launches 14)))" = 3 ] || say "want one slice sent back once: $(launches 13) and $(launches 14) sessions"
  [ -z "$(git -C "$pwt" status --porcelain)" ] || say "the parent worktree is left dirty"
}
semantic() {   # two slices that pass alone and fail together
  act 13 file; act 14 file
  echo a.txt >"$S/file.13"; echo b.txt >"$S/file.14"
}
scene_failed_check() {
  scene failedcheck 13:- 14:-
  semantic
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; merged_really 14; parent_kept; parent_passes
  [ "$(($(launches 13) + $(launches 14)))" = 3 ] || say "want one slice sent back once: $(launches 13) and $(launches 14) sessions"
}
scene_failed_check_t3() {
  scene failedt3 13:- 14:-
  semantic
  finish t3
  want_rc "$EXIT_OK"; merged_really 13; merged_really 14; parent_passes
  [ "$(($(sends 13) + $(sends 14)))" = 1 ] || say "want one message to one thread"
}

# --- a crash after the merge and before the check ----------------------------------------------------------------------------
scene_crash_in_check() {
  scene crash
  act 13 hold
  # the check kills the driver the first time it runs on a merge, then goes on
  printf 'if git rev-parse -q --verify HEAD^2 >/dev/null && [ ! -e "%s/killed" ]; then : >"%s/killed"; kill -9 "$(cat "%s/driver.pid")"; fi\n' "$S" "$S" "$S" >>"$pwt/check.sh"
  git -C "$pwt" commit -qam 'check kills'
  BASE="$(git -C "$pwt" rev-parse HEAD)"
  run_claude --timeout "$QUICK_WAIT"
  echo more >"$pwt/more.txt"; git -C "$pwt" add more.txt; git -C "$pwt" commit -qm 'other work on the parent'
  release
  local i=0
  while [ ! -e "$S/killed" ] && [ "$i" -lt "$MAX_CALLS" ]; do run_claude; i=$((i + 1)); done
  [ -e "$S/killed" ] || { say "no check ran on the merge"; return; }
  [ "$(rec 13 state)" != merged ] || say "merged before its check passed"
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; parent_kept
  [ "$(git -C "$repo" log --merges --format=%H "$PARENT" | grep -c .)" = 1 ] || say "the slice was merged a second time"
  [ "$(checked "$(rec 13 merge)")" -ge "$CHECKS_AFTER_CRASH" ] || say "no check of the merge"
}

# --- the parent worktree -----------------------------------------------------------------------------------------------------
scene_dirty_parent() {
  scene dirty
  act 13 hold
  run_claude --timeout "$QUICK_WAIT"
  echo stray >"$pwt/stray.txt"
  release
  finish claude
  want_rc "$EXIT_FAIL"; never_merged 13; want_in "the reason" clean "$out$err"
  rm "$pwt/stray.txt"
  git -C "$pwt" switch -q -c elsewhere
  finish claude
  want_rc "$EXIT_FAIL"; never_merged 13; want_in "the reason" "$PARENT" "$out$err"
  git -C "$pwt" switch -q "$PARENT"
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; want_launches 13 1
}

# --- sessions as workers -----------------------------------------------------------------------------------------------------
claim() { local who="$1"; shift; T3CODE_THREAD_ID="$who" sr "$ITEM" --claim "$@" --parent "$PARENT" --worktree "$pwt" --mode build --snapshot "$S/snapshot"; }
work_in() {   # work_in SLICE FILE WORKTREE: what a session does in its claim: a commit, a review and a result
  sr_own "$3"
  echo "$1" >"$3/$2"; git -C "$3" add "$2"; git -C "$3" commit -qm "slice $1"
  printf 'Verdict: merge\n' >"$H/$1/review-1.md"
  printf 'Result: done\nAttempt: %s\nHead: %s\nQuestion: \n' "$(rec "$1" attempt_id)" "$(git -C "$3" rev-parse HEAD)" >"$H/$1/result.md"
}
scene_sessions() {
  scene sessions 13:- 14:13 15:- 16:- 17:-
  export AGENT_KIT_SLICE_T3="$tmp/bin/t3"
  sr "$ITEM" --ready --parent "$PARENT" --worktree "$pwt" --mode build --snapshot "$S/snapshot"
  want_rc "$EXIT_OK"
  grep -qxF "13	$TITLE_MARK slice 13" <<<"$out" || say "--ready lacks the line of 13: $out"
  grep -qxF "waits	14	13" <<<"$out" || say "--ready lacks 'waits 14 13': $out"
  claim "$SESSION_ONE"
  want_rc "$EXIT_OK"
  local wt; wt="$(jq -r .worktree <<<"$out" 2>/dev/null)"
  [ "$(jq -r .slice <<<"$out" 2>/dev/null)" = 13 ] || say "--claim did not take the first ready slice: $out"
  [ "$(jq -r .branch <<<"$out" 2>/dev/null)" = "$PARENT--13" ] || say "the claim's branch: $out"
  [ -n "$(jq -r .base <<<"$out" 2>/dev/null)" ] || say "the claim has no base: $out"
  [ -d "$wt" ] && [ "$(git -C "$wt" branch --show-current)" = "$PARENT--13" ] || say "the claim made no worktree on its branch"
  want_state 13 running; [ "$(rec 13 runner)" = session ] || say "runner '$(rec 13 runner)', want session"
  claim "$SESSION_ONE" 13
  want_rc "$EXIT_OK"; [ "$(jq -r .worktree <<<"$out" 2>/dev/null)" = "$wt" ] || say "its own claim is not printed again: $out"
  claim "$SESSION_TWO" 13
  want_rc "$EXIT_FAIL"; want_in "a claimed slice" --take-over "$out$err"
  claim "$SESSION_TWO" 14
  want_rc "$EXIT_FAIL"; want_in "a waiting slice" 13 "$out$err"
  claim "$SESSION_TWO" 13 --take-over
  want_rc "$EXIT_OK"
  wt="$(jq -r .worktree <<<"$out" 2>/dev/null)"
  claim "$SESSION_TWO" 15; want_rc "$EXIT_OK"
  claim "$SESSION_TWO" 16; want_rc "$EXIT_OK"
  claim "$SESSION_TWO" 17; want_rc "$EXIT_FAIL"
  [ "$(starts)" = 0 ] || say "a claim launched a worker"
  sr "$ITEM" --merge 13
  [ "$rc" != "$EXIT_OK" ] || say "--merge of a slice with no commit and no review ended 0"
  never_merged 13
  work_in 13 thirteen.txt "$wt"
  sr "$ITEM" --merge 13
  want_rc "$EXIT_OK"; merged_really 13; parent_kept
  claim "$SESSION_TWO" 13; want_rc "$EXIT_FAIL"
  claim "$SESSION_TWO" 14; want_rc "$EXIT_OK"
  # a session's stop: --answer only sets it running again
  jq '.state = "stopped" | .question = "which?"' "$H/slice-run/14.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/14.json"
  printf 'This one.\n' | (cd "$repo" && perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --answer 14 >"$S/answer.out" 2>&1) || say "--answer failed: $(cat "$S/answer.out")"
  want_state 14 running
  [ "$(starts)" = 0 ] && [ "$(sends 14)" = 0 ] || say "--answer of a session's slice launched or sent something"
}

scenes same_tree other_tree wrong_head no_review fix_first last_review broken_head loop_verdict fix_t3 false_merged reset_merge \
  conflict failed_check failed_check_t3 crash_in_check dirty_parent sessions

[ "$fails" = 0 ] && echo "slice-run-merge: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
