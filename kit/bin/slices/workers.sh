# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034  # its variables are set and read by slice-run and the other two files
# The workers of slices/slice-run: launch, watching, limits and stops. Source it.
# A record is loaded (rec_load) before a function of one slice is called.

readonly DEFAULT_T3=t3 DEFAULT_CLAUDE=claude CLAUDE_TIER=standard
readonly T3_CALL_LIMIT=60 T3_EXIT_WAITS=2
readonly WORKTREES_SUFFIX=.worktrees
readonly RESULT_FILE=result.md
readonly HEAD_RE='^[0-9a-f]{40}$'
readonly DATED_MODEL_RE='^(.*)-[0-9]{8}$'   # a model id with its release date
readonly ATTEMPT_NONCE_BYTES=4
readonly GONE_UNKNOWN=2
readonly RESULT_DONE="done" RESULT_BLOCKED=blocked RESULT_INPUT=needs-input
readonly KIND_START=start KIND_SEND=send
readonly ERR_TAIL_LINES=3
readonly WORKER_LINE='Read kit-docs/slice-worker.md in your agent config folder and follow it.'
readonly ANSWER_SENTENCE='This answers the question only. It approves no merge, push or release.'
readonly WAITS_QUESTION='the thread waits for an answer in T3 Code'
# git push is denied for a slice session: the driver merges, and nothing of a slice is pushed.
readonly -a SLICE_DENIED=('Bash(*agent-kit.json*)' 'Edit(**/agent-kit.json)' 'Write(**/agent-kit.json)' 'Bash(git push*)')
# The session ids of other tools, which a worker must not inherit, and the guards of the calling session.
readonly -a FOREIGN_VARS=(AGENT_KIT_MERGE_WORD AGENT_KIT_PUSH_GUARD CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID GROK_SESSION_ID T3CODE_THREAD_ID CLAUDE_CODE_SESSION_ID)
# The first thing a launched command does: write its session leader's PID and start time, so that a driver killed before it
# recorded them finds them. Then the folder, then the command.
# shellcheck disable=SC2016
readonly EXEC_WRAP='printf "%s\n%s\n" "$PPID" "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$PPID" | sed "s/^ *//; s/ *$//")" >"$1.tmp" && mv -f "$1.tmp" "$1"; cd "$2" || exit; shift 2; exec "$@"'

now_epoch() { date +%s; }
run_path() { printf '%s/%s.%s' "$STATE" "$R_run" "$1"; }   # run_path SUFFIX: a file of the current session
slice_folder() { printf '%s/%s' "$H" "$1"; }
branch_tip() { git rev-parse --verify --quiet "$LIB_HEADS_PREFIX$1^{commit}"; }
worktree_of() {   # worktree_of BRANCH: the folder that has it checked out
  git worktree list --porcelain | B="$LIB_HEADS_PREFIX$1" awk '/^worktree / { p = substr($0, length("worktree ") + 1) } $0 == "branch " ENVIRON["B"] { print p; exit }'
}
worktree_path() { printf '%s%s/%s' "$MAIN" "$WORKTREES_SUFFIX" "${1//\//-}"; }
# ensure_worktree BRANCH FROM: the folder of the branch, made (cut from FROM when the branch is new) when there is none.
ensure_worktree() {
  local path
  path="$(worktree_of "$1")"
  [ -z "$path" ] || { printf '%s' "$path"; return 0; }
  path="$(worktree_path "$1")"
  mkdir -p "$(dirname "$path")" || return 1
  if branch_tip "$1" >/dev/null; then git worktree add -q "$path" "$1" >"$tmp/wt.out" 2>&1
  else git worktree add -q -b "$1" "$path" "$2" >"$tmp/wt.out" 2>&1; fi || return 1
  printf '%s' "$path"
}
new_attempt_id() { printf '%s-%s-a%s-%s' "$n" "$1" "$2" "$(od -An -N"$ATTEMPT_NONCE_BYTES" -tx1 /dev/urandom | tr -d ' \n')"; }
t3_call() { perl -e 'alarm shift; exec @ARGV' "$T3_CALL_LIMIT" "${AGENT_KIT_SLICE_T3:-$DEFAULT_T3}" "$@"; }
t3_list() {   # the threads of the project as one JSON array; fails when T3 does not answer
  local out
  out="$(t3_call thread list --project "$MAIN" --json 2>/dev/null </dev/null)" || return 1
  jq -c 'if type == "object" then .threads // [] else . end | select(type == "array")' <<<"$out" 2>/dev/null | grep . || return 1
}
threads_of_attempt() { jq -r --arg a "$R_attempt_id" '.[] | select((.title // "") | contains($a)) | .threadId' <<<"$1"; }

