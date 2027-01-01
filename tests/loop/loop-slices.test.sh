#!/usr/bin/env bash
# kit/bin/stages/loop on an item with two or more slices: briefs session, then `slice-run`, then finish session, then playtest; one
# critic for all stopped slices, resolve, answers, halt on TERM, a stop from Lanify, --dry-run and the T3 flags. The loop's own
# sessions are a stub (AGENT_KIT_LOOP_CLAUDE, AGENT_KIT_LOOP_CODEX); the slice workers and `t3` are the stubs of
# tests/slice-run/slice-run-lib.sh. No model or host is reached. Scenes run side by side.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository

readonly FIRST=13 SECOND=14 THIRD=15 FOURTH=16
readonly THREE_SLICES=3 FOUR_SLICES=4 TWO=2 TAIL_LINES=3 SNIPPET=300
readonly LOOP="$src/kit/bin/stages/loop"
readonly LIVE_NOTE_SETUP='{"/a": {"written": "0"}}'
readonly EXIT_OWNER_STOP=5 EXIT_TERMINATED=143
readonly RUN_LIMIT=240 HALT_LIMIT=90
readonly SESSION_LIMIT=60 ONE_RESOLVE=1 THREE_STAGES=3
readonly QUESTION='Which colour should the button be?'
readonly ENV_RECOMMENDATION='Run the install again.'
readonly RESOLVED_PREFIX='The cause is resolved:'
readonly READY_LINE="loop: #$ITEM ready for merge"
readonly OWNER_STATE='State: stopped (owner)'
readonly STOP_LINE='Stopped by: a stop request in Lanify'
readonly BRIEFS_STOP='the build session ended without the slice briefs'
readonly SLICE_BRIEFS_FILE=slice-briefs.md
readonly STAGE_MODEL=stage-model
readonly NO_ADAPTER='no adapter' CHECK_UNRUN='could not run' ALREADY_RUNNING='is already running' CONTRADICTS=contradicts
readonly OTHER_DRIVER_TIMEOUT=200

# --- the stub of the loop's own sessions ----------------------------------------------------------------------------------------
# Kinds: briefs, finish, build, playtest, critic (no Bash in its tools), resolver. What one does is $S/loop/act/<kind>.<k>
# (k counts the sessions of that kind), else <kind>, else ok. Every call adds `loop <kind>` to the scene's calls.log.
cat >"$tmp/loop-session" <<'STUB'
#!/usr/bin/env bash
S="${SCENE:?}"; d="$S/loop"; H="$LS_H"; readonly LONG_AGO=200001010000
case "$(basename "$0")" in codex*) codex=1 ;; *) codex=0 ;; esac
n=1; [ -f "$d/calls" ] && n=$(($(cat "$d/calls") + 1)); echo "$n" >"$d/calls"
echo "$$" >>"$S/../pids"
prompt="" tools="" prev=""
for a in "$@"; do
  [ "$prev" != -p ] || prompt="$a"
  [ "$prev" != --tools ] || tools="$a"
  prev="$a"
done
[ "$codex" = 0 ] || prompt="${!#}"
build="/build"; [ "$codex" = 0 ] || build='$build'
if [ "$codex" = 0 ] && [[ $tools != *Bash* ]]; then kind=critic
else case "$prompt" in
  "$build $LS_ITEM slices:briefs"*) kind=briefs ;;
  "$build $LS_ITEM slices:finish"*) kind=finish ;;
  "$build $LS_ITEM"*) kind=build ;;
  '/playtest '*|'$playtest '*) kind=playtest ;;
  *) kind=resolver ;;
