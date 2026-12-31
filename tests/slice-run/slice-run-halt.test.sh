#!/usr/bin/env bash
# kit/bin/slices/slice-run: `--halt`, a changed runner, provider, model or loop in run.json, and a stop from Lanify for a claude
# worker. Every worker, `t3` and `claude` is a stub (tests/slice-run/slice-run-lib.sh). Scenes run side by side.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"

sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository

readonly FIRST=13 SECOND=14 THIRD=15
readonly TWO=2
readonly LIVE_NOTE_SETUP='{"/a": {"written": "0"}}'
readonly PERSON_STOPPED='a person stopped it in Lanify'
readonly STRANGER_SLEEP=600 NOT_ITS_START='Thu Jan  1 00:00:00 1970'
readonly OTHER_WORKTREE=elsewhere OTHER_BRANCH=feature/12-y

settle() {   # settle CMD...: true as soon as CMD is
  local end=$((SECONDS + WAIT_LIMIT))
  while :; do
    "$@" >/dev/null 2>&1 && return 0
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep "$POLL"
  done
}
alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }
gone() { ! alive "$1"; }
halt() { sr "$ITEM" --halt; }
runinfo() { jq -r ".$1 // empty" "$H/slice-run/run.json" 2>/dev/null; }
# start_hung RUNNER SLICE...: one call that leaves the slices given running, their first workers hanging.
start_hung() {
  local runner="$1" i; shift
  for i in "$@"; do act "$i" ok; act "$i.1" hang; done
  "run_$runner" --timeout "$SHORT_WAIT"
  for i in "$@"; do
    settle test -f "$S/active.$i" || say "no worker on $i"
    [ "$(rec "$i" state)" = running ] || say "slice $i is '$(rec "$i" state)', want 'running'"
  done
}

# --- --halt -------------------------------------------------------------------------------------------------------------------
scene_halt_claude() {
  scene halt_claude ${FIRST}:- ${SECOND}:- ${THIRD}:${FIRST}
  start_hung claude ${FIRST} ${SECOND}
  local p13 p14 w13 wt kept
  p13="$(rec ${FIRST} pid)" p14="$(rec ${SECOND} pid)" w13="$(cat "$S/active.13" 2>/dev/null)" wt="$(cat "$S/cwd.13" 2>/dev/null)"
  kept=""
  if [ -d "$wt" ]; then git -C "$wt" commit -q --allow-empty -m kept; kept="$(git -C "$wt" rev-parse HEAD)"; else say "no worktree of 13"; fi
  halt
  want_rc "$EXIT_OK"
  gone "$p13" && gone "$p14" && gone "$w13" || say "a claude worker, or its child, is still running"
  want_state ${FIRST} ready; want_state ${SECOND} ready
  [ ! -e "$H/slice-run/${THIRD}.json" ] || say "a slice that never started has a record"
  [ "$(rec ${FIRST} attempt)" = 1 ] || say "the halted attempt counts: $(rec ${FIRST} attempt)"
  [ "$(starts)" = "$TWO" ] || say "--halt started something"
  finish claude
  want_rc "$EXIT_OK"
  local i; for i in ${FIRST} ${SECOND} ${THIRD}; do merged_really "$i"; done
  [ "$(rec ${FIRST} attempt)" = 1 ] && [ "$(rec ${FIRST} branch)" = "$PARENT--13" ] || say "went on as attempt $(rec ${FIRST} attempt) on $(rec ${FIRST} branch)"
  git -C "$repo" merge-base --is-ancestor "$kept" "$(rec ${FIRST} head)" 2>/dev/null || say "the branch of the halted worker was not kept"
}

scene_halt_stranger() {   # a PID is the worker's only with its start time
  scene halt_stranger
  start_hung claude ${FIRST}
  perl -e 'sleep shift' "$STRANGER_SLEEP" "$tmp" >/dev/null 2>&1 </dev/null &
  local other="$!"; echo "$other" >>"$tmp/pids"
  jq --argjson p "$other" --arg s "$NOT_ITS_START" '.pid = $p | .pid_start = $s' "$H/slice-run/${FIRST}.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/${FIRST}.json"
  halt
  want_rc "$EXIT_OK"
  alive "$other" || say "--halt stopped a process with another start time"
}

scene_halt_t3() {   # the CLI cannot stop a thread: nothing changes, the caller is told which to interrupt
  scene halt_t3
  start_hung t3 ${FIRST}
  local before worker
  before="$(jq -S . "$H/slice-run/${FIRST}.json")" worker="$(cat "$S/active.13" 2>/dev/null)"
  halt
  want_rc "$EXIT_OK"
  grep -qE "^interrupt ${FIRST} thr-[0-9]+$" <<<"$out" || say "want 'interrupt ${FIRST} <thread>': $out"
  [ "$(jq -S . "$H/slice-run/${FIRST}.json")" = "$before" ] || say "--halt changed the record of a t3 worker"
  alive "$worker" || say "--halt stopped the thread's worker"
}

scene_halt_done() {
  scene halt_done
  finish claude
  halt
  want_rc "$EXIT_OK"
  merged_really ${FIRST}
  ! grep -q '^interrupt ' <<<"$out" || say "an interrupt line with nothing running: $out"
}

# --- run.json: what may change, and when --------------------------------------------------------------------------------------
scene_runner_after_halt() {
  scene runner_after_halt
  start_hung claude ${FIRST}
  halt
  finish t3
  want_rc "$EXIT_OK"
  merged_really ${FIRST}
  [ "$(runinfo runner)" = t3 ] && [ "$(runinfo provider)" = "$PROVIDER" ] && [ "$(runinfo model)" = "$T3_MODEL" ] ||
    say "run.json did not follow: $(jq -c . "$H/slice-run/run.json" 2>/dev/null)"
  [ "$(rec ${FIRST} runner)" = t3 ] || say "slice ${FIRST} ran with '$(rec ${FIRST} runner)'"
  grep -q "^t3 start slice=${FIRST} call=$MAX_ATTEMPTS " "$S/calls.log" || say "the next launch was no t3 thread: $(tr '\n' ';' <"$S/calls.log")"
}