claude_model() {
  if [ -n "$MODEL" ]; then printf '%s' "$MODEL"; else "$(kit_tool tier)" "$CLAUDE_TIER" --tool claude 2>/dev/null; fi
}
# model_matches ASKED GOT: the same id, or an id of the family asked for, or the asked id with its release date.
model_matches() {
  local got="${2%\[*\]}" asked="${1%\[*\]}"
  [ "$got" = "$asked" ] && return 0
  if [[ "$asked" =~ ^[a-z]+$ ]] && [[ "$got" == "claude-$asked-"* || "$got" == "$asked-"* ]]; then return 0; fi
  [[ "$got" =~ $DATED_MODEL_RE ]] && [ "${BASH_REMATCH[1]}" = "$asked" ]
}
# wrong_model ID ASKED GOT: stops the slice when the session ran on another model.
wrong_model() {
  [ -n "$2" ] && [ -n "$3" ] && ! model_matches "$2" "$3" || return 1
  stop_slice "$1" "the session ran on the model $3, not on $2"
}

# --- the prompt and the launch ----------------------------------------------------------------------------------------------
worker_lines() {   # worker_lines ID: the fixed lines of a worker's prompt, and nothing from the tracker
  printf '%s\n' "$WORKER_LINE" "Item: $n" "Slice: $1" "Mode: $R_mode" "Brief: $(slice_folder "$1")/$BRIEF_FILE" \
    "Slice folder: $(slice_folder "$1")" "Handoff folder: $H" "Parent branch: $PARENT" "Branch: $R_branch" "Attempt: $R_attempt_id"
}

# launch ID: the session of R_run, from its .prompt. R_kind is start (a new thread or session) or send (a message to the thread).
launch() {
  local id="$1" prompt wt="" v
  prompt="$(run_path prompt)"
  local -a cmd=() stdin=()
  if [ "$R_runner" = "$RUNNER_CLAUDE" ]; then
    wt="$(ensure_worktree "$R_branch" "$R_from")" || { stop_slice "$id" "cannot make the worktree for $R_branch: $(head -n 1 "$tmp/wt.out")"; return 0; }
    v="$(new_session_id)"
    write_file "$(run_path sid)" "$v" || die "cannot write $(run_path sid)"
    note_start "$MAIN" "$ROLE_BUILD" "$n" "$v"
    claude_argv "$(cat "$prompt")" "$(claude_model)" "$v" "$STAGE_TOOLS" "$STRICT_YES" "" "${SLICE_DENIED[@]}"
    cmd=(env)
    for v in "${FOREIGN_VARS[@]}"; do cmd+=(-u "$v"); done
    [ "$LOOP" != 1 ] || cmd+=(AGENT_KIT_LOOP=1)
    cmd+=(AGENT_KIT_TOOL=claude CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 "${AGENT_KIT_SLICE_CLAUDE:-$DEFAULT_CLAUDE}" "${CLAUDE_ARGV[@]}")
  else
    stdin=(--stdin "$prompt")
    cmd=("${AGENT_KIT_SLICE_T3:-$DEFAULT_T3}" thread)
    if [ "$R_kind" = "$KIND_SEND" ]; then cmd+=(send "$R_thread" - --wait --json)
    else
      [ "$LOOP" != 1 ] || "$here/loop-branch" add "$R_branch" >/dev/null 2>&1 || { stop_slice "$id" "cannot mark $R_branch for the loop"; return 0; }
      cmd+=(start "$MAIN" - --worktree "$R_from" --branch "$R_branch" --title "slice $id of #$n [$R_attempt_id]" --provider "$PROVIDER" --model "$MODEL" --wait --json)
    fi
  fi
  rm -f "$(run_path pid)"
  : >"$STATE/$id.mark"
  launch_detached ${stdin[@]+"${stdin[@]}"} "$(run_path out)" "$(run_path err)" "$(run_path rc)" \
    bash -c "$EXEC_WRAP" "$TOOL-exec" "$(run_path pid)" "${wt:-$MAIN}" "${cmd[@]}"
  rec_set "$id" pid "$LAUNCHED_PID" pid_start "$LAUNCHED_START"
}

