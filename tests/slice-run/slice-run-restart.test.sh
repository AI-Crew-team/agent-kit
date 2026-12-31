#!/usr/bin/env bash
# kit/bin/slices/slice-run, how a worker goes on: a T3 Code thread with a background task still running is not over, every
# stopped slice goes on through --answer, a replacement is told the owner's answers, and a driver killed in the start of an
# attempt starts that same attempt. Stubs from tests/slice-run/slice-run-lib.sh.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"
sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository

readonly STALL_PENDING=6 WAIT_NEEDS_INPUT=2 NEVER_STARTED='never started' NOT_LISTED='no longer lists' NO_WORKTREE='cannot make the worktree'
readonly ANSWER_TEXT='Blue, please.' LATE_ANSWER=10 SECOND_ANSWER=2 LAST_CALL=4 THIRD_ATTEMPT=3
readonly SLICE_DOC="$src/kit/docs/slice-worker.md"
# the writes of the driver in one start: the kit's configuration, the claim, the prompt, the session id (claude), the PID
readonly -a CLAUDE_WRITES=(1 2 3 4 5) T3_WRITES=(1 2 3 4) CLAUDE_AGAIN=(1 2 3 4) T3_AGAIN=(1 2 3)

# `mv` on PATH: kills the driver right after its KILL_AT_WRITE-th write of a state file. With KILL_ATTEMPT only the writes
# while the record of slice 13 names that attempt count.
REAL_MV="$(type -P mv)"; export REAL_MV
cat >"$tmp/bin/mv" <<'MV'
#!/usr/bin/env bash
"$REAL_MV" "$@" || exit
[ -n "${KILL_AT_WRITE:-}" ] && [ ! -e "$SCENE/killed" ] || exit 0
last="${!#}"
case "$last" in *.pid) exit 0 ;; */slice-run/*) ;; *) exit 0 ;; esac
[ -z "${KILL_ATTEMPT:-}" ] || [ "$(jq -r .attempt "${last%/*}/13.json" 2>/dev/null)" = "$KILL_ATTEMPT" ] || exit 0
n=1; [ ! -f "$SCENE/writes" ] || n=$(($(cat "$SCENE/writes") + 1)); echo "$n" >"$SCENE/writes"
if [ "$n" -ge "$KILL_AT_WRITE" ]; then : >"$SCENE/killed"; kill -9 "$(cat "$SCENE/driver.pid")" 2>/dev/null; fi
exit 0
MV
chmod +x "$tmp/bin/mv"

no_question() { [ -z "$(rec ${SL_A} question)" ] || say "a question: $(rec ${SL_A} question)"; }

# --- a thread with work still running is not over ------------------------------------------------------------------------------
pending_runs() {   # pending_runs STATUS EXIT: the --wait process ends with EXIT while a background task runs
  scene "pend_$1_$2"
  t3act ${SL_A}.1 "pend:$1:$2"
  run_t3 --timeout "$SHORT_WAIT"
  run_t3 --timeout "$SHORT_WAIT"
  want_rc "$EXIT_AGAIN"; want_state ${SL_A} running; want_launches ${SL_A} 1; no_question
  release
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} 1
  [ "$(sends ${SL_A})" = 0 ] || say "something was sent to the thread"
}
scene_list_completed() { pending_runs completed 1; }
scene_list_waiting() { pending_runs waiting 1; }
scene_exit_completed() { pending_runs completed 0; }
scene_exit_waiting() { pending_runs waiting 0; }
scene_needs_completed() { pending_runs completed "$WAIT_NEEDS_INPUT"; }
scene_needs_waiting() { pending_runs waiting "$WAIT_NEEDS_INPUT"; }

result_counts() {   # result_counts STATUS EXIT: a result.md of this attempt is there, so it is read although a task runs
  scene "res_$1_$2"
  t3act ${SL_A}.1 "pendres:$1:$2"
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} 1
}
scene_result_list_completed() { result_counts completed 1; }
scene_result_list_waiting() { result_counts waiting 1; }
scene_result_exit_completed() { result_counts completed 0; }
scene_result_needs_waiting() { result_counts waiting "$WAIT_NEEDS_INPUT"; }

scene_waits_for_input() {   # a thread that asks is a question, whatever else runs
  scene asks
  t3act ${SL_A}.1 pendinput:completed:1
  finish t3
  want_rc "$EXIT_STOPPED"; want_state ${SL_A} stopped; want_launches ${SL_A} 1
}
nothing_pending() {   # nothing_pending null|empty EXIT: as before, a thread that ended without result.md is replaced
  scene "none_$1_$2"
  t3act ${SL_A}.1 "nopend:$1:$2"
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} "$MAX_ATTEMPTS"
}
scene_null_pending() { nothing_pending null 1; }
scene_empty_pending() { nothing_pending empty 0; }

over_the_limit() {   # over_the_limit EXIT: a pending thread is running, so the limits hold for it
  scene "limit_$1"
  export AGENT_KIT_LOOP_STALL="$STALL_PENDING"
  t3act ${SL_A}.1 "pend:completed:$1"
  finish t3
  want_rc "$EXIT_INTERRUPT"; want_last "interrupt ${SL_A} thr-*"; want_state ${SL_A} running; want_launches ${SL_A} 1
  release
}
scene_limit_list() { over_the_limit 1; }
scene_limit_exit() { over_the_limit 0; }

# --- every stopped slice goes on through --answer -------------------------------------------------------------------------------
answer_file() { printf '%s/%s/answer-%s.md' "$H" ${SL_A} "$1"; }
want_answer_lines() {   # want_answer_lines PROMPTFILE K...: one `Answer:` line for each, in this order, then the sentence once
  local file="$1" k want="" got
  shift
  [ -f "$file" ] || { say "no prompt ${file##*/}"; return; }
  for k in "$@"; do want="${want}Answer: $(answer_file "$k")