esac; fi
echo "loop $kind" >>"$S/calls.log"
echo "$kind" >>"$d/kinds"
printf '%s\n' "$prompt" >"$d/prompt-$kind"
printf '%s\n' "$prompt" >>"$d/prompts"
k=1; [ -f "$d/count.$kind" ] && k=$(($(cat "$d/count.$kind") + 1)); echo "$k" >"$d/count.$kind"
act=ok
for f in "$d/act/$kind.$k" "$d/act/$kind"; do [ -f "$f" ] && { act="$(cat "$f")"; break; }; done
done_ok() {
  if [ "$codex" = 1 ]; then printf '{"type":"thread.started","thread_id":"s"}\n{"type":"turn.completed"}\n'
  else printf '{"type":"system","subtype":"init"}\n{"type":"result","subtype":"success","is_error":false,"result":"ok"}\n'; fi
  exit 0
}
tip() { git -C "$LS_REPO" rev-parse "$LS_PARENT"; }
handoff() {
  [ ! -f "$H/playtest.md" ] || touch -t "$LONG_AGO" "$H/playtest.md"   # the handoff is the newer one
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$LS_PARENT" "$(tip)" >"$H/playtest-handoff.md"
}
brief() {   # brief ID good|bad
  mkdir -p "$H/$1"
  if [ "$2" = bad ]; then echo "do slice $1" >"$H/$1/brief.md"; return; fi
  printf '## Goal\nSlice %s.\n## Done when\n1. It is there.\n## Must not break\nnone (nothing near)\n## Decisions\nnone (none)\n## Seams\nnone (none)\n## Existing tests this change can break\nnone (none)\n' "$1" >"$H/$1/brief.md"
}
briefs_file() { printf 'Integration branch: %s\nWorktree: %s\n' "$LS_PARENT" "$LS_PWT" >"$H/slice-briefs.md"; }
stop_file() { grep -Eo "[^ \`\"'()<>]*stop-[0-9]+\.md" <<<"$prompt" | head -n 1; }
case "$kind:$act" in
  briefs:ok) for i in $LS_IDS; do brief "$i" good; done; briefs_file; done_ok ;;
  briefs:dirty) for i in $LS_IDS; do brief "$i" good; done; briefs_file; echo '# left over' >>"$LS_PWT/check.sh"; done_ok ;;
  briefs:nothing) done_ok ;;
  briefs:partial) set -- $LS_IDS; brief "$1" good; briefs_file; done_ok ;;
  briefs:badbrief) for i in $LS_IDS; do brief "$i" good; done; brief "$i" bad; briefs_file; done_ok ;;
  finish:ok) cat "$H"/slice-run/[0-9]*.json 2>/dev/null | jq -r 'select(.state == "merged") | .slice' | grep -c . >"$d/merged-at-finish"; handoff; done_ok ;;
  finish:nohandoff) done_ok ;;
  build:ok) handoff; done_ok ;;
  playtest:ok) printf '# Playtest\n\nEvery line passed.\n\nHead: %s\nVerdict: ready\n' "$(tip)" >"$H/playtest.md"; done_ok ;;
  critic:owner) printf 'Cause: product decision\nVerdict: owner\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n' >"$(stop_file)"; done_ok ;;
  critic:env) printf 'Cause: environment\nVerdict: resolve\nRecommendation: Run the install again.\nQuestion: What should the owner do?\n' >"$(stop_file)"; done_ok ;;
  resolver:ok) printf '\n## Done\nDid it.\n' >>"$(stop_file)"; done_ok ;;
esac
echo "stub: no action '$act' for $kind" >&2; exit 1
STUB
chmod +x "$tmp/loop-session"
ln -s "$tmp/loop-session" "$tmp/claude-loop"; ln -s "$tmp/loop-session" "$tmp/codex-loop"

# Only the drivers this suite started, and only while the PID still runs the loop.
loop_cleanup() {
  local f p
  for f in "$tmp"/*/loop.pid; do
    [ -f "$f" ] || continue
    p="$(cat "$f")"
    case "$(ps -p "$p" -o command= 2>/dev/null)" in */stages/loop*) kill "$p" 2>/dev/null ;; esac
  done
  sr_cleanup
}
trap loop_cleanup EXIT