# new_session ID KIND RUN TEXT [KEY VALUE]...: records the claim of a session before it is launched. The prompt is on disk
# before the record names the run, and one write records it with the pairs given, so a driver killed anywhere in here leaves
# either no claim or one the next call can launch.
readonly SESSION_ARGS=4
new_session() {
  local id="$1" kind="$2" run="$3" text="$4"
  shift "$SESSION_ARGS"
  write_file "$STATE/$run.prompt" "$text" || die "cannot write $STATE/$run.prompt"
  rm -f "${STATE:?}/${run:?}.pid" "${STATE:?}/${run:?}.rc"   # of an earlier launch under the same run
  rec_set "$id" "$@" state "$ST_RUNNING" run "$run" kind "$kind" started_epoch "$(now_epoch)" last_epoch "$(now_epoch)" \
    pid "" pid_start "" interrupt "" failed "" follow "" question "" tip "$(branch_tip "$R_branch")"
  launch "$id"
}
# set_aside_result ID TAG: the result of the session before must not count for the next one.
set_aside_result() {
  local file
  file="$(slice_folder "$1")/$RESULT_FILE"
  [ ! -f "$file" ] || mv -f "$file" "${file%.md}-$2.md"
}

attempt_branch() { if [ "$2" -eq 1 ]; then printf '%s--%s' "$PARENT" "$1"; else printf '%s--%s--%s' "$PARENT" "$1" "$2"; fi; }
# answer_lines ID: every answer the owner gave the slice, for a worker that did not hear them.
answer_lines() {
  local file number numbers=""
  for file in "$(slice_folder "$1")"/answer-[0-9]*.md; do
    number="${file##*/answer-}"; number="${number%.md}"
    [[ "$number" =~ $WHOLE_RE ]] && [ -f "$file" ] && numbers="$numbers$number
"
  done
  [ -n "$numbers" ] || return 0
  for number in $(sort -n <<<"$numbers"); do printf 'Answer: %s/answer-%s.md\n' "$(slice_folder "$1")" "$number"; done
  printf '%s\n' "$ANSWER_SENTENCE"
}