"; done
  got="$(grep '^Answer: ' "$file")"
  [ "$got" = "${want%?}" ] || say "Answer lines of ${file##*/}: '$(tr '\n' ' ' <<<"$got")', want those of $*"
  [ "$(grep -cF -- "$ANSWER_SENTENCE" "$file")" = 1 ] || say "${file##*/} holds the answer sentence $(grep -cF -- "$ANSWER_SENTENCE" "$file") times, want 1"
  [ "$(grep -nF -- "$ANSWER_SENTENCE" "$file" | head -n 1 | cut -d: -f1)" -gt "$(grep -n '^Answer: ' "$file" | tail -n 1 | cut -d: -f1)" ] 2>/dev/null ||
    say "${file##*/}: the sentence does not follow the Answer lines"
}
answered() { answer_to ${SL_A} "$ANSWER_TEXT"; want_rc "$EXIT_OK"; }
t3_prompt() { grep -lx "Attempt: $(rec ${SL_A} attempt_id)" "$S"/prompt-[0-9]* 2>/dev/null | head -n 1; }
stopped_with() { want_rc "$EXIT_STOPPED"; want_state ${SL_A} stopped; want_in "the question" "$1" "$(rec ${SL_A} question)"; }

never_started() {   # never_started NAME: both attempts start no thread
  scene "$1"
  t3act ${SL_A}.1 gone; t3act ${SL_A}.2 gone
  finish t3
  stopped_with "$NEVER_STARTED"
}
scene_never_started() {
  never_started never
  answered
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} "$THIRD_ATTEMPT"
  [ "$(rec ${SL_A} attempt)" = "$THIRD_ATTEMPT" ] || say "attempt $(rec ${SL_A} attempt), want $THIRD_ATTEMPT"
  want_answer_lines "$(t3_prompt)" 1
  want_in "answer-1.md" "$ANSWER_TEXT" "$(cat "$(answer_file 1)" 2>/dev/null)"
}
scene_never_started_still() {   # the cause is still there: it stops again, after one more attempt and no second
  never_started neverstill
  rm -f "$S/t3/${SL_A}.1" "$S/t3/${SL_A}.2"; t3act ${SL_A} gone
  answered
  finish t3
  stopped_with "$NEVER_STARTED"; want_launches ${SL_A} "$THIRD_ATTEMPT"
}
scene_never_started_other_runner() {
  never_started neverclaude
  answered
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  [ "$(rec ${SL_A} runner)" = claude ] || say "runner '$(rec ${SL_A} runner)', want that of the next call"
  want_answer_lines "$S/prompt-c1" 1
}
scene_never_started_other_model() {
  never_started nevermodel
  answered
  finish t3 --model "$OTHER_MODEL"
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  grep -qxF -- "$OTHER_MODEL" "$(grep -lx start "$S"/t3-*.argv | sort -V | tail -n 1)" 2>/dev/null || say "the new thread did not get the next call's model"
}
scene_thread_gone() {
  scene gone
  t3act ${SL_A}.1 vanish; t3act ${SL_A}.2 vanish
  finish t3
  stopped_with "$NOT_LISTED"
  answered
  finish t3
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} "$THIRD_ATTEMPT"
  [ "$(sends ${SL_A})" = 0 ] || say "the answer was sent to a thread that is gone"
  want_answer_lines "$(t3_prompt)" 1
}
branch_taken() {   # branch_taken NAME: the branch of the first attempt exists
  scene "$1"
  git -C "$repo" branch "$PARENT--${SL_A}" main
  finish claude
  stopped_with "$PARENT--${SL_A}"; want_in "the stop message says how to go on" --answer "$(rec ${SL_A} question)"
  want_launches ${SL_A} 0
}
scene_branch_repaired() {
  branch_taken repaired
  git -C "$repo" branch -q -D "$PARENT--${SL_A}"
  answered
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} 1
  want_answer_lines "$S/prompt-c1" 1
}
# The contract leaves open whether the next attempt stops on the old branch or takes a free name: the taken branch stays
# untouched either way, and the call does not leave the slice where no call can move it.
scene_branch_still_there() {
  branch_taken still
  local tip; tip="$(git -C "$repo" rev-parse "$PARENT--${SL_A}")"
  answered
  finish claude
  [ "$(git -C "$repo" rev-parse --verify --quiet "$PARENT--${SL_A}")" = "$tip" ] || say "the branch that was there changed"
  if [ "$rc" = "$EXIT_STOPPED" ]; then
    want_in "the question" "$PARENT--${SL_A}" "$(rec ${SL_A} question)"; want_launches ${SL_A} 0
  else
    want_rc "$EXIT_OK"; merged_really ${SL_A}
    [ "$(rec ${SL_A} branch)" != "$PARENT--${SL_A}" ] || say "the worker ran on the branch that was there"
  fi
}
no_worktree() {   # no_worktree NAME: the folder of the worktrees cannot be written
  scene "$1"
  sr_own "$repo.worktrees"
  chmod a-w "$repo.worktrees"
  [ ! -w "$repo.worktrees" ] || say "the folder stays writable (root?): the scene proves nothing"
  finish claude
  stopped_with "$NO_WORKTREE"
}
scene_worktree_repaired() {
  no_worktree wtrepaired
  chmod u+w "$repo.worktrees"
  answered
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} 1
  want_answer_lines "$S/prompt-c1" 1
}
scene_worktree_still() {
  no_worktree wtstill
  answered
  finish claude
  stopped_with "$NO_WORKTREE"; want_launches ${SL_A} 0
  chmod u+w "$repo.worktrees"
}

