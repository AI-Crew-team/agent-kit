#!/usr/bin/env bash
# kit/bin/stages/slice-run: the order of slices, the claim before a launch, the launch with `t3` or `claude`, watching, the
# limits and the stops. Merging and the session claims are in slice-run-merge.test.sh. Every worker, `t3` and `claude` is a
# stub (tests/lib/slice-run-lib.sh). Scenes run side by side.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/slice-run-lib.sh"
readonly LONG_QUESTION_CHARS=600 QUESTION_MAX=400 QUEUE_HOLD=8 HOLDER_LEAD=1 SETTLE_NAPS=100 NAP=0.2
readonly QUEUE_LINE_RE='^[0-9]+( [0-9]+)+'
sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository

order_of() { grep -oE '^(t3 start|claude) slice=[0-9]+' "$S/calls.log" | sed 's/.*=//' | tr '\n' ' '; }
launched_before() {   # launched_before FIRST LATER: and FIRST was merged when LATER's branch was cut
  git -C "$repo" merge-base --is-ancestor "$(rec "$1" merge)" "$(rec "$2" head)" 2>/dev/null || say "slice $2 does not hold the merge of $1: it started too early"
}
settle() {   # settle COMMAND...: wait a bounded time until COMMAND succeeds
  local i=0
  while ! "$@" >/dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt "$SETTLE_NAPS" ] || return 1; sleep "$NAP"; done
}
states() { local f n=0; for f in "$H"/slice-run/[0-9]*.json; do [ "$(jq -r .state "$f" 2>/dev/null)" != "$1" ] || n=$((n + 1)); done; echo "$n"; }
no_control() { [ "$(printf '%s' "$1" | LC_ALL=C tr -d '[:cntrl:]')" = "$1" ] || say "$2 holds control characters"; }

# --- order, the claim and the launch ----------------------------------------------------------------------------------------
scene_chain() {
  scene chain 13:- 14:13 15:14
  finish t3
  want_rc "$EXIT_OK"; want_last 'all done'
  [ "$(order_of)" = "13 14 15 " ] || say "launch order '$(order_of)', want '13 14 15'"
  local s; for s in 13 14 15; do merged_really "$s"; want_launches "$s" 1; done
  launched_before 13 14; launched_before 14 15; parent_kept
  grep -qE "^13 merged thr-[0-9]+ $TITLE_MARK slice 13\$" <<<"$out" || say "no line '13 merged <thread> <title>': $out"
  # what t3 got for slice 13
  local argv prompt title attempt
  argv="$(cat "$S"/t3-*.argv 2>/dev/null)"
  for a in thread start "$repo" - --worktree --branch "$PARENT--13" --title --provider "$PROVIDER" --model "$T3_MODEL" --wait --json; do
    grep -qxF -- "$a" <<<"$argv" || say "t3 thread start has no argument '$a'"
  done
  prompt="$(cat "$(grep -lx 'Slice: 13' "$S"/prompt-* 2>/dev/null | head -n 1)" 2>/dev/null)"
  [ "$(head -n 1 <<<"$prompt")" = "$FIRST_PROMPT_LINE" ] || say "the prompt starts '$(head -n 1 <<<"$prompt")'"
  attempt="$(sed -n 's/^Attempt: //p' <<<"$prompt")"
  [[ "$attempt" =~ $ATTEMPT_RE ]] || say "attempt id '$attempt'"
  [ "$attempt" = "$(rec 13 attempt_id)" ] || say "the record's attempt_id is not the prompt's"
  for a in "Item: $ITEM" "Slice: 13" "Mode: build" "Brief: $H/13/brief.md" "Slice folder: $H/13" "Handoff folder: $H" "Parent branch: $PARENT" "Branch: $PARENT--13" "Attempt: $attempt"; do
    grep -qxF -- "$a" <<<"$prompt" || say "the prompt lacks the line '$a'"
  done
  [ "$(grep -c . <<<"$prompt")" = 10 ] || say "the first prompt has other lines than the ten: $prompt"
  ! grep -q "$TITLE_MARK" <<<"$prompt" || say "text from the tracker is in the prompt"
  title="slice 13 of #$ITEM [$attempt]"
  grep -qxF -- "$title" <<<"$argv" || say "no thread titled '$title'"
}