# start_attempt ID ATTEMPT FROM REASON: claim, then launch. The branch must be new.
start_attempt() {
  local id="$1" attempt="$2" branch aid text answers why=""
  branch="$(attempt_branch "$id" "$attempt")"
  if ! git check-ref-format --branch "$branch" >/dev/null 2>&1; then why="git refuses the branch name $branch"
  elif branch_tip "$branch" >/dev/null; then why="the branch $branch already exists and no record explains it: rename or delete it, then --answer $id goes on"; fi
  if [ -n "$why" ]; then
    # no attempt_id: nothing of this attempt was ever started, and the branch is not the slice's
    rec_set "$id" slice "$id" mode "$MODE" runner "$RUNNER" attempt "$attempt" attempt_id "" branch "$branch" from "$3" thread "" pid ""
    stop_slice "$id" "$why"; return 0
  fi
  aid="$(new_attempt_id "$id" "$attempt")"
  R_mode="$MODE" R_branch="$branch" R_attempt_id="$aid"
  set_aside_result "$id" "$aid"
  text="$(worker_lines "$id")"
  [ -z "$4" ] || text="$text
Reason: $4"
  answers=""
  [ "$attempt" -eq 1 ] || answers="$(answer_lines "$id")"
  [ -z "$answers" ] || text="$text
$answers"
  new_session "$id" "$KIND_START" "$aid" "$text" slice "$id" mode "$MODE" runner "$RUNNER" attempt "$attempt" attempt_id "$aid" \
    branch "$branch" from "$3" started "$(date -u "+$LIB_LOOP_STAMP")" thread "" head "" before "" merge "" check "" check_of "" reason "$4"
}
# restart_attempt ID: a new attempt for an answered slice that had no session to tell. Its own commits are kept.
restart_attempt() {
  local id="$1" attempt=$((R_attempt + 1)) from="${R_from:-$PARENT}"
  branch_tip "$from" >/dev/null || from="$PARENT"
  if [ -n "$R_attempt_id" ]; then
    if branch_tip "$R_branch" >/dev/null; then
      [ -z "$(git rev-list -n 1 "$LIB_HEADS_PREFIX$PARENT..$LIB_HEADS_PREFIX$R_branch" 2>/dev/null)" ] || from="$R_branch"
    else "$here/loop-branch" remove "$R_branch" >/dev/null 2>&1; fi
  fi
  while branch_tip "$(attempt_branch "$id" "$attempt")" >/dev/null; do attempt=$((attempt + 1)); done
  start_attempt "$id" "$attempt" "$from" ""
}
# A record that is ready was halted (it has a run: its attempt goes on, and does not count again) or answered with no
# session to tell (no run: the next attempt).
start_slice() {
  if rec_load "$1" && [ "$R_state" = "$ST_READY" ]; then
    if [ -n "$R_run" ]; then resume_halted "$1"; else restart_attempt "$1"; fi
    return
  fi
  start_attempt "$1" 1 "$PARENT" ""
}
resume_halted() {
  local id="$1" text
  set_aside_result "$id" "$R_run.halted"
  text="$(cat "$(run_path prompt)")"
  if [ "$R_runner" != "$RUNNER" ]; then
    [ "$RUNNER" != "$RUNNER_T3" ] || free_branch "$id"
    rec_set "$id" runner "$RUNNER" kind "$KIND_START" thread ""
  fi
  new_session "$id" "$R_kind" "$R_run" "$text"
}
# free_branch ID: `t3 thread start` makes the branch of its thread. A branch with no work of its own is dropped, so that the
# thread gets the same name; one with commits or files stays, and the thread's branch is cut from it.
free_branch() {
  local id="$1" wt
  branch_tip "$R_branch" >/dev/null || return 0
  if [ -z "$(git rev-list -n 1 "$LIB_HEADS_PREFIX$R_from..$LIB_HEADS_PREFIX$R_branch" 2>/dev/null)" ]; then
    wt="$(worktree_of "$R_branch")"
    if { [ -z "$wt" ] || git worktree remove "$wt" >/dev/null 2>&1; } && git branch -q -D "$R_branch" >/dev/null 2>&1; then return 0; fi
  fi
  rec_set "$id" from "$R_branch" branch "$R_branch--$RUNNER_T3"
}

# claude_stopped ID: a person stopped the claude session of the slice from Lanify: exit 0, and the slice is taken care of.
# A result that already says done for this attempt counts. Else the slice stops, and is never replaced.
claude_stopped() {
  local file
  [ "$R_runner" = "$RUNNER_CLAUDE" ] && note_stopped "$(cat "$(run_path sid)" 2>/dev/null)" || return 1
  file="$(slice_folder "$1")/$RESULT_FILE"
  if [ "$(result_line Attempt "$file")" = "$R_attempt_id" ] && [ "$(head -n 1 "$file" 2>/dev/null)" = "Result: $RESULT_DONE" ] &&
     [[ "$(result_line Head "$file")" =~ $HEAD_RE ]]; then read_result "$1"
  else stop_slice "$1" "$PERSON_STOPPED_QUESTION"; fi
}

# fail_slice ID REASON: one replacement, only after the old session is known to be over; a second failure stops the slice.
fail_slice() {
  local id="$1" reason from="$PARENT"
  reason="$(clean_text "$2")"
  if [ "${R_attempt:-1}" -ge "$MAX_ATTEMPTS" ]; then stop_slice "$id" "failed twice: $reason"; return 0; fi
  if branch_tip "$R_branch" >/dev/null; then
    [ -z "$(git rev-list -n 1 "$LIB_HEADS_PREFIX$PARENT..$LIB_HEADS_PREFIX$R_branch" 2>/dev/null)" ] || from="$R_branch"
  else "$here/loop-branch" remove "$R_branch" >/dev/null 2>&1; fi
  start_attempt "$id" $((${R_attempt:-1} + 1)) "$from" "$reason"
}