# lscene NAME [ID:BLOCKERS]...: an L item with `## Build order` of the slices given (default ${FIRST} and ${SECOND}), autoloop on.
lscene() {
  local name="$1" s id blockers ids=""; shift
  [ "$#" -gt 0 ] || set -- ${FIRST}:- ${SECOND}:-
  scene "$name" "$@"
  export HOME="$S/home"; mkdir -p "$HOME" "$S/loop/act"; : >"$S/events"; : >"$S/notes"; : >"$S/loop/kinds"
  adapter '{}'
  printf 'Title: A thing\nSize: L (owner)\nAutoloop: on (owner, /planning, 2026-12-13)\nDoor: two-way (playtest, 2026-12-14)\n' >"$H/item.md"
  { printf 'Spec: approved\n\n## Build order\n'
    for s in "$@"; do
      id="${s%%:*}" blockers="${s#*:}"
      printf -- '- %s Slice %s' "$id" "$id"; [ "$blockers" = - ] || printf ' after %s' "${blockers//,/, }"; echo
      rm -rf "${H:?}/$id"
    done; } >"$H/planning-handoff.md"
  for s in "$@"; do ids="$ids ${s%%:*}"; done
  printf '#!/bin/sh\nprintf "%%s\\n" "$1" >>"%s"\n' "$S/notes" >"$S/notify"; chmod +x "$S/notify"
  export LS_H="$H" LS_REPO="$repo" LS_PWT="$pwt" LS_PARENT="$PARENT" LS_ITEM="$ITEM" LS_IDS="$ids"
  export AGENT_KIT_LOOP_CLAUDE="$tmp/claude-loop" AGENT_KIT_LOOP_CODEX="$tmp/codex-loop" AGENT_KIT_LOOP_NOTIFY="$S/notify"
  export AGENT_KIT_LOOP_MODEL=$STAGE_MODEL AGENT_KIT_LOOP_CRITIC_MODEL=critic-model
  export STARTED_BIN="$src/kit/bin/stages/started"
  loopact critic owner
}
# adapter EXTRA-JSON: the project's agent-kit.json, committed on main and on the integration branch.
adapter() {
  jq -n --arg ev "$S/events" --argjson extra "$1" '{check: "sh check.sh", environments: {dev: {branch: "main"}}, land: "true",
    code_host: {merge: "true"}, tracker: ({name: "fake", writes: "auto", moments: {
      "planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null,
      "release-checked": null, "released": null, "sent-back": null,
      "autoloop-stopped": ("echo autoloop-stopped >> " + $ev), "autoloop-resumed": ("echo autoloop-resumed >> " + $ev)}} + ($extra.tracker // {}))}' >"$repo/agent-kit.json"
  git -C "$repo" commit -qam adapter; git -C "$pwt" merge -q --ff-only main; BASE="$(git -C "$repo" rev-parse HEAD)"
}
loopact() { echo "$2" >"$S/loop/act/$1"; }   # loopact KIND[.K] ACTION
briefs_done() {   # the files the briefs session leaves
  local i
  for i in $LS_IDS; do
    mkdir -p "$H/$i"
    printf '## Goal\nSlice.\n## Done when\n1. There.\n## Must not break\nnone (x)\n## Decisions\nnone (x)\n## Seams\nnone (x)\n## Existing tests this change can break\nnone (x)\n' >"$H/$i/brief.md"
  done
  printf 'Integration branch: %s\nWorktree: %s\n' "$PARENT" "$pwt" >"$H/$SLICE_BRIEFS_FILE"
}
need_sr() { S="${S:-$tmp/${FUNCNAME[1]#scene_}}"; [ -x "$SR" ] && return 0; say "missing: kit/bin/slices/slice-run"; return 1; }
# lstart ARGS...: the loop from the main folder, in the background, ended by an alarm so that no scene hangs.
lstart() {
  (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$RUN_LIMIT" "$LOOP" "$@" </dev/null >"$S/out" 2>&1) &
  LPID=$!; echo "$LPID" >"$S/loop.pid"
}
lwait() { wait "$LPID" 2>/dev/null; rc=$?; out="$(cat "$S/out" 2>/dev/null)"; err=""; }
lrun() { lstart "$@"; lwait; }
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
kinds() { tr '\n' ' ' <"$S/loop/kinds" | sed 's/ $//'; }
want_kinds() { [ "$(kinds)" = "$1" ] || say "sessions of the loop: '$(kinds)', want '$1': $(tail -n "$TAIL_LINES" "$S/out" | tr '\n' ';')"; }
want_out() { want_in "output" "$1" "$out"; }
status() { cat "$H/loop-status.md" 2>/dev/null; }
want_status() { grep -qF -- "$1" "$H/loop-status.md" 2>/dev/null || say "loop-status.md lacks '$1': $(status | tr '\n' '|')"; }
lacks_status() { ! grep -qF -- "$1" "$H/loop-status.md" 2>/dev/null || say "loop-status.md has '$1'"; }
want_count() { local got; got="$(grep -c -- "$2" "$3" 2>/dev/null)"; [ "$got" = "$1" ] || say "'$2' $got times in ${3##*/}, want $1"; }
line_of() { grep -n -m 1 -- "$1" "$S/calls.log" | cut -d: -f1; }
last_of() { grep -n -- "$1" "$S/calls.log" | tail -n 1 | cut -d: -f1; }
before() {   # before LINE-NUMBER LINE-NUMBER LABEL
  { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]; } || say "order: $3: $(tr '\n' ';' <"$S/calls.log" | head -c "$SNIPPET")"
}
launched() { [ "$(starts)" -ge "$1" ]; }
# workers_up SLICE...: each has a worker at work whose PID the driver has recorded.
workers_up() { local i; for i in "$@"; do [ -f "$S/active.$i" ] && [ -f "$S/cwd.$i" ] && [ -n "$(rec "$i" pid)" ] || return 1; done; }
session_of() { awk 'take { print; exit } $0 == "--session-id" { take = 1 }' "$S/claude-$1.argv" 2>/dev/null; }

# --- 1. the three phases in order; slice-run's calls count toward no stage limit ----------------------------------------------
scene_order() {
  need_sr || return
  lscene order ${FIRST}:- ${SECOND}:- ${THIRD}:${FIRST}
  export AGENT_KIT_LOOP_MAX_STAGES="$THREE_STAGES"
  lrun "$ITEM"
  want_rc 0; want_out "$READY_LINE"; want_kinds "briefs finish playtest"
  before "$(line_of '^loop briefs')" "$(line_of '^claude slice=')" "a slice started before the briefs session"
  before "$(last_of '^claude slice=')" "$(line_of '^loop finish')" "the finish session started before the last slice"
  before "$(line_of '^loop finish')" "$(line_of '^loop playtest')" "playtest before finish"
  local i; for i in ${FIRST} ${SECOND} ${THIRD}; do merged_really "$i"; want_launches "$i" 1; done
  git -C "$repo" merge-base --is-ancestor "$(rec ${FIRST} merge)" "$(rec ${THIRD} head)" 2>/dev/null || say "${THIRD} started before ${FIRST} was merged"
  [ "$(cat "$S/loop/merged-at-finish" 2>/dev/null)" = "$THREE_SLICES" ] || say "the finish session started with $(cat "$S/loop/merged-at-finish" 2>/dev/null) slices merged"
  grep -q '^/build '"$ITEM"' slices:briefs' "$S/loop/prompt-briefs" 2>/dev/null || say "the briefs prompt: $(head -n 1 "$S/loop/prompt-briefs" 2>/dev/null)"
  grep -q '^/build '"$ITEM"' slices:finish' "$S/loop/prompt-finish" 2>/dev/null || say "the finish prompt: $(head -n 1 "$S/loop/prompt-finish" 2>/dev/null)"
  grep -qx stage-model "$S/claude-1.argv" 2>/dev/null || say "the worker did not get the build stage's model"
  [ "$(jq -r .runner "$H/slice-run/run.json" 2>/dev/null)" = claude ] || say "run.json runner is not claude"
  want_count "$THREE_SLICES" 'loop=1$' "$S/calls.log"
}

# --- 2. at most three at once, and the status while they run ------------------------------------------------------------------
scene_three() {
  need_sr || return
  lscene three ${FIRST}:- ${SECOND}:- ${THIRD}:- ${FOURTH}:-
  export AGENT_KIT_LOOP_MAX_STAGES="$THREE_STAGES"
  local i; for i in ${FIRST} ${SECOND} ${THIRD} ${FOURTH}; do act "$i" hold; done
  lstart "$ITEM"
  settle launched "$MAX_RUNNING" || say "no $MAX_RUNNING slices started"
  [ "$(starts)" = "$MAX_RUNNING" ] || say "$(starts) slices started at once, want $MAX_RUNNING"
  release ${FIRST}
  if settle grep -q '^Slices: 1 of '"$FOUR_SLICES"' merged; running ' "$H/loop-status.md"; then
    local line; line="$(grep '^Slices:' "$H/loop-status.md")"
    want_in "status" ${SECOND} "$line"; want_in "status" ${THIRD} "$line"
  else say "no 'Slices: 1 of 4 merged; running ...' in loop-status.md: $(status | tr '\n' '|')"; fi
  release
  lwait; want_rc 0; want_out "$READY_LINE"
  [ "$(sort -n "$S/atonce" 2>/dev/null | tail -n 1)" = "$MAX_RUNNING" ] || say "most at once: $(sort -n "$S/atonce" 2>/dev/null | tail -n 1)"
}

# --- 3. two slices stop, the others finish: one critic, one question; a rerun repeats it; answers let the item finish ----------
scene_stopped() {
  need_sr || return
  lscene stopped ${FIRST}:- ${SECOND}:- ${THIRD}:${FIRST} ${FOURTH}:-
  act ${SECOND} needsinput; act ${FOURTH}.1 blocked
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"
  merged_really ${FIRST}; merged_really ${THIRD}; want_state ${SECOND} stopped; want_state ${FOURTH} stopped
  local p; p="$(cat "$S/loop/prompt-critic" 2>/dev/null)"
  want_in "critic prompt" "Which colour for ${SECOND}?" "$p"; want_in "critic prompt" "Which database does slice ${FOURTH} use?" "$p"
  want_in "critic prompt" "$H/${SECOND}" "$p"; want_in "critic prompt" "$H/${FOURTH}" "$p"
  want_in "critic prompt (output of ${SECOND})" "$(rec ${SECOND} attempt_id)" "$p"
  [ -f "$H/stop-1.md" ] && [ ! -e "$H/stop-2.md" ] || say "want one stop file: $(ls "$H" | tr '\n' ' ')"
  want_status "$OWNER_STATE"; want_status "Question: $QUESTION"
  grep -qx "Stopped slice: ${SECOND} -" "$H/loop-status.md" || say "no 'Stopped slice: ${SECOND} -'"
  grep -qx "Stopped slice: ${FOURTH} -" "$H/loop-status.md" || say "no 'Stopped slice: ${FOURTH} -'"
  want_count 1 "$QUESTION" "$S/notes"; want_count 1 . "$S/notes"
  local n; n="$(starts)"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"; want_out "$QUESTION"; want_status "Question: $QUESTION"
  [ "$(starts)" = "$n" ] || say "a rerun without an answer started a worker"
  local i; for i in ${SECOND} ${FOURTH}; do (cd "$repo" && echo "Blue." | "$SR" "$ITEM" --answer "$i" >"$S/answer.$i" 2>&1) || say "--answer $i failed: $(cat "$S/answer.$i")"; done
  lrun "$ITEM"
  want_rc 0; want_out "$READY_LINE"; want_kinds "briefs critic finish playtest"
  for i in ${FIRST} ${SECOND} ${THIRD} ${FOURTH}; do merged_really "$i"; done
  grep -qx autoloop-resumed "$S/events" || say "autoloop-resumed was not announced"
}

# --- 4. a resolve: the loop answers each stopped slice itself and goes on -----------------------------------------------------
scene_resolve() {
  need_sr || return
  lscene resolve
  act ${SECOND} needsinput; loopact critic env
  lrun "$ITEM"
  want_rc 0; want_kinds "briefs critic resolver finish playtest"
  merged_really ${FIRST}; merged_really ${SECOND}
  local a; a="$(cat "$H"/${SECOND}/answer-1.md 2>/dev/null)"
  want_in "the answer of the loop" "$RESOLVED_PREFIX" "$a"; want_in "the answer of the loop" "$ENV_RECOMMENDATION" "$a"
  want_count 1 . "$S/notes"
  grep -qx autoloop-resumed "$S/events" || say "autoloop-resumed was not announced"
}
scene_resolve_cap() {
  need_sr || return
  lscene resolve_cap
  act ${SECOND} blocked; loopact critic env; export AGENT_KIT_LOOP_MAX_RESOLVES="$ONE_RESOLVE"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic resolver critic"
  want_launches ${SECOND} "$TWO"; want_status "$OWNER_STATE"; grep -qx "Stopped slice: ${SECOND} -" "$H/loop-status.md" || say "no 'Stopped slice: ${SECOND} -'"
}

# --- 5. each phase is picked from the files: a rerun goes on where it stopped -------------------------------------------------
scene_resume() {
  need_sr || return
  lscene resume
  briefs_done; loopact finish.1 nohandoff
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "finish critic"
  local n; n="$(starts)"
  lrun "$ITEM"
  want_rc 0; want_kinds "finish critic finish playtest"
  [ "$(starts)" = "$n" ] || say "a rerun after the slices started a worker again"
}
scene_driver_error() {   # slice-run cannot go on: the loop stops, and the finish session never starts
  need_sr || return
  lscene driver_error
  loopact briefs dirty
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"; want_status "$OWNER_STATE"
}

# A run that starts in the slices phase, before any session made the loop's worktree: the critic still needs it.
scene_slices_first() {
  need_sr || return
  lscene slices_first
  briefs_done; act ${SECOND} needsinput
  [ ! -e "$S/repo.worktrees/loop-$ITEM" ] || say "the loop's worktree is there before the run"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "critic"; want_state ${SECOND} stopped
  want_status "$OWNER_STATE"; want_status "Question: $QUESTION"; want_count 1 "$QUESTION" "$S/notes"
}

# --- 6. TERM halts the workers; the next run goes on on the same branches -----------------------------------------------------
scene_halt() {
  need_sr || return
  lscene halt
  local i; for i in ${FIRST} ${SECOND}; do act "$i" ok; act "$i.1" hang; done
  lstart "$ITEM"
  settle launched "$TWO" || say "the two slices did not start"
  settle workers_up ${FIRST} ${SECOND} || say "no worker on each slice"
  local p13 p14 w t0; p13="$(rec ${FIRST} pid)" p14="$(rec ${SECOND} pid)" w="$(cat "$S/active.13" 2>/dev/null)"
  t0="$(date +%s)"; kill -TERM "$LPID" 2>/dev/null; lwait
  want_rc "$EXIT_TERMINATED"
  [ $(($(date +%s) - t0)) -le "$HALT_LIMIT" ] || say "TERM took more than ${HALT_LIMIT}s"
  settle gone "$p13" && settle gone "$p14" && settle gone "$w" || say "a worker is still running after TERM"
  for i in ${FIRST} ${SECOND}; do want_state "$i" ready; [ "$(rec "$i" attempt)" = 1 ] || say "slice $i: attempt $(rec "$i" attempt) after a halt"; done
  want_kinds "briefs"
  lrun "$ITEM"
  want_rc 0; want_kinds "briefs finish playtest"
  for i in ${FIRST} ${SECOND}; do
    merged_really "$i"; want_launches "$i" "$TWO"
    [ "$(rec "$i" attempt)" = 1 ] && [ "$(rec "$i" branch)" = "$PARENT--$i" ] || say "slice $i went on with attempt $(rec "$i" attempt) on $(rec "$i" branch)"
  done
}

# --- 6b. slice-run fails while workers run: the loop halts them, since nobody would watch their limits any more ----------------
# break_slice_run: slices 14 and 15 hang; then the head of 13 gets no readable check, so slice-run cannot go on and ends
# with 1. Sets hung to the PIDs of the two hung workers and of their sessions.
break_slice_run() {
  local i
  act ${FIRST} hold; act ${SECOND} hang; act ${THIRD} hang
  lstart "$ITEM"
  settle workers_up ${FIRST} ${SECOND} ${THIRD} || say "no worker on each of the three slices"
  hung=""
  for i in ${SECOND} ${THIRD}; do hung="$hung $(rec "$i" pid) $(cat "$S/active.$i" 2>/dev/null)"; done
  "$1"
  echo "$NO_ADAPTER" >"$(cat "$S/cwd.13")/agent-kit.json"
  release ${FIRST}
  lwait
}
no_worker_left() {
  local p i
  for p in $hung; do settle gone "$p" || say "a worker of the failed run is still running (pid $p)"; done
  for i in ${SECOND} ${THIRD}; do want_state "$i" ready; [ "$(rec "$i" attempt)" = 1 ] || say "slice $i: the halted attempt counts"; done
}
scene_driver_fails_running() {
  need_sr || return
  lscene driver_fails_running ${FIRST}:- ${SECOND}:- ${THIRD}:-
  break_slice_run true
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"; want_status "$OWNER_STATE"
  want_in "slice-run ended with 1" "$CHECK_UNRUN" "$(cat "$S/loop/prompt-critic" 2>/dev/null)"
  no_worker_left
}
# The same when the loop itself then fails (exit 1): its status file cannot be written any more.
lock_item_folder() { chmod a-w "$H"; }
scene_loop_fails_running() {
  need_sr || return
  lscene loop_fails_running ${FIRST}:- ${SECOND}:- ${THIRD}:-
  break_slice_run lock_item_folder
  chmod u+w "$H"
  want_rc "$EXIT_FAIL"; want_kinds "briefs"
  no_worker_left
}
# start_elsewhere: a slice-run that is not the loop's, in the background, with the two workers hanging. Sets elsewhere, hung.
start_elsewhere() {
  local i
  act ${FIRST} hang; act ${SECOND} hang
  (cd "$repo" && exec perl -e 'alarm shift; exec @ARGV' "$RUN_LIMIT" "$SR" "$ITEM" --mode build --parent "$PARENT" --worktree "$pwt" \
    --runner claude --model "$STAGE_MODEL" --loop --timeout "$1" </dev/null >"$S/elsewhere" 2>&1) &
  elsewhere=$!; echo "$elsewhere" >>"$tmp/pids"
  settle workers_up ${FIRST} ${SECOND} || say "no worker on each slice: $(cat "$S/elsewhere")"
  hung=""
  for i in ${FIRST} ${SECOND}; do hung="$hung $(rec "$i" pid) $(cat "$S/active.$i" 2>/dev/null)"; done
}
# as_after_briefs: the files and the loop's worktree an earlier briefs session leaves, so that this run starts with slices.
as_after_briefs() { briefs_done; git -C "$repo" worktree add -q --detach "$S/repo.worktrees/loop-$ITEM" main; }
workers_live_on() {
  local p i
  for p in $hung; do alive "$p" || say "the loop stopped a worker that is not its own (pid $p)"; done
  for i in ${FIRST} ${SECOND}; do want_state "$i" running; done
}
scene_other_driver() {   # slice-run exits 2, another driver holds the lock: its workers live on
  need_sr || return
  lscene other_driver
  as_after_briefs
  start_elsewhere "$OTHER_DRIVER_TIMEOUT"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "critic"
  want_in "slice-run ended with 2" "$ALREADY_RUNNING" "$(cat "$S/loop/prompt-critic" 2>/dev/null)"
  workers_live_on
  alive "$elsewhere" || say "the other driver is gone"
  kill "$elsewhere" 2>/dev/null; wait "$elsewhere" 2>/dev/null
  (cd "$repo" && "$SR" "$ITEM" --halt >/dev/null 2>&1)
}
scene_refused_call() {   # slice-run exits 2 for a call that contradicts the run: nothing is halted
  need_sr || return
  lscene refused_call
  as_after_briefs
  start_elsewhere "$QUICK_WAIT"
  wait "$elsewhere" 2>/dev/null
  export AGENT_KIT_LOOP_MODEL="$OTHER_MODEL"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "critic"
  want_in "slice-run ended with 2" "$CONTRADICTS" "$(cat "$S/loop/prompt-critic" 2>/dev/null)"
  workers_live_on
  (cd "$repo" && "$SR" "$ITEM" --halt >/dev/null 2>&1)
}

# --- 7. a person stopped a worker from Lanify: the loop ends, with no critic and no notification ------------------------------
scene_lanify() {
  need_sr || return
  lscene lanify ${FIRST}:- ${SECOND}:${FIRST}
  adapter '{"tracker": {"name": "Lanify", "project": "DEM"}}'
  mkdir -p "$HOME/.config/lanify-connect"; echo "$LIVE_NOTE_SETUP" >"$HOME/.config/lanify-connect/setup.json"
  act ${FIRST} hang
  lstart "$ITEM"
  settle test -f "$S/claude-1.argv" || say "no worker started"
  settle test -f "$S/active.13" || say "no worker on ${FIRST}"
  local sid notes="$HOME/.config/lanify-connect/notes"; sid="$(session_of 1)"
  grep -q '"role": "Build"' "$notes/$sid.json" 2>/dev/null || say "no Build note under the worker's session id '$sid'"
  mkdir -p "$notes"; : >"$notes/$sid.stopped"; release ${FIRST}
  lwait
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs"; want_launches ${FIRST} 1; want_state ${FIRST} stopped
  want_status "$OWNER_STATE"; want_status "$STOP_LINE"; lacks_status "Question:"
  [ ! -s "$S/notes" ] || say "a notification was sent: $(cat "$S/notes")"
  grep -qx autoloop-stopped "$S/events" || say "autoloop-stopped was not announced"
}

# --- 7b. starting the loop again after that stop goes on with the stopped slice -----------------------------------------------
readonly RESTART_ANSWER_RE='started the loop again.*go on with the slice'
# lanify_scene NAME [ID:BLOCKERS]...: lscene with Lanify as the tracker and its connector set up.
lanify_scene() {
  lscene "$@"
  adapter '{"tracker": {"name": "Lanify", "project": "DEM"}}'
  mkdir -p "$HOME/.config/lanify-connect"; echo "$LIVE_NOTE_SETUP" >"$HOME/.config/lanify-connect/setup.json"
}
worker_sid() {   # worker_sid SLICE: the session id of the slice's latest worker
  local f
  f="$(grep -lx "Slice: $1" "$S"/claude-*.argv 2>/dev/null | sort -V | tail -n 1)"
  [ -z "$f" ] || awk 'take { print; exit } $0 == "--session-id" { take = 1 }' "$f"
}
stop_in_lanify() {   # stop_in_lanify SLICE: a person stops the worker that runs now
  local notes="$HOME/.config/lanify-connect/notes" sid
  settle test -f "$S/active.$1" || say "no worker on $1"
  sid="$(worker_sid "$1")"; [ -n "$sid" ] || say "no session id for the worker of $1"
  mkdir -p "$notes"; : >"$notes/$sid.stopped"; release "$1"
}
is_state() { [ "$(rec "$1" state)" = "$2" ]; }
want_stopped_by_request() {
  want_rc "$EXIT_OWNER_STOP"; want_state ${FIRST} stopped
  want_status "$OWNER_STATE"; want_status "$STOP_LINE"; lacks_status "Question:"
}
scene_lanify_restart() {
  need_sr || return
  lanify_scene lanify_restart ${FIRST}:- ${SECOND}:${FIRST}
  act ${FIRST}.1 hang; act ${FIRST}.2 hang
  lstart "$ITEM"
  stop_in_lanify ${FIRST}
  lwait; want_stopped_by_request; want_launches ${FIRST} 1
  rm -f "$S/release.$FIRST" "$S/active.$FIRST"
  lstart "$ITEM"   # started again: the slice goes on, and the person stops it again
  if settle test -f "$S/active.$FIRST"; then stop_in_lanify ${FIRST}; else say "the restart did not go on with slice ${FIRST}"; fi
  lwait; want_stopped_by_request; want_launches ${FIRST} "$TWO"; want_kinds "briefs"
  local a; a="$(cat "$H/${FIRST}/answer-1.md" 2>/dev/null)"
  grep -qi -- "$RESTART_ANSWER_RE" <<<"$a" || say "the answer of the restart: '$a'"
  [ ! -e "$H/${FIRST}/answer-2.md" ] || say "the slice was answered again in the run in which it was stopped"
  lrun "$ITEM"
  want_rc 0; want_out "$READY_LINE"; want_kinds "briefs finish playtest"
  merged_really ${FIRST}; merged_really ${SECOND}; want_launches ${FIRST} "$THREE_SLICES"
}
scene_lanify_other_reason() {   # the restart answers only the slice a person stopped
  need_sr || return
  lanify_scene lanify_other_reason ${FIRST}:- ${SECOND}:-
  act ${FIRST}.1 hang; act ${SECOND} needsinput
  lstart "$ITEM"
  settle is_state ${SECOND} stopped || say "slice ${SECOND} did not stop with its question"
  stop_in_lanify ${FIRST}
  lwait; want_stopped_by_request; want_state ${SECOND} stopped
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; merged_really ${FIRST}; want_state ${SECOND} stopped
  want_launches ${SECOND} 1; [ ! -e "$H/${SECOND}/answer-1.md" ] || say "slice ${SECOND} was answered: $(cat "$H/${SECOND}/answer-1.md")"
  want_status "Question: $QUESTION"; want_kinds "briefs critic"
}

# --- 8. --dry-run -------------------------------------------------------------------------------------------------------------
dry_is() { local got; got="$(printf '%s\n' "$out" | grep '^would run')"; [ "$got" = "$1" ] || say "dry run said '$(tr '\n' ';' <<<"$out")', want '$(tr '\n' ';' <<<"$1")'"; }
scene_dry() {
  lscene dry ${FIRST}:- ${SECOND}:- ${THIRD}:${FIRST}
  local slices="would run: slices of $ITEM (3, at most $MAX_RUNNING at a time)" rest
  rest="would run: build $ITEM (finish)
would run: playtest $ITEM"
  lrun "$ITEM" --dry-run; want_rc 0
  dry_is "would run: build $ITEM (briefs)
$slices
$rest"
  lrun "$ITEM" --dry-run --provider codex; want_rc 0
  dry_is "would run: build $ITEM
would run: playtest $ITEM"
  lrun "$ITEM" --dry-run --provider codex --t3-provider "$PROVIDER" --t3-model "$T3_MODEL"; want_rc 0
  dry_is "would run: build $ITEM (briefs)
$slices
$rest"
  briefs_done
  lrun "$ITEM" --dry-run; want_rc 0
  dry_is "$slices
$rest"
  [ "$(starts)" = 0 ] && [ ! -s "$S/loop/kinds" ] && [ ! -e "$H/slice-run" ] || say "--dry-run started something"
}

# --- 9. the two T3 flags ------------------------------------------------------------------------------------------------------
scene_flags() {
  lscene flags
  lrun "$ITEM" --t3-provider "$PROVIDER"; want_rc "$EXIT_USAGE"; want_out "--t3-model"
  lrun "$ITEM" --t3-model "$T3_MODEL"; want_rc "$EXIT_USAGE"; want_out "--t3-provider"
  lrun "$ITEM" --t3-provider "$PROVIDER" --t3-model; want_rc "$EXIT_USAGE"
  [ "$(starts)" = 0 ] && [ ! -s "$S/loop/kinds" ] || say "a refused call started something"
}
scene_t3() {
  need_sr || return
  lscene t3
  act ${SECOND} needsinput
  lrun "$ITEM" --t3-provider "$PROVIDER" --t3-model "$T3_MODEL"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"
  want_count "$TWO" '^t3 start slice=' "$S/calls.log"; want_count 0 '^claude slice=' "$S/calls.log"
  local argv; argv="$(cat "$S"/t3-*.argv 2>/dev/null | tr '\n' ' ')"
  want_in "t3 arguments" "--provider $PROVIDER" "$argv"; want_in "t3 arguments" "--model $T3_MODEL" "$argv"
  [ "$(jq -r .runner "$H/slice-run/run.json" 2>/dev/null)" = t3 ] || say "run.json runner is not t3"
  local thread; thread="$(rec ${SECOND} thread)"
  { [ -n "$thread" ] && grep -qx "Stopped slice: ${SECOND} $thread" "$H/loop-status.md"; } || say "no 'Stopped slice: ${SECOND} <thread>': $(status | tr '\n' '|')"
  want_in "critic prompt" "$thread" "$(cat "$S/loop/prompt-critic" 2>/dev/null)"
  (cd "$repo" && echo "Blue." | "$SR" "$ITEM" --answer ${SECOND} >"$S/answer" 2>&1) || say "--answer failed: $(cat "$S/answer")"
  lrun "$ITEM" --t3-provider "$PROVIDER" --t3-model "$T3_MODEL"
  want_rc 0; want_kinds "briefs critic finish playtest"; merged_really ${FIRST}; merged_really ${SECOND}
  [ "$(sends ${SECOND})" = 1 ] || say "the answer did not go to the thread of ${SECOND}"
}

# --- 10. Codex: with the T3 flags the slices are threads; without them one session builds them all ----------------------------
scene_codex() {
  lscene codex
  lrun "$ITEM" --provider codex
  want_rc 0; want_kinds "build playtest"
  ! grep -q 'slices:' "$S/loop/prompts" || say "codex without T3 got a slices prompt"
  [ "$(starts)" = 0 ] && [ ! -e "$H/slice-run" ] || say "codex without T3 started slice workers"
}
scene_codex_t3() {
  need_sr || return
  lscene codex_t3
  lrun "$ITEM" --provider codex --t3-provider "$PROVIDER" --t3-model "$T3_MODEL"
  want_rc 0; want_kinds "briefs finish playtest"
  want_count "$TWO" '^t3 start slice=' "$S/calls.log"
  grep -q '^\$build '"$ITEM"' slices:briefs' "$S/loop/prompt-briefs" 2>/dev/null || say "the Codex briefs prompt: $(head -n 1 "$S/loop/prompt-briefs" 2>/dev/null)"
}

# --- 11. today's behaviour stays for every other item -------------------------------------------------------------------------
plain_build() {   # plain_build: one `/build N` session, then playtest, and no slice worker
  lrun "$ITEM"
  want_rc 0; want_kinds "build playtest"
  grep -qx "/build $ITEM" "$S/loop/prompt-build" 2>/dev/null || say "the build prompt: $(head -n 1 "$S/loop/prompt-build" 2>/dev/null)"
  [ "$(starts)" = 0 ] && [ ! -e "$H/slice-run/run.json" ] || say "slice workers ran"
}
scene_small() {
  lscene small
  sed 's/^Size: L/Size: S/' "$H/item.md" >"$S/item" && cp "$S/item" "$H/item.md"
  plain_build
}
scene_one_slice() { lscene one_slice ${FIRST}:-; plain_build; }
scene_old_way() {
  lscene old_way
  printf 'Slices done: one\nIntegration branch: %s\n' "$PARENT" >"$H/build-progress.md"
  plain_build
}
scene_not_ready() {   # after a not-ready verdict the handoff is there: one plain build session
  lscene not_ready
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$PARENT" "$(git -C "$repo" rev-parse "$PARENT")" >"$H/playtest-handoff.md"
  printf '# Playtest\n\nA line failed.\n\nHead: %s\nVerdict: not ready\n' "$(git -C "$repo" rev-parse "$PARENT")" >"$H/playtest.md"
  plain_build
}

# --- 12. the briefs session ends without what it owes -------------------------------------------------------------------------
briefs_stop() {   # briefs_stop ACTION [SLICE-THE-REASON-NAMES]
  lscene "briefs_$1"
  loopact briefs "$1"
  lrun "$ITEM"
  want_rc "$EXIT_OWNER_STOP"; want_kinds "briefs critic"
  local line; line="$(grep -m 1 -- "$BRIEFS_STOP" "$S/loop/prompt-critic" 2>/dev/null)"
  [ -n "$line" ] || say "the critic was not told '$BRIEFS_STOP'"
  [ -z "${2:-}" ] || want_in "the reason names the slice" "$2" "${line#*"$BRIEFS_STOP"}"
  [ "$(starts)" = 0 ] || say "a slice started without its briefs"
}
scene_briefs_nothing() { briefs_stop nothing; }
scene_briefs_partial() { briefs_stop partial ${SECOND}; }
scene_briefs_bad() { briefs_stop badbrief ${SECOND}; }

export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SESSION_LIMIT"
scenes order three stopped resolve resolve_cap resume driver_error slices_first halt driver_fails_running loop_fails_running other_driver refused_call lanify lanify_restart lanify_other_reason dry flags t3 codex codex_t3 small one_slice old_way not_ready \
  briefs_nothing briefs_partial briefs_bad
[ "$fails" = 0 ] && echo "loop-slices: all tests pass"
exit "$((fails > 0))"
