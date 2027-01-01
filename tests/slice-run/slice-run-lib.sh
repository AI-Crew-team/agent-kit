# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # the suites that source this file read these; src, fails and tmp are shared with them
# Fixtures for the slice-run suites: a made-up project, a stub worker, a stub `t3` and a stub `claude`. Source it after
# tests/lib/lib.sh. No real tool, host or model is reached. A scene is a folder; what a worker does is one word in
# $S/act/<slice>.<call> (else $S/act/<slice>, else ok). Every stub call is one line in $S/calls.log.
#
# Actions: ok | hold (wait for $S/release or $S/release.<slice>) | hang | slow (writes for a while) | queued (waits for the
# check lock) | die | commitdie | noresult | otherattempt | wronghead | noreview | fixfirst | lastfixfirst | autoloopverdict
# | broken (the check fails on the head) | file (writes $S/file.<slice>) | shared (writes shared.txt) | blocked | needsinput
# | stalereview | testsafter (a test file committed after the review) | shortreview | noheadreview | holdfile (hold, then file) | ask (asks on every call)
# Stub t3 only, in $S/t3/<slice>.<call> (else $S/t3/<slice>): restart | gone | lost | down | ended:<status> | two | waits
# | vanish (the thread is named, then no longer listed) | pend:<status>:<exit> (the turn ends with a background task running;
# the worker goes on at $S/release) | pendres:<status>:<exit> (the worker ended, a task still runs) | pendinput:<status>:<exit>
# (as pend, and the thread waits for input) | nopend:<null|empty>:<exit> (completed, nothing pending)
# A second call for a slice with `shared` or `file` repairs: it takes the parent branch in and removes what clashes.
readonly SR="$src/kit/bin/slices/slice-run"
readonly BUILD_ORDER="$src/kit/bin/slices/build-order"
readonly LOOP_BRANCH="$src/kit/bin/slices/loop-branch"
readonly ITEM=12 PARENT=feature/12-x HANDOFF_NAME=12-x
readonly PROVIDER=claudeAgent T3_MODEL=model-under-test OTHER_MODEL=claude-haiku-9 CLAUDE_DEFAULT_MODEL=sonnet
readonly EXIT_OK=0 EXIT_FAIL=1 EXIT_USAGE=2 EXIT_AGAIN=3 EXIT_INTERRUPT=4 EXIT_STOPPED=5
readonly MAX_RUNNING=3 MAX_FIXES=2 MAX_ATTEMPTS=2
readonly CALL_WAIT=8 SHORT_WAIT=3 QUICK_WAIT=1 MAX_CALLS=8 POLL=0.2
# upper limits only, never waited out by a passing scene: a loaded machine must not turn a slow stub into a failure
# Far above any real run, also on a loaded Mac (two suites took five times as long at load 175): reached only by a hang.
readonly WAIT_LIMIT=600 CALL_ALARM=180
readonly LONG_LIMIT=300 STALL_SHORT=3 TIMEOUT_SHORT=4
readonly ATTEMPT_RE='^12-[0-9]+-a[12]-[0-9a-f]{8}$' SHA_RE='^[0-9a-f]{40}$'
readonly ANSWER_SENTENCE='This answers the question only. It approves no merge, push or release.'
readonly FIRST_PROMPT_LINE='Read kit-docs/slice-worker.md in your agent config folder and follow it.'
readonly TITLE_MARK=Zorblax
readonly SL_A=13 SL_B=14 SL_C=15 SL_D=16 SL_E=17   # the slices of the scenes
readonly ERR_CHARS=300 SECOND_PARENT=2

sr_missing() {   # red until the driver exists: one line, not one per check
  [ -x "$SR" ] || { echo "  kit/bin/slices/slice-run is missing or not executable"; exit 1; }
}