# --- watching ----------------------------------------------------------------------------------------------------------------
pid_alive() { [ -n "$R_pid" ] && [ -n "$R_pid_start" ] && [ "$(proc_start "$R_pid")" = "$R_pid_start" ]; }
adopt_pid() {   # adopt_pid ID: a launch whose driver died before it recorded the PID
  local pid="" start=""
  [ -z "$R_pid" ] && [ -s "$(run_path pid)" ] || return 0
  { IFS= read -r pid; IFS= read -r start; } <"$(run_path pid)"
  rec_set "$1" pid "$pid" pid_start "$start"
}

watch() {
  local id="$1"
  [ "$R_runner" != "$RUNNER_SESSION" ] || return 0
  if [ -n "$R_failed" ]; then fail_slice "$id" "$R_failed"; return 0; fi
  [ -n "$R_run" ] || R_run="$R_attempt_id"
  adopt_pid "$id"
  if [ -n "$R_follow" ]; then follow_list "$id"; return 0; fi
  if [ -s "$(run_path rc)" ]; then ended "$id"; return 0; fi
  if pid_alive; then check_limits "$id"; return 0; fi
  if [ -n "$R_pid" ]; then
    if [ -s "$(run_path rc)" ]; then ended "$id"
    elif [ "$R_runner" = "$RUNNER_CLAUDE" ]; then claude_stopped "$id" || fail_slice "$id" "the session ended without an exit code"
    else follow_list "$id"; fi
    return 0
  fi
  # A claim with no process: killed between claim and launch.
  if [ "$R_runner" = "$RUNNER_CLAUDE" ] || [ "$R_kind" = "$KIND_SEND" ]; then launch "$id"; else launch_unlisted "$id"; fi
}
# launch_unlisted ID: a claimed thread is started unless T3 Code already lists one of its attempt. A claim with no prompt
# cannot be started and is read from the list. While T3 does not answer the claim stays as it is.
launch_unlisted() {
  local list
  [ -f "$(run_path prompt)" ] || { follow_list "$1"; return 0; }
  list="$(t3_list)" || { T3_DOWN=1; return 0; }
  if [ -z "$(threads_of_attempt "$list")" ]; then launch "$1"; else follow_list "$1"; fi
}

# ended ID: the process of the session wrote its exit code.
ended() {
  local id="$1" code out ran list thread entry
  code="$(cat "$(run_path rc)")"; out="$(run_path out)"
  if [ "$R_runner" = "$RUNNER_CLAUDE" ]; then
    ! claude_stopped "$id" || return 0
    if [ "$code" != 0 ]; then fail_slice "$id" "the session exited with code $code: $(tail -n "$ERR_TAIL_LINES" "$(run_path err)" 2>/dev/null | tr '\n' ' ')"; return 0; fi
    if [ "$(jq -rs '[.[] | objects | select(.type == "result" or has("is_error"))] | last | .is_error // false' "$out" 2>/dev/null)" = true ]; then
      fail_slice "$id" "the session reported an error: $(jq -rs '[.[] | objects | select(.type == "result")] | last | .result // ""' "$out" 2>/dev/null)"; return 0
    fi
    ran="$(jq -rs '([.[] | objects | select(.type == "system" and .subtype == "init") | .model // empty] | first)
      // ([.[] | objects | select(.type == "result") | .modelUsage // {} | keys] | last | if length == 1 then .[0] else empty end) // empty' "$out" 2>/dev/null)"
    wrong_model "$id" "$(claude_model)" "$ran" || read_result "$id"
    return 0
  fi
  thread="$(jq -r 'objects | .threadId // empty' "$out" 2>/dev/null | tail -n 1)"
  [ -z "$thread" ] || rec_set "$id" thread "$thread"
  case "$code" in
    0|"$T3_EXIT_WAITS")
      if [ "$code" != 0 ] && [ -z "$R_thread" ]; then follow_list "$id"; return 0; fi
      list="$(t3_list)" || { T3_DOWN=1; return 0; }
      entry="$(jq -c --arg t "$R_thread" 'first(.[] | select(.threadId == $t))' <<<"$list")"
      ! still_pending "$id" "$entry" || return 0
      if [ "$code" != 0 ]; then thread_waits "$id"
      else wrong_model "$id" "$MODEL" "$(thread_model "$entry")" || read_result "$id"; fi ;;
    *) follow_list "$id" ;;   # a crash or a restart of T3 Code: the thread may well go on
  esac
}