# --- a replacement is told every answer ------------------------------------------------------------------------------------------
scene_replacement_answers() {
  scene answers
  act ${SL_A}.1 ask; act ${SL_A}.2 ask; act ${SL_A}.3 die
  finish claude; want_rc "$EXIT_STOPPED"
  answered
  finish claude; want_rc "$EXIT_STOPPED"
  answered
  echo 'A later answer.' >"$(answer_file "$LATE_ANSWER")"
  finish claude
  want_rc "$EXIT_OK"; merged_really ${SL_A}; want_launches ${SL_A} "$LAST_CALL"
  want_answer_lines "$S/prompt-c$LAST_CALL" 1 "$SECOND_ANSWER" "$LATE_ANSWER"
}
scene_worker_doc() { S="$tmp/workerdoc"; grep -q 'Answer:' "$SLICE_DOC" || say "slice-worker.md does not say what 'Answer:' lines are"; }

# --- a driver killed in the start of an attempt --------------------------------------------------------------------------------
killed_at() {   # killed_at RUNNER WRITE ATTEMPT: the first call dies after that write, the next ones finish the same attempt
  local runner="$1"
  KILL_AT_WRITE="$2" "run_$runner"
  [ -e "$S/killed" ] || say "the driver was never killed: the scene proves nothing (exit $rc)"
  finish "$runner"
  want_rc "$EXIT_OK"; merged_really ${SL_A}
  [ "$(rec ${SL_A} attempt)" = "$3" ] || say "attempt $(rec ${SL_A} attempt), want $3"
}
first_start() { scene "kill_$1_$2"; killed_at "$1" "$2" 1; want_launches ${SL_A} 1; }
again_claude() { scene "again_claude_$1"; act ${SL_A}.1 die; export KILL_ATTEMPT="$MAX_ATTEMPTS"; killed_at claude "$1" "$MAX_ATTEMPTS"; want_launches ${SL_A} "$MAX_ATTEMPTS"; }
again_t3() { scene "again_t3_$1"; t3act ${SL_A}.1 ended:failed; export KILL_ATTEMPT="$MAX_ATTEMPTS"; killed_at t3 "$1" "$MAX_ATTEMPTS"; want_launches ${SL_A} "$MAX_ATTEMPTS"; }

kills=()
for w in "${CLAUDE_WRITES[@]}"; do eval "scene_kc$w() { first_start claude $w; }"; kills+=("kc$w"); done
for w in "${T3_WRITES[@]}"; do eval "scene_kt$w() { first_start t3 $w; }"; kills+=("kt$w"); done
for w in "${CLAUDE_AGAIN[@]}"; do eval "scene_ac$w() { again_claude $w; }"; kills+=("ac$w"); done
for w in "${T3_AGAIN[@]}"; do eval "scene_at$w() { again_t3 $w; }"; kills+=("at$w"); done

scenes list_completed list_waiting exit_completed exit_waiting needs_completed needs_waiting result_list_completed \
  result_list_waiting result_exit_completed result_needs_waiting waits_for_input null_pending empty_pending limit_list limit_exit
scenes never_started never_started_still never_started_other_runner never_started_other_model thread_gone branch_repaired \
  branch_still_there worktree_repaired worktree_still replacement_answers worker_doc
scenes "${kills[@]}"

[ "$fails" = 0 ] && echo "slice-run-restart: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