# Every git call and every write of a suite stays inside its temp folder: a folder read from a failed call is empty, and
# `git -C ""` or `cd ""` would then act on the checkout the suite runs from.
sr_own() {   # sr_own FOLDER: end the scene, with one line, unless FOLDER is inside this run's temp folder
  local real="" name="${S:-suite}"
  [ -z "$1" ] || real="$(cd "$1" 2>/dev/null && pwd -P)"
  if [ -n "$tmp" ]; then case "$real/" in "$tmp"/*) return 0 ;; esac; fi
  echo "  ${name##*/}: refused git or a write in '$1': not a folder inside the test's temp folder" >&9
  echo x >>"$tmp/failed"
  exit 1
}
git() {
  local dir="$PWD"
  [ "${1:-}" != -C ] || dir="${2:-}"
  sr_own "$dir"
  command git "$@"
}

sr_setup() {
  tmp="$(mktemp -d)" || exit 1
  tmp="$(cd "$tmp" && pwd -P)"
  exec 9>&2   # sr_own's line gets out of a call whose own stderr is thrown away
  export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=t@example.invalid
  unset AGENT_KIT_PROJECT T3CODE_THREAD_ID CLAUDE_CONFIG_DIR
  local v; for v in $(env | sed -n 's/=.*//;/^AGENT_KIT_LOOP_/p;/^AGENT_KIT_SLICE_/p'); do unset "$v"; done
  mkdir -p "$HOME" "$tmp/bin"
  : >"$tmp/pids"
  REAL_GIT="$(type -P git)"; export REAL_GIT
  export SR_SRC="$src"
  write_stubs
  trap sr_cleanup EXIT
}