# follow_list ID: the state of the thread from the thread list, for a session whose process says nothing.
follow_list() {
  local id="$1" list matches entry status
  list="$(t3_list)" || { T3_DOWN=1; [ "$R_follow" = list ] || rec_set "$id" follow list; return 0; }
  matches="$(threads_of_attempt "$list")"
  if [ -z "$matches" ]; then
    if [ -n "$R_thread" ]; then fail_slice "$id" "T3 Code no longer lists the thread"
    else fail_slice "$id" "the thread was never started: $(tail -n 1 "$(run_path err)" 2>/dev/null)"; fi
    return 0
  fi
  if [ "$(grep -c . <<<"$matches")" -gt 1 ]; then
    stop_slice "$id" "more than one thread holds the attempt $R_attempt_id: $(tr '\n' ' ' <<<"$matches")"
    return 0
  fi
  [ "$R_thread" = "$matches" ] || rec_set "$id" thread "$matches"
  [ "$R_follow" = list ] || rec_set "$id" follow list
  entry="$(jq -c --arg t "$matches" 'first(.[] | select(.threadId == $t))' <<<"$list")"
  ! still_pending "$id" "$entry" || return 0
  status="$(jq -r '.status // ""' <<<"$entry")"
  [ "$(jq -r '.waitingForInput == true' <<<"$entry")" != true ] || status=waiting
  case "$status" in
    waiting) thread_waits "$id" ;;
    completed) wrong_model "$id" "$MODEL" "$(thread_model "$entry")" || read_result "$id" ;;
    failed|interrupted|cancelled) fail_slice "$id" "the thread ended as $status" ;;
    *) check_limits "$id" ;;
  esac
}

thread_model() { jq -r '.model // empty' <<<"$1"; }
# still_pending ID ENTRY: a turn that ended with a background task running is not the end of the thread's work; a finished
# result.md of this attempt is. Returns 1 when the list entry says nothing of the kind; else it has dealt with the slice.
still_pending() {
  [ -n "$2" ] && jq -e '(.status == "completed" or .status == "waiting") and .waitingForInput != true
    and ((.pendingBackgroundTasks // []) | length > 0)' <<<"$2" >/dev/null 2>&1 || return 1
  if [ "$(result_line Attempt "$(slice_folder "$1")/$RESULT_FILE")" = "$R_attempt_id" ]; then
    wrong_model "$1" "$MODEL" "$(thread_model "$2")" || read_result "$1"
  else
    [ "$R_follow" = list ] || rec_set "$1" follow list
    check_limits "$1"
  fi
}

# result_line KEY FILE: the value of the first `KEY: ` line.
result_line() { sed -n "s/^$1: //p" "$2" 2>/dev/null | head -n 1; }
thread_waits() {
  local file question=""
  file="$(slice_folder "$1")/$RESULT_FILE"
  [ "$(result_line Attempt "$file")" != "$R_attempt_id" ] || question="$(result_line Question "$file")"
  stop_slice "$1" "${question:-$WAITS_QUESTION}"
}

# read_result ID: what the worker says of its own end. Done goes on to the merge; a question stops the slice.
read_result() {
  local id="$1" file word head question
  file="$(slice_folder "$id")/$RESULT_FILE"
  [ -f "$file" ] || { fail_slice "$id" "the session wrote no $RESULT_FILE"; return 0; }
  word="$(head -n 1 "$file" | sed -n 's/^Result: //p')"
  [ "$(result_line Attempt "$file")" = "$R_attempt_id" ] || { fail_slice "$id" "$RESULT_FILE is of another attempt"; return 0; }
  head="$(result_line Head "$file")"; question="$(result_line Question "$file")"
  case "$word" in
    "$RESULT_DONE")
      [[ "$head" =~ $HEAD_RE ]] || { fail_slice "$id" "$RESULT_FILE has no full Head"; return 0; }
      rec_set "$id" state "$ST_CHECKING" head "$head" check_of "" follow "" interrupt "" ;;
    "$RESULT_BLOCKED"|"$RESULT_INPUT") stop_slice "$id" "${question:-the worker is $word and asked nothing}" ;;
    *) fail_slice "$id" "$RESULT_FILE has no 'Result: done|blocked|needs-input' first line" ;;
  esac
}