scene_independent() {
  scene independent 13:- 14:-
  act 13 hold; act 14 hold
  run_claude --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"; want_last 'run again'
  want_launches 13 1; want_launches 14 1; want_state 13 running; want_state 14 running
  [[ "$(rec 13 pid)" =~ ^[0-9]+$ ]] || say "no PID in the record"
  [ -n "$(rec 13 pid_start)" ] || say "no start time of the PID in the record"
  [ "$(cat "$S/cwd.13" 2>/dev/null)" = "$repo.worktrees/$(tr / - <<<"$PARENT--13")" ] || say "claude ran in '$(cat "$S/cwd.13" 2>/dev/null)'"
  grep -q "^claude slice=13 call=1 branch=$PARENT--13 loop=unset\$" "$S/calls.log" || say "branch or AGENT_KIT_LOOP of the session: $(cat "$S/calls.log")"
  local argv; argv="$(cat "$S"/claude-1.argv 2>/dev/null)"
  grep -qF 'Bash(git push*)' <<<"$argv" || say "git push is not denied"
  grep -qxF -- "$CLAUDE_DEFAULT_MODEL" <<<"$argv" || say "build mode without --model does not use the standard tier"
  release
  finish claude
  want_rc "$EXIT_OK"; merged_really 13; merged_really 14; want_launches 13 1; want_launches 14 1; parent_kept
}

scene_diamond() {
  scene diamond 13:- 14:13 15:13 16:14,15
  finish t3
  want_rc "$EXIT_OK"
  case "$(order_of)" in "13 14 15 16 " | "13 15 14 16 ") ;; *) say "launch order '$(order_of)'" ;; esac
  local s; for s in 13 14 15 16; do merged_really "$s"; want_launches "$s" 1; done
  launched_before 13 14; launched_before 13 15; launched_before 14 16; launched_before 15 16
}

scene_five() {
  scene five 13:- 14:- 15:- 16:- 17:-
  local s; for s in 13 14 15 16 17; do act "$s" hold; done
  run_claude --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"
  [ "$(starts)" = "$MAX_RUNNING" ] || say "$(starts) launches, want $MAX_RUNNING"
  [ "$(states running)" = "$MAX_RUNNING" ] || say "$(states running) records running"
  run_claude --timeout "$QUICK_WAIT"
  [ "$(starts)" = "$MAX_RUNNING" ] || say "a second call started more: $(starts)"
  release 13
  finish claude --timeout "$SHORT_WAIT"   # the others hold: the calls end with "run again"
  want_state 13 merged
  [ "$(starts)" = 4 ] || say "one slice ended, $(starts) launches, want 4"
  release
  finish claude
  want_rc "$EXIT_OK"
  for s in 13 14 15 16 17; do want_launches "$s" 1; want_state "$s" merged; done
  [ "$(sort -n "$S/atonce" | tail -n 1)" -le "$MAX_RUNNING" ] || say "$(sort -n "$S/atonce" | tail -n 1) workers at once"
}