# Only processes a stub of this run recorded, and only while their command line still names this run's folder.
sr_cleanup() {
  local p
  touch "$tmp"/*/release 2>/dev/null
  while read -r p; do
    case "$(ps -p "$p" -o command= 2>/dev/null)" in *"$tmp"*) kill "$p" 2>/dev/null ;; esac
  done <"$tmp/pids"
  rm -rf "$tmp" 2>/dev/null
}

write_stubs() {
  cat >"$tmp/bin/worker" <<'WORKER'
#!/usr/bin/env bash
# worker SCENE SLICE ATTEMPT SLICEDIR PARENT CALL, run in the slice's worktree. Exit 0 ended, 1 died.
S="$1" slice="$2" attempt="$3" dir="$4" parent="$5" call="$6"
here="$(pwd -P)"
case "${S:+$here}" in
  "${S%/*}"/*) ;;
  *) echo "stub worker: not in the test's temp folder: $here" >>"$S/violations"; exit 1 ;;
esac
readonly NAP=0.2 HOLD_NAPS=1500 SLOW_STEPS=24 SLOW_NAP=1 KEPT=30
echo "$$" >>"$S/../pids"
if [ -f "$S/active.$slice" ] && kill -0 "$(cat "$S/active.$slice")" 2>/dev/null; then echo "two workers on $slice" >>"$S/violations"; fi
echo "$$" >"$S/active.$slice"
n=0; for f in "$S"/active.*; do kill -0 "$(cat "$f")" 2>/dev/null && n=$((n + 1)); done; echo "$n" >>"$S/atonce"
trap 'rm -f "$S/active.$slice"' EXIT
trap 'exit 1' TERM
act=ok
for f in "$S/act/$slice.$call" "$S/act/$slice"; do [ -f "$f" ] && { act="$(cat "$f")"; break; }; done
mkdir -p "$dir"
commit() { git add -A && git commit -qm "slice $slice: $1"; }
review() {   # review VERDICT [HEAD]: the next review-N.md of the slice folder, of HEAD (default: the present one)
  local k=1; while [ -e "$dir/review-$k.md" ]; do k=$((k + 1)); done
  printf 'Review\n\nHead: %s\n\n%s\n' "${2:-$(git rev-parse HEAD)}" "$1" >"$dir/review-$k.md"
}
result() {   # result WORD [HEAD] [ATTEMPT] [QUESTION]
  printf 'Result: %s\nAttempt: %s\nHead: %s\nQuestion: %s\n' "$1" "${3:-$attempt}" "${2:-$(git rev-parse HEAD)}" "${4:-}" >"$dir/result.tmp"
  mv "$dir/result.tmp" "$dir/result.md"
}
work() { echo "$slice $call" >>"slice-$slice.txt"; commit work; }
done_well() { review 'Verdict: merge'; result done; }
hold() { local i=0; while [ ! -e "$S/release" ] && [ ! -e "$S/release.$slice" ] && [ "$i" -lt "$HOLD_NAPS" ]; do sleep "$NAP"; i=$((i + 1)); done; }
# A repair: take the parent in, never rebase; then remove what clashed with it.
if [ "$call" -gt 1 ] && { [ "$act" = shared ] || [ "$act" = file ]; }; then
  git merge -q --no-edit "$parent" >/dev/null 2>&1 || { echo "both" >shared.txt; commit "merge parent"; }
  [ "$act" != file ] || git rm -q -- "$(cat "$S/file.$slice")"
  echo repaired >>"repair-$slice.txt"; commit repair; done_well; exit 0
fi
case "$act" in
  ok) work; done_well ;;
  hold) hold; work; done_well ;;
  hang) hold; exit 1 ;;
  slow) i=0; while [ "$i" -lt "$SLOW_STEPS" ]; do date >"$dir/progress-$i"; sleep "$SLOW_NAP"; i=$((i + 1)); done; work; done_well ;;
  queued) ( source "$SR_SRC/kit/bin/lib.sh"; AGENT_KIT_CHECK_LOCK='' AGENT_KIT_CHECK_LOCK_POLL=1 check_lock_run true ) >/dev/null 2>&1
          cp "$(git rev-parse --absolute-git-dir)/agent-kit-check-queue" "$S/queue" 2>/dev/null; work; done_well ;;
  die) exit 1 ;;
  commitdie) work; exit 1 ;;
  noresult) work ;;
  otherattempt) work; review 'Verdict: merge'; result done "" "$ITEM_OTHER_ATTEMPT" ;;
  wronghead) work; review 'Verdict: merge'; result done "$(git rev-parse HEAD~1)" ;;
  noreview) work; result done ;;
  fixfirst) work; review 'Verdict: fix first'; result done ;;
  lastfixfirst) work; printf 'Head: %s\nVerdict: merge\n' "$(git rev-parse HEAD)" >"$dir/review-2.md"
                printf 'Head: %s\nVerdict: fix first\n' "$(git rev-parse HEAD)" >"$dir/review-10.md"; result done ;;
  stalereview) work; review 'Verdict: merge' "$(git rev-parse HEAD~1)"; result done ;;
  testsafter) work; review 'Verdict: merge'; mkdir -p tests; echo x >tests/late.sh; commit tests; result done ;;
  shortreview) work; review 'Verdict: merge' "$(git rev-parse --short HEAD)"; result done ;;
  noheadreview) work; printf 'Review\n\nVerdict: merge\n' >"$dir/review-1.md"; result done ;;
  holdfile) hold; echo "$slice" >"$(cat "$S/file.$slice")"; work; done_well ;;
  ask) result needs-input "" "" "Question $call of slice $slice?" ;;
  autoloopverdict) work; review 'Verdict: merge (autoloop: 2 open findings)'; result done ;;
  broken) echo x >broken.txt; work; done_well ;;
  file) echo "$slice" >"$(cat "$S/file.$slice")"; work; done_well ;;
  shared) echo "$slice" >shared.txt; work; done_well ;;
  blocked) result blocked "" "" "Which database does slice $slice use?" ;;
  needsinput)
    if [ "$call" -eq 1 ]; then result needs-input "" "" "$(printf 'Which colour for %s?\t\a%s' "$slice" "$(cat "$S/longquestion" 2>/dev/null)")"
    else work; done_well; fi ;;
esac
exit 0
WORKER

  cat >"$tmp/bin/t3" <<'T3'
#!/usr/bin/env bash
# Stub `t3 thread start|list|send`. The JSON has the fields of the real CLI: threadId, title, status, model, waitingForInput.
S="${SCENE:?}"
readonly NEEDS_INPUT=2 NAP=0.2 HOLD_NAPS=900 LIST_EXIT=1
echo "$$" >>"$S/../pids"
verb="${2:-}"
n=1; [ -f "$S/t3n" ] && n=$(($(cat "$S/t3n") + 1)); echo "$n" >"$S/t3n"
printf '%s\n' "$@" >"$S/t3-$n.argv"
val() { local want="$1" prev=""; shift; for a in "$@"; do [ "$prev" = "$want" ] && { printf '%s' "$a"; return; }; prev="$a"; done; }
line() { sed -n "s/^$1: //p" "$2" | head -n 1; }
status() { jq --arg s "$2" '.status = $s' "$S/threads/$1.json" >"$S/threads/$1.tmp" && mv "$S/threads/$1.tmp" "$S/threads/$1.json"; }
thread() {   # thread ID TITLE MODEL STATUS
  jq -n --arg i "$1" --arg t "$2" --arg m "$3" --arg s "$4" --arg w "$wt" --arg p "$PROVIDER_ID" \
    '{threadId: $i, title: $t, status: $s, model: $m, providerInstanceId: $p, waitingForInput: false, worktreePath: $w}' >"$S/threads/$1.json"
}
thread_set() {   # thread_set ID JQ-FILTER
  jq "$2" "$S/threads/$1.json" >"$S/threads/$1.tmp" && mv "$S/threads/$1.tmp" "$S/threads/$1.json"
}
pending() { thread_set "$1" '.pendingBackgroundTasks = [{taskId: "bg-1", kind: "shell"}]'; }
later() {   # later ID SLICE CALL: the thread's background task ends, and only then the worker does its work
  local i=0
  while [ ! -e "$S/release" ] && [ ! -e "$S/release.$2" ] && [ -d "$S" ] && [ "$i" -lt "$HOLD_NAPS" ]; do sleep "$NAP"; i=$((i + 1)); done
  work "$1" "$(cat "$S/threads/$1.prompt")" "$3"
  thread_set "$1" '.status = "completed" | .waitingForInput = false | .pendingBackgroundTasks = []'
}
reply() { jq -n --arg i "$1" --arg s "$2" '{threadId: $i, runId: "run-1", status: $s, reply: "done", error: null}'; }
work() {   # work ID PROMPTFILE CALL: the worker in the thread's worktree, then the thread's end state
  local id="$1" p="$2" slice
  slice="$(line Slice "$p")"
  (cd "$(jq -r .worktreePath "$S/threads/$id.json")" && "$S/../bin/worker" "$S" "$slice" "$(line Attempt "$p")" "$(line 'Slice folder' "$p")" "$(line 'Parent branch' "$p")" "$3")
}
count() { local k=1; [ -f "$S/count.$1" ] && k=$(($(cat "$S/count.$1") + 1)); echo "$k" >"$S/count.$1"; echo "$k"; }
mkdir -p "$S/threads"
case "$verb" in
  list)
    echo "t3 list" >>"$S/calls.log"
    [ ! -e "$S/down" ] || { echo "The T3 Code server is not running." >&2; exit 1; }
    files=("$S"/threads/*.json)
    if [ -f "${files[0]}" ]; then jq -s . "${files[@]}"; else echo '[]'; fi ;;
  start)
    cat >"$S/prompt-$n"
    slice="$(line Slice "$S/prompt-$n")"; branch="$(line Branch "$S/prompt-$n")"; title="$(val --title "$@")"; model="$(val --model "$@")"
    call="$(count "$slice")"
    echo "t3 start slice=$slice call=$call branch=$(val --branch "$@")" >>"$S/calls.log"
    "$LOOP_BRANCH_TOOL" check "$branch" >/dev/null 2>&1; echo "$?" >"$S/marked.$slice"
    mode=""; for f in "$S/t3/$slice.$call" "$S/t3/$slice"; do [ -f "$f" ] && { mode="$(cat "$f")"; break; }; done
    case "$mode" in
      gone) exit 1 ;;
      down) : >"$S/down"; exit 1 ;;
    esac
    id="thr-$n"
    wt="$S/t3wt/$id"
    "$REAL_GIT" -C "$3" worktree add -q -b "$(val --branch "$@")" "$wt" "$(val --worktree "$@")" >>"$S/t3.err" 2>&1 || exit 1
    [ ! -f "$S/model.$slice" ] || model="$(cat "$S/model.$slice")"
    thread "$id" "$title" "$model" running
    echo "$S/prompt-$n" >"$S/threads/$id.prompt"
    # killed only once the thread exists: the launch happened and the driver has recorded nothing of it
    [ -z "${KILL_AT_START:-}" ] || [ -e "$S/killed" ] || { : >"$S/killed"; kill -9 "$(cat "$S/driver.pid")" 2>/dev/null; }
    case "$mode" in
      restart) (work "$id" "$S/prompt-$n" "$call"; status "$id" completed) >/dev/null 2>&1 </dev/null &
               echo "$!" >>"$S/../pids"; echo "The connection to T3 Code closed." >&2; exit 1 ;;
      lost) (work "$id" "$S/prompt-$n" "$call"; status "$id" completed) >/dev/null 2>&1 </dev/null &
            echo "$!" >>"$S/../pids"; : >"$S/down"; exit 1 ;;
      ended:*) status "$id" "${mode#ended:}"; exit 1 ;;
      two) thread "thr-twin-$n" "$title" "$model" running; exit 1 ;;
      vanish) reply "$id" running; rm -f "$S/threads/$id.json"; exit 1 ;;
      pend:*|pendres:*|pendinput:*)
        spec="${mode#*:}"; st="${spec%:*}" code="${spec##*:}"
        [[ "$mode" != pendres:* ]] || work "$id" "$S/prompt-$n" "$call"
        status "$id" "$st"; pending "$id"
        [[ "$mode" != pendinput:* ]] || thread_set "$id" '.waitingForInput = true'
        if [[ "$mode" != pendres:* ]]; then
          later "$id" "$slice" "$call" >/dev/null 2>&1 </dev/null &
          echo "$!" >>"$S/../pids"
        fi
        [ "$code" = "$LIST_EXIT" ] || reply "$id" "$st"
        exit "$code" ;;
      nopend:*)
        spec="${mode#*:}"; code="${spec##*:}"
        status "$id" completed
        if [ "${spec%:*}" = null ]; then thread_set "$id" '.pendingBackgroundTasks = null'; else thread_set "$id" '.pendingBackgroundTasks = []'; fi
        [ "$code" = "$LIST_EXIT" ] || reply "$id" completed
        exit "$code" ;;
      waits) work "$id" "$S/prompt-$n" "$call"; status "$id" waiting; reply "$id" waiting
             echo "Thread $id is waiting for an answer." >&2; exit "$NEEDS_INPUT" ;;
    esac
    if work "$id" "$S/prompt-$n" "$call"; then status "$id" completed; reply "$id" completed
    else status "$id" failed; reply "$id" failed; exit 1; fi ;;
  send)
    id="$3"; cat >"$S/send-$n"
    first="$(cat "$S/threads/$id.prompt" 2>/dev/null)"
    [ -f "$S/threads/$id.json" ] || first=""   # a thread that is no longer listed takes no message
    [ -n "$first" ] || { echo "no thread $id" >&2; exit 1; }
    slice="$(line Slice "$first")"; call="$(count "$slice")"
    echo "t3 send slice=$slice call=$call thread=$id file=send-$n" >>"$S/calls.log"
    status "$id" running
    work "$id" "$first" "$call"; status "$id" completed; reply "$id" completed ;;
  *) echo "stub t3: unknown: $*" >&2; exit 1 ;;
esac
T3

  cat >"$tmp/bin/claude" <<'CLAUDE'
#!/usr/bin/env bash
# Stub `claude`: a headless session in the current folder, with stream-json like the real one.
S="${SCENE:?}"
echo "$$" >>"$S/../pids"
n=1; [ -f "$S/cn" ] && n=$(($(cat "$S/cn") + 1)); echo "$n" >"$S/cn"
printf '%s\n' "$@" >"$S/claude-$n.argv"
prompt="" model="" prev=""
for a in "$@"; do case "$prev" in -p) prompt="$a" ;; --model) model="$a" ;; esac; prev="$a"; done
[ -n "$prompt" ] || prompt="$(cat)"
printf '%s\n' "$prompt" >"$S/prompt-c$n"
line() { sed -n "s/^$1: //p" "$S/prompt-c$n" | head -n 1; }
slice="$(line Slice)"
[ -n "$slice" ] || { echo "stub claude: no Slice line in the prompt" >&2; exit 1; }
k=1; [ -f "$S/count.$slice" ] && k=$(($(cat "$S/count.$slice") + 1)); echo "$k" >"$S/count.$slice"
echo "claude slice=$slice call=$k branch=$(git branch --show-current) loop=${AGENT_KIT_LOOP:-unset}" >>"$S/calls.log"
pwd -P >"$S/cwd.$slice"
[ -z "${KILL_AT_START:-}" ] || [ -e "$S/killed" ] || { : >"$S/killed"; kill -9 "$(cat "$S/driver.pid")" 2>/dev/null; }
case "$model" in *-*) ran="$model" ;; *) ran="claude-$model-9" ;; esac
[ ! -f "$S/model.$slice" ] || ran="$(cat "$S/model.$slice")"
printf '{"type":"system","subtype":"init","model":"%s"}\n' "$ran"
"$S/../bin/worker" "$S" "$slice" "$(line Attempt)" "$(line 'Slice folder')" "$(line 'Parent branch')" "$k" || exit 1
printf '{"type":"result","subtype":"success","is_error":false,"result":"done","modelUsage":{"%s":{}}}\n' "$ran"
CLAUDE

  # `git` on PATH for the scenes that kill the driver while it makes a slice's worktree.
  cat >"$tmp/bin/git" <<'GIT'
#!/usr/bin/env bash
if [ -n "${KILL_AT_WORKTREE:-}" ] && [ ! -e "$SCENE/killed" ]; then
  case " $* " in *" worktree add "*)
    : >"$SCENE/killed"
    [ "$KILL_AT_WORKTREE" != after ] || "$REAL_GIT" "$@"
    kill -9 "$(cat "$SCENE/driver.pid")" 2>/dev/null; exit 1 ;;
  esac
fi
exec "$REAL_GIT" "$@"
GIT
  chmod +x "$tmp/bin/"*
  export PATH="$tmp/bin:$PATH"
  export ITEM_OTHER_ATTEMPT=12-99-a1-00000000 PROVIDER_ID="$PROVIDER" LOOP_BRANCH_TOOL="$LOOP_BRANCH"
}

# scene NAME [ID:BLOCKERS]...: a project with the slices given (default: one, 13), their briefs and a snapshot file.
scene() {
  S="$tmp/$1"; shift
  [ "$#" -gt 0 ] || set -- "${SL_A}:-"
  export SCENE="$S"
  repo="$S/repo" pwt="$S/repo.worktrees/parent" H="$S/repo/private/features/$HANDOFF_NAME"
  mkdir -p "$S/act" "$S/t3" "$S/lock" "$H"
  : >"$S/calls.log"
  git init -q -b main "$repo"
  printf 'private/\n' >"$repo/.gitignore"
  printf '{"check": "sh check.sh", "environments": {"dev": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
  printf 'git rev-parse HEAD >>"%s/checks.log"\nif [ -f broken.txt ]; then exit 1; fi\n[ ! -f a.txt ] || [ ! -f b.txt ]\n' "$S" >"$repo/check.sh"
  git -C "$repo" add -A; git -C "$repo" commit -qm first
  git -C "$repo" worktree add -q -b "$PARENT" "$pwt"
  BASE="$(git -C "$repo" rev-parse HEAD)"
  printf 'Title: A thing\nSize: L (owner)\n' >"$H/item.md"
  : >"$S/snapshot"
  local s id blockers
  for s in "$@"; do
    id="${s%%:*}" blockers="${s#*:}"
    printf '%s\topen\t%s\t%s slice %s\n' "$id" "$blockers" "$TITLE_MARK" "$id" >>"$S/snapshot"
    mkdir -p "$H/$id"; printf 'brief of %s\n' "$id" >"$H/$id/brief.md"
  done
  export AGENT_KIT_CHECK_LOCK_DIR="$S/lock" AGENT_KIT_CHECK_LOG="$S/checklog.jsonl" AGENT_KIT_SLICE_T3="$tmp/bin/t3" \
    AGENT_KIT_SLICE_CLAUDE="$tmp/bin/claude" AGENT_KIT_SLICE_POLL="$POLL" AGENT_KIT_LOOP_STALL="$LONG_LIMIT" AGENT_KIT_LOOP_STAGE_TIMEOUT="$LONG_LIMIT"
}
act() { echo "$2" >"$S/act/$1"; }       # act SLICE[.CALL] ACTION
t3act() { echo "$2" >"$S/t3/$1"; }      # t3act SLICE[.CALL] MODE
release() { : >"$S/release${1:+.$1}"; }

# sr ARGS...: one call of the driver from the main folder, ended by an alarm so that no call hangs a suite. Sets out, rc.
sr() {
  sr_own "$repo"
  (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$@" </dev/null >"$S/out" 2>"$S/err") &
  echo "$!" >"$S/driver.pid"
  wait "$!" 2>/dev/null; rc=$?
  out="$(cat "$S/out" 2>/dev/null)"; err="$(cat "$S/err" 2>/dev/null)"
}
# sr_bounded SECONDS ARGS...: as sr, with a shorter alarm, for a call that must end on its own well before it.
sr_bounded() {
  local bound="$1"; shift
  sr_own "$repo"
  (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$bound" "$SR" "$@" </dev/null >"$S/out" 2>"$S/err") &
  echo "$!" >"$S/driver.pid"
  wait "$!" 2>/dev/null; rc=$?
  out="$(cat "$S/out" 2>/dev/null)"; err="$(cat "$S/err" 2>/dev/null)"
}
# answer_to SLICE TEXT: --answer with TEXT on stdin. Sets out, rc.
answer_to() {
  sr_own "$repo"
  printf '%s\n' "$2" | (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$SR" "$ITEM" --answer "$1" >"$S/out" 2>"$S/err")
  rc=$?
  out="$(cat "$S/out" 2>/dev/null)"; err="$(cat "$S/err" 2>/dev/null)"
}
# calls_until_end RUNNER: at most MAX_CALLS calls while the answer is "run again".
calls_until_end() {
  local i=0
  while [ "$i" -lt "$MAX_CALLS" ]; do "run_$1"; [ "$rc" = "$EXIT_AGAIN" ] || break; i=$((i + 1)); done
}
# drive RUNNER [ARGS...]: run | run_t3 with the usual flags.
run_claude() { sr "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner claude --snapshot "$S/snapshot" --timeout "$CALL_WAIT" "$@"; }
run_t3() { sr "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" --runner t3 --provider "$PROVIDER" --model "$T3_MODEL" --snapshot "$S/snapshot" --timeout "$CALL_WAIT" "$@"; }
# finish RUNNER [ARGS...]: call again while the answer is "run again".
finish() {
  local runner="$1" end=$((SECONDS + WAIT_LIMIT)); shift
  while :; do
    "run_$runner" "$@"
    [ "$rc" = "$EXIT_AGAIN" ] && [ "$SECONDS" -lt "$end" ] || break
  done
}
# call_until RUNNER COMMAND...: short calls until COMMAND succeeds, since a stub may report later than one call lasts.
call_until() {
  local runner="$1" end=$((SECONDS + WAIT_LIMIT)); shift
  while :; do
    "run_$runner" --timeout "$SHORT_WAIT"
    "$@" >/dev/null 2>&1 && return 0
    [ "$rc" = "$EXIT_AGAIN" ] && [ "$SECONDS" -lt "$end" ] || { say "exit $rc and never saw: $*"; return 1; }
  done
}

rec() { jq -r ".$2 // empty" "$H/slice-run/$1.json" 2>/dev/null; }   # rec SLICE KEY
launches() { grep -cE "^(t3 start|claude) slice=$1 " "$S/calls.log"; }   # launches SLICE: fresh sessions and, for claude, later ones
starts() { grep -cE "^(t3 start|claude) " "$S/calls.log"; }
sends() { grep -c "^t3 send slice=$1 " "$S/calls.log"; }
last_line() { printf '%s\n' "$out" | tail -n 1; }
say() { echo "  ${S##*/}: $*"; echo x >>"$tmp/failed"; }
want_rc() { [ "$rc" = "$1" ] || say "exit $rc, want $1: $(printf '%s | %s' "$out" "$err" | tr '\n' ';' | tail -c "$ERR_CHARS")"; }
want_state() { [ "$(rec "$1" state)" = "$2" ] || say "slice $1 is '$(rec "$1" state)', want '$2'"; }
want_launches() { [ "$(launches "$1")" = "$2" ] || say "slice $1 had $(launches "$1") launches, want $2"; }
# shellcheck disable=SC2254  # the glob is meant
want_last() { case "$(last_line)" in $1) ;; *) say "last line '$(last_line)', want '$1'" ;; esac; }
want_in() { case "$3" in *"$2"*) ;; *) say "$1: want '$2' in: $(printf '%s' "$3" | tr '\n' ';' | head -c "$ERR_CHARS")" ;; esac; }
no_violations() { [ ! -e "$S/violations" ] || say "$(sort -u "$S/violations" | tr '\n' ';')"; }
# merged_really SLICE: the record says merged and git agrees: the merge is on the parent, has the trailer and the head as second parent, and a check passed.
merged_really() {
  local m h
  want_state "$1" merged
  m="$(rec "$1" merge)" h="$(rec "$1" head)"
  [ -n "$m" ] && [ -n "$h" ] && [ -n "$(rec "$1" check)" ] || { say "slice $1: merged without head, merge and check"; return; }
  git -C "$repo" merge-base --is-ancestor "$m" "$PARENT" 2>/dev/null || say "slice $1: the merge is not on the parent branch"
  [ "$(git -C "$repo" rev-parse --verify --quiet "$m^$SECOND_PARENT")" = "$h" ] || say "slice $1: the head is not the second parent"
  [ "$(git -C "$repo" log -1 --format='%(trailers:key=Slice,valueonly)' "$m" | tr -d '\n')" = "$1" ] || say "slice $1: no 'Slice: $1' trailer"
}
never_merged() {   # never_merged SLICE: no merge of it on the parent, and no record that says so
  [ "$(rec "$1" state)" != merged ] || say "slice $1 counts as merged"
  [ -z "$(git -C "$repo" log --merges --format=%H --grep "^Slice: $1\$" "$PARENT")" ] || say "slice $1 is merged into the parent"
}
parent_kept() {   # the parent branch is never rebased
  git -C "$repo" merge-base --is-ancestor "$BASE" "$PARENT" || say "the parent branch lost its base"
  ! git -C "$pwt" reflog show "$PARENT" 2>/dev/null | grep -q rebase || say "the parent branch was rebased"
}
# scenes NAME...: each function scene_NAME in its own subshell, side by side. Sets fails.
readonly SCENES_AT_ONCE=10   # more of them at once starve each other, and a call then runs out of its time
scenes() {
  local n started=0
  for n in "$@"; do
    ( exec 9>&1; "scene_$n"; no_violations ) >"$tmp/$n.log" 2>&1 &
    started=$((started + 1))
    [ $((started % SCENES_AT_ONCE)) -ne 0 ] || wait
  done
  wait
  for n in "$@"; do cat "$tmp/$n.log"; done
  fails=0; [ ! -f "$tmp/failed" ] || fails="$(grep -c . "$tmp/failed")"
}