# --- limits ------------------------------------------------------------------------------------------------------------------
# queued_seconds GITDIR FROM TO: the seconds between FROM and TO that a check in that worktree waited for the machine's lock.
queued_seconds() {
  local pid began ended sum=0 from
  [ -f "$1/$LIB_QUEUE_NAME" ] || { echo 0; return; }
  while read -r pid began ended; do
    if [ -z "$ended" ]; then kill -0 "$pid" 2>/dev/null || continue; ended="$3"; fi
    from="$began"; [ "$from" -ge "$2" ] || from="$2"
    [ "$ended" -le "$3" ] || ended="$3"
    [ "$ended" -le "$from" ] || sum=$((sum + ended - from))
  done < <(awk -v began="$QUEUE_COL_BEGAN" -v ended="$QUEUE_COL_ENDED" 'NF >= began { k = $1 " " $began; if (!(k in seen)) { seen[k] = ""; order[++n] = k } if (NF >= ended) seen[k] = $ended }
    END { for (i = 1; i <= n; i++) print order[i], seen[order[i]] }' "$1/$LIB_QUEUE_NAME")
  echo "$sum"
}

check_limits() {
  local id="$1" now tip wt gitdir="" why="" idle age list found
  now="$(now_epoch)"
  tip="$(branch_tip "$R_branch")"
  if [ "$tip" != "$R_tip" ] || [ -n "$(find "$(slice_folder "$id")" "$(run_path out)" "$(run_path err)" -type f -newer "$STATE/$id.mark" 2>/dev/null | head -n 1)" ]; then
    : >"$STATE/$id.mark"
    rec_set "$id" tip "$tip" last_epoch "$now"
  fi
  wt="$(worktree_of "$R_branch")"
  [ -z "$wt" ] || gitdir="$(git -C "$wt" rev-parse --absolute-git-dir 2>/dev/null)"
  age=$((now - R_started_epoch - $(queued_seconds "$gitdir" "$R_started_epoch" "$now")))
  idle=$((now - R_last_epoch - $(queued_seconds "$gitdir" "$R_last_epoch" "$now")))
  if [ "$age" -ge "$STAGE_TIMEOUT" ]; then why="the session ran past $STAGE_TIMEOUT seconds"
  elif [ "$idle" -ge "$STALL" ]; then why="nothing changed for $STALL seconds"; fi
  if [ -z "$why" ]; then [ -z "$R_interrupt" ] || rec_set "$id" interrupt ""; return 0; fi
  if [ "$R_runner" = "$RUNNER_CLAUDE" ]; then
    end_note
    kill_tree "$R_pid" "$R_pid_start"
    claude_stopped "$id" || fail_slice "$id" "$why and was stopped"
    return 0
  fi
  if [ -z "$R_thread" ]; then
    list="$(t3_list)" || { T3_DOWN=1; return 0; }
    found="$(threads_of_attempt "$list" | head -n 1)"
    [ -z "$found" ] || rec_set "$id" thread "$found"
  fi
  if [ "$LOOP" = 1 ]; then stop_slice "$id" "$why: stop the thread ${R_thread:-of the attempt $R_attempt_id} and say how to go on"; return 0; fi
  rec_set "$id" interrupt "$why"
  INTERRUPTS="${INTERRUPTS}interrupt $id ${R_thread:--}
"
}

# end_note: the driver ends the claude session of the loaded record, unless a person already did.
end_note() {
  local sid
  sid="$(cat "$(run_path sid)" 2>/dev/null)"
  note_stopped "$sid" || note_end_failed "$MAIN" "$sid"
}

# --- halt ----------------------------------------------------------------------------------------------------------------------
# halt_slices: stops the claude workers and leaves them ready. A thread cannot be stopped from here, so it is only named.
halt_slices() {
  local id list found
  for id in "${IDS[@]}"; do
    rec_load "$id" && [ "$R_state" = "$ST_RUNNING" ] || continue
    [ -n "$R_run" ] || R_run="$R_attempt_id"
    case "$R_runner" in
      "$RUNNER_CLAUDE") halt_claude "$id" ;;
      "$RUNNER_T3")
        found="$R_thread"
        if [ -z "$found" ] && list="$(t3_list)"; then found="$(threads_of_attempt "$list" | head -n 1)"; fi
        echo "interrupt $id ${found:--}" ;;
    esac
  done
  exit "$EXIT_OK"
}
halt_claude() {
  [ ! -s "$(run_path rc)" ] || return 0   # it ended on its own: the next call reads its result
  if [ -z "$R_pid" ]; then
    [ -s "$(run_path pid)" ] || sleep "$LOCK_SETTLE"   # the launch may not have written its PID yet
    adopt_pid "$1"
  fi
  end_note
  kill_tree "$R_pid" "$R_pid_start"
  claude_stopped "$1" || rec_set "$1" state "$ST_READY" pid "" pid_start "" interrupt "" follow "" failed ""
}