# --- the driver is killed between the claim and the record ------------------------------------------------------------------
killed_then_done() {   # the call that was killed, then the next ones: one launch, merged
  [ -e "$S/killed" ] || say "the driver was never killed: the scene proves nothing (exit $rc)"
}
scene_kill_before_worktree() {
  scene kill_before
  KILL_AT_WORKTREE=before run_claude
  killed_then_done
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
scene_kill_after_worktree() {
  scene kill_after
  KILL_AT_WORKTREE=after run_claude
  killed_then_done
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
kill_at_start() {   # kill_at_start RUNNER
  act 13 hold
  KILL_AT_START=1 "run_$1"
  killed_then_done
  "run_$1" --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"; want_launches 13 1; want_state 13 running
  release
  finish "$1"
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
scene_kill_at_claude() { scene kill_claude; kill_at_start claude; }
scene_kill_at_t3() { scene kill_t3; kill_at_start t3; }
# The record as a kill between the claim and the launch leaves it: running, with neither a thread nor a PID.
scene_claim_only() {
  scene claim_only
  mkdir -p "$H/slice-run"
  jq -n --arg b "$PARENT--13" '{slice: "13", state: "running", mode: "build", runner: "t3", attempt: 1, attempt_id: "12-13-a1-0123abcd", branch: $b}' >"$H/slice-run/13.json"
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
  [ "$(rec 13 attempt)" = "$MAX_ATTEMPTS" ] || say "attempt $(rec 13 attempt), want the second: the first never launched"
}

# --- dead, silent and hung workers -------------------------------------------------------------------------------------------
scene_dead() {
  scene dead
  act 13.1 die
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 2; merged_really 13
  [ "$(rec 13 branch)" = "$PARENT--13--2" ] || say "the second attempt's branch is '$(rec 13 branch)'"
  grep -q '^Reason: ' "$S/prompt-c2" 2>/dev/null || say "the second prompt has no 'Reason:' line"
  ! grep -q '^Reason: ' "$S/prompt-c1" 2>/dev/null || say "the first prompt has a 'Reason:' line"
  [ "$(sed -n 's/^Attempt: //p' "$S/prompt-c1")" != "$(sed -n 's/^Attempt: //p' "$S/prompt-c2")" ] || say "both attempts have one id"
}
scene_dead_with_commit() {
  scene commitdie
  act 13.1 commitdie
  finish claude
  want_rc "$EXIT_OK"; merged_really 13
  git -C "$repo" log --format=%s "$(rec 13 head)" 2>/dev/null | grep -c '^slice 13: work' | grep -qx 2 || say "the second attempt was not cut from the first one's commits"
}
scene_twice() {
  scene twice 13:- 14:13 15:-
  act 13 die
  finish claude
  want_rc "$EXIT_STOPPED"; want_last 'stopped 13 *failed twice:*'
  want_launches 13 "$MAX_ATTEMPTS"; want_launches 14 0; want_state 13 stopped; never_merged 13; merged_really 15
}
scene_bad_result() {
  scene badresult
  act 13.1 noresult; act 13.2 otherattempt
  finish claude
  want_rc "$EXIT_STOPPED"; want_launches 13 "$MAX_ATTEMPTS"; want_state 13 stopped; never_merged 13
}
scene_hung_claude() {
  scene hung
  export AGENT_KIT_LOOP_STALL="$STALL_SHORT"
  act 13.1 hang
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 2; merged_really 13
}
scene_over_time() {
  scene overtime
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$TIMEOUT_SHORT"
  act 13 slow
  finish claude
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; want_launches 13 "$MAX_ATTEMPTS"; never_merged 13
}
scene_active() {
  scene active
  export AGENT_KIT_LOOP_STALL="$STALL_SHORT"
  act 13 slow
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
scene_queued() {   # waiting for the machine's check lock is activity
  scene queued
  export AGENT_KIT_LOOP_STALL="$STALL_SHORT"
  act 13 queued
  (source "$src/kit/bin/lib.sh"; AGENT_KIT_CHECK_LOCK='' AGENT_KIT_CHECK_LOCK_POLL=1 check_lock_run "sleep $QUEUE_HOLD") >/dev/null 2>&1 &
  local holder=$!
  sleep "$HOLDER_LEAD"
  finish claude
  wait "$holder"
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
  [[ "$(head -n 1 "$S/queue" 2>/dev/null)" =~ $QUEUE_LINE_RE ]] || say "check_lock_run wrote no '<start> <end>' line: '$(cat "$S/queue" 2>/dev/null)'"
}
scene_hung_t3() {
  scene hungt3
  export AGENT_KIT_LOOP_STALL="$STALL_SHORT"
  act 13.1 hang
  run_t3 --timeout "$CALL_WAIT"
  [ "$rc" != "$EXIT_AGAIN" ] || run_t3
  want_rc "$EXIT_INTERRUPT"; want_last 'interrupt 13 thr-*'; want_state 13 running; want_launches 13 1
  run_t3 --timeout "$QUICK_WAIT"
  want_rc "$EXIT_INTERRUPT"; want_launches 13 1
  release 13   # the caller stops the thread
  settle grep -q '"failed"' "$S"/threads/*.json
  sr "$ITEM" --interrupted 13
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 2; merged_really 13
}
scene_hung_t3_loop() {
  scene hungloop
  export AGENT_KIT_LOOP_STALL="$STALL_SHORT"
  act 13 hang
  finish t3 --loop
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; want_launches 13 1; want_last 'stopped 13 *'
  [ "$(cat "$S/marked.13" 2>/dev/null)" = 0 ] || say "--loop: the branch was not marked before the launch"
  release
}
scene_loop_claude() {
  scene loopclaude
  finish claude --loop
  want_rc "$EXIT_OK"
  grep -q '^claude slice=13 call=1 .*loop=1$' "$S/calls.log" || say "--loop: the session had no AGENT_KIT_LOOP=1"
}

# --- T3 answers that are no failure ------------------------------------------------------------------------------------------
scene_restart() {
  scene restart
  act 13 hold; t3act 13 restart
  run_t3 --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"; want_state 13 running; want_launches 13 1
  grep -q '^t3 list' "$S/calls.log" || say "exit 1 of t3 and no look at the thread list"
  release
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
scene_server_down() {
  scene down
  act 13 hold; t3act 13 lost
  run_t3 --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"; want_state 13 running; want_in "output" "T3 does not answer" "$out"
  release
  settle grep -q '"completed"' "$S"/threads/*.json
  run_t3 --timeout "$QUICK_WAIT"
  want_state 13 running; want_launches 13 1
  rm -f "$S/down"
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13
}
scene_no_thread() {
  scene nothread
  t3act 13.1 down
  run_t3 --timeout "$SHORT_WAIT"
  want_state 13 running; want_launches 13 1
  rm -f "$S/down"
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 2; merged_really 13
}
scene_ended() {
  scene ended 13:- 14:-
  t3act 13.1 ended:failed; t3act 14.1 ended:cancelled
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 2; want_launches 14 2; merged_really 13; merged_really 14
}
scene_two_threads() {
  scene twins
  t3act 13 two
  finish t3
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; want_launches 13 1
  want_in "the stopped line" thr-1 "$(last_line)"; want_in "the stopped line" thr-twin-1 "$(last_line)"
}

# --- questions, answers, the model -------------------------------------------------------------------------------------------
scene_question_t3() {
  scene question 13:- 14:13 15:-
  act 13 needsinput; t3act 13.1 waits
  finish t3
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; want_launches 14 0; merged_really 15
  want_last 'stopped 13 thr-* Which colour for 13?*'
  no_control "$(last_line)" "the question"
  local thread; thread="$(rec 13 thread)"
  [ -n "$thread" ] || say "no thread id in the record"
  printf 'Blue, please.\n' | (cd "$repo" && perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --answer 13 >"$S/answer.out" 2>&1)
  settle grep -q "^t3 send slice=13 " "$S/calls.log" || say "--answer sent nothing: $(cat "$S/answer.out")"
  grep -qF "thread=$thread " "$S/calls.log" || say "the answer went to another thread"
  want_in "the message" 'Blue, please.' "$(cat "$S"/send-* 2>/dev/null)"
  want_in "the message" "$ANSWER_SENTENCE" "$(cat "$S"/send-* 2>/dev/null)"
  finish t3
  want_rc "$EXIT_OK"; want_launches 13 1; merged_really 13; merged_really 14
}
scene_question_claude() {
  scene questionc
  act 13 needsinput
  head -c "$LONG_QUESTION_CHARS" /dev/zero | tr '\0' q >"$S/longquestion"
  finish claude
  want_rc "$EXIT_STOPPED"; want_state 13 stopped
  local q; q="$(rec 13 question)"
  [ -n "$q" ] && [ "${#q}" -le "$QUESTION_MAX" ] || say "the question has ${#q} characters, want 1 to $QUESTION_MAX"
  no_control "$q" "the question"
  [ "$(grep -c '^stopped ' <<<"$out")" = 1 ] || say "want one stopped line: $out"
  printf 'Blue, please.\n' | (cd "$repo" && perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --answer 13 >"$S/answer.out" 2>&1)
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 2; merged_really 13
  [ "$(rec 13 branch)" = "$PARENT--13" ] || say "the answer went to another branch: $(rec 13 branch)"
  want_in "answer-1.md" 'Blue, please.' "$(cat "$H/13/answer-1.md" 2>/dev/null)"
  want_in "the second prompt" answer-1.md "$(cat "$S/prompt-c2" 2>/dev/null)"
  want_in "the answer file or the prompt" "$ANSWER_SENTENCE" "$(cat "$H/13/answer-1.md" "$S/prompt-c2" 2>/dev/null)"
}
scene_blocked() {
  scene blocked
  act 13 blocked
  finish claude
  want_rc "$EXIT_STOPPED"; want_last 'stopped 13 * Which database does slice 13 use?'; want_launches 13 1; never_merged 13
}
wrong_model() {   # wrong_model RUNNER ASKED
  echo "$OTHER_MODEL" >"$S/model.13"
  finish "$1"
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; never_merged 13; want_launches 13 1
  want_in "the stopped line" "$OTHER_MODEL" "$(last_line)"; want_in "the stopped line" "$2" "$(last_line)"
}
scene_model_t3() { scene modelt3; wrong_model t3 "$T3_MODEL"; }
scene_model_claude() { scene modelclaude; wrong_model claude "$CLAUDE_DEFAULT_MODEL"; }

# --- preconditions: exit 2, nothing started ------------------------------------------------------------------------------------
refused() {   # refused LABEL WORD: the last call ended with exit 2, said WORD and started nothing
  [ "$rc" = "$EXIT_USAGE" ] || say "$1: exit $rc, want $EXIT_USAGE: $out $err"
  want_in "$1" "$2" "$out$err"
  [ "$(starts)" = 0 ] || say "$1: something was started"
}
scene_refusals() {
  scene nobrief 13:- 14:13; rm "$H/13/brief.md" "$H/14/brief.md"; run_claude
  refused "no briefs" 13/brief.md; want_in "no briefs" 14/brief.md "$out$err"
  scene xl; printf 'Size: XL (owner)\n' >"$H/item.md"; run_claude; refused "an XL" "run each child on its own"
  scene noorder; sr "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner claude --timeout "$QUICK_WAIT"; refused "no build order and no snapshot" snapshot
  scene outside 14:99; run_claude; refused "a blocker outside the file" 99
  scene noprovider; sr "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner t3 --snapshot "$S/snapshot" --timeout "$QUICK_WAIT"; refused "t3 without a provider" provider
  scene shipmodel; sr "$ITEM" --mode ship --parent "$PARENT" --worktree "$pwt" --runner claude --snapshot "$S/snapshot" --timeout "$QUICK_WAIT"; refused "ship without a model" model
}
scene_closed() {
  scene closed 14:13
  printf '13\tclosed\t-\tdone before\n' >>"$S/snapshot"
  finish claude
  want_rc "$EXIT_OK"; want_launches 14 1; want_launches 13 0
}
scene_branch_taken() {
  scene taken 13:- 14:-
  git -C "$repo" branch "$PARENT--13" main
  finish claude
  want_rc "$EXIT_STOPPED"; want_state 13 stopped; want_launches 13 0; merged_really 14
  want_in "the question" "$PARENT--13" "$(rec 13 question)"
}
scene_flags_and_status() {
  scene flags
  act 13 hold
  run_claude --timeout "$QUICK_WAIT"
  want_rc "$EXIT_AGAIN"
  sr "$ITEM" --status
  want_in "--status" "13 running" "$out"
  [ "$(starts)" = 1 ] || say "--status started something"
  run_t3 --timeout "$QUICK_WAIT"
  [ "$rc" = "$EXIT_USAGE" ] || say "flags that contradict run.json: exit $rc, want $EXIT_USAGE"
  [ "$(starts)" = 1 ] || say "a contradicting call started something"
  # a second call while one runs
  (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner claude --snapshot "$S/snapshot" --timeout "$CALL_WAIT" >"$S/first.out" 2>&1) &
  local first=$!
  settle test -e "$H/slice-run/lock"
  (cd "$repo" && perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner claude --snapshot "$S/snapshot" --timeout "$QUICK_WAIT" >"$S/second.out" 2>&1); rc=$?
  want_rc "$EXIT_USAGE"; want_in "the second call" "already running" "$(cat "$S/second.out")"
  release
  wait "$first"
  finish claude
  want_rc "$EXIT_OK"; want_launches 13 1
}
scene_build_order() {
  [ -x "$BUILD_ORDER" ] || { say "kit/bin/stages/build-order is missing (part 1)"; return; }
  scene fromplan 13:- 14:-
  printf '## Build order\n- 14 Second after 13 (needs it)\n- 13 First\n' >"$H/planning-handoff.md"
  local i=0
  while :; do
    sr "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner claude --timeout "$CALL_WAIT"
    i=$((i + 1)); [ "$rc" = "$EXIT_AGAIN" ] && [ "$i" -lt "$MAX_CALLS" ] || break
  done
  want_rc "$EXIT_OK"
  [ "$(order_of)" = "13 14 " ] || say "launch order '$(order_of)', want '13 14' from the build order"
  grep -q '^14 merged ' <<<"$(head -n 1 <<<"$out")" || say "the lines are not in the build order: $out"
}

scenes chain independent diamond five kill_before_worktree kill_after_worktree kill_at_claude kill_at_t3 claim_only \
  dead dead_with_commit twice bad_result hung_claude over_time active hung_t3 hung_t3_loop loop_claude restart server_down \
  no_thread ended two_threads question_t3 question_claude blocked model_t3 model_claude refusals closed branch_taken flags_and_status build_order
# the queue scene holds the lock of its own folder and stays alone, so that load does not stretch its wait
( scene_queued; no_violations ) 2>&1
fails=0; [ ! -f "$tmp/failed" ] || fails="$(grep -c . "$tmp/failed")"

[ "$fails" = 0 ] && echo "slice-run: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