scene_change_when_stopped() {   # nothing runs: model and loop may change
  scene change_stopped
  act ${FIRST} blocked
  finish claude
  want_rc "$EXIT_STOPPED"
  run_claude --model "$OTHER_MODEL" --loop
  want_rc "$EXIT_STOPPED"
  [ "$(runinfo model)" = "$OTHER_MODEL" ] || say "run.json model is '$(runinfo model)'"
  case "$(runinfo loop)" in ''|false|0) say "run.json loop is '$(runinfo loop)'" ;; esac
}

scene_change_while_running() {
  scene change_running
  act ${FIRST} hang
  run_claude --model "$CLAUDE_DEFAULT_MODEL" --timeout "$SHORT_WAIT"
  settle test -f "$S/active.13" || say "no worker on ${FIRST}"
  local before; before="$(jq -S . "$H/slice-run/run.json")"
  run_t3; want_rc "$EXIT_USAGE"
  run_claude --model "$OTHER_MODEL"; want_rc "$EXIT_USAGE"
  run_claude --loop; want_rc "$EXIT_USAGE"
  [ "$(jq -S . "$H/slice-run/run.json")" = "$before" ] || say "run.json changed while a slice ran"
  [ "$(starts)" = 1 ] || say "a refused call started a worker"
}

scene_fixed_keys() {   # parent, worktree and mode never change
  scene fixed_keys
  start_hung claude ${FIRST}
  halt
  git -C "$repo" branch -q "$OTHER_BRANCH" "$PARENT"
  local before; before="$(jq -S . "$H/slice-run/run.json")"
  local base=("$ITEM" --runner claude --snapshot "$S/snapshot" --timeout "$QUICK_WAIT")
  sr "${base[@]}" --mode build --parent "$OTHER_BRANCH" --worktree "$pwt"; want_rc "$EXIT_USAGE"
  sr "${base[@]}" --mode build --parent "$PARENT" --worktree "$S/$OTHER_WORKTREE"; want_rc "$EXIT_USAGE"
  sr "${base[@]}" --mode ship --parent "$PARENT" --worktree "$pwt" --model "$OTHER_MODEL"; want_rc "$EXIT_USAGE"
  [ "$(jq -S . "$H/slice-run/run.json")" = "$before" ] || say "run.json changed"
}

# --- a stop from Lanify -------------------------------------------------------------------------------------------------------
lanify_on() {   # the project's tracker is Lanify and this scene's home has the connector
  export HOME="$S/home"; notes="$HOME/.config/lanify-connect/notes"
  mkdir -p "$notes"; echo "$LIVE_NOTE_SETUP" >"$HOME/.config/lanify-connect/setup.json"
  printf '{"check": "sh check.sh", "environments": {"dev": {"branch": "main"}}, "tracker": {"name": "Lanify", "project": "DEM"}}\n' >"$repo/agent-kit.json"
  git -C "$repo" commit -qam tracker; git -C "$pwt" merge -q --ff-only main; BASE="$(git -C "$repo" rev-parse HEAD)"
}
session_of() { awk 'take { print; exit } $0 == "--session-id" { take = 1 }' "$S/claude-$1.argv" 2>/dev/null; }
note_is_build() { grep -q '"role": "Build"' "$notes/$(session_of "$1").json" 2>/dev/null || say "session $1 has no Build note under its --session-id '$(session_of "$1")'"; }
stopped_by_person() {
  want_rc "$EXIT_STOPPED"; want_last "stopped ${FIRST} - $PERSON_STOPPED"; want_state ${FIRST} stopped; want_launches ${FIRST} 1; never_merged ${FIRST}
  [ "$(rec ${FIRST} question)" = "$PERSON_STOPPED" ] || say "the question is '$(rec ${FIRST} question)'"
}

scene_lanify_stop() {
  scene lanify_stop; lanify_on
  start_hung claude ${FIRST}
  note_is_build 1
  : >"$notes/$(session_of 1).stopped"; release ${FIRST}
  finish claude
  stopped_by_person
  run_claude --timeout "$QUICK_WAIT"
  stopped_by_person
}

scene_lanify_stop_past_limit() {   # stopped and hanging: still the person's stop, never replaced
  scene lanify_limit; lanify_on
  act ${FIRST} hang
  run_claude --timeout "$QUICK_WAIT"
  settle test -f "$S/active.13" || say "no worker on ${FIRST}"
  settle test -n "$(session_of 1)" || say "no session id"
  : >"$notes/$(session_of 1).stopped"
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$TIMEOUT_SHORT"
  finish claude
  stopped_by_person
}

scene_lanify_crash() {   # nobody stopped it: replaced as before, the new session with its own note
  scene lanify_crash; lanify_on
  act ${FIRST} ok; act ${FIRST}.1 die
  finish claude
  want_rc "$EXIT_OK"; merged_really ${FIRST}; want_launches ${FIRST} "$TWO"
  note_is_build 1; note_is_build "$TWO"
  [ "$(session_of 1)" != "$(session_of "$TWO")" ] || say "two sessions share the id '$(session_of 1)'"
}

scenes halt_claude halt_stranger halt_t3 halt_done runner_after_halt change_when_stopped change_while_running fixed_keys \
  lanify_stop lanify_stop_past_limit lanify_crash
[ "$fails" = 0 ] && echo "slice-run-halt: all tests pass"
exit "$((fails > 0))"