# --- questions, interrupts ------------------------------------------------------------------------------------------------------
# resume ID TAG MESSAGE EXTRA: the worker of the slice goes on. A thread gets MESSAGE; a new claude session on the same branch
# gets the worker's lines and EXTRA.
resume() {
  local id="$1" text="$3"
  set_aside_result "$id" "$2"
  if [ "$R_runner" = "$RUNNER_CLAUDE" ]; then text="$(worker_lines "$id")
$4"
  elif [ -z "$R_thread" ]; then stop_slice "$id" "there is no thread to send to: $text"; return 0; fi
  new_session "$id" "$KIND_SEND" "$R_attempt_id.$2" "$text"
}

# no_session ID: there is nobody to send an answer to: the slice never had a session, or T3 Code no longer lists its thread.
# A list that cannot be read proves nothing, so the thread counts as there.
no_session() {
  local list
  [ "$R_runner" != "$RUNNER_CLAUDE" ] || { [ -z "$R_pid" ]; return; }
  [ -n "$R_thread" ] || return 0
  list="$(t3_list)" || return 1
  [ -z "$(jq -r --arg t "$R_thread" '.[] | select(.threadId == $t) | .threadId' <<<"$list")" ]
}

answer() {
  local id="$1" text k file
  rec_load "$id" || die_usage "no record of slice $id"
  [ "$R_state" = "$ST_STOPPED" ] || die "slice $id is $R_state, not $ST_STOPPED"
  text="$(cat)"
  [ -n "$text" ] || die_usage "--answer reads the answer on stdin"
  k=$((${R_answers:-0} + 1))
  text="$text

$ANSWER_SENTENCE"
  file="$(slice_folder "$id")/answer-$k.md"
  [ "$R_runner" = "$RUNNER_SESSION" ] || write_file "$file" "$text" || die "cannot write $file"
  if on_parent "$R_merge"; then
    # the worker has nothing to do: the owner repaired the parent, or wants the check run again
    rec_set "$id" state "$ST_CHECKING" check_of "$CHECK_REPAIR" check_run "" question "" answers "$k"
  else
    [ -z "$R_merge" ] || forget_merge "$id"
    if [ "$R_runner" = "$RUNNER_SESSION" ]; then
      rec_set "$id" state "$ST_RUNNING" question "" answers "$k"
    elif no_session "$id"; then
      rec_set "$id" state "$ST_READY" run "" question "" thread "" pid "" pid_start "" answers "$k"
    else
      rec_set "$id" answers "$k"
      resume "$id" "a$k" "$text" "Answer: $file
$ANSWER_SENTENCE"
    fi
  fi
  echo "$TOOL: slice $id goes on with the answer"
}

interrupted() {
  local id="$1"
  rec_load "$id" || die_usage "no record of slice $id"
  [ "$R_state" = "$ST_RUNNING" ] && [ "$R_runner" = "$RUNNER_T3" ] || die "slice $id is $R_state ($R_runner): only a running thread can be interrupted"
  adopt_pid "$id"
  kill_tree "$R_pid" "$R_pid_start"
  rec_set "$id" failed "${R_interrupt:-interrupted by the caller}" interrupt ""
  echo "$TOOL: slice $id is failed; the next call replaces it"
}
