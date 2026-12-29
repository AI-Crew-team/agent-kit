#!/usr/bin/env bash
# kit/bin/stages/loop and the Lanify connector. A stage is a headless session of Claude or Codex, which the connector shows by itself, so
# the loop reports nothing. It still notices a person's stop: it knows each session's id (claude --session-id, the thread id in codex's
# JSON), asks `stages/live-note stopped ID` when the session ends, and then ends what the stage left, keeps uncommitted work, starts no
# critic and writes `State: stopped (owner)`. When the loop itself ends a session (time limit, stall) it writes `end FAILED` to the note
# of that session first. Every session is a STUB (one script that plays `claude` or `codex` by its name); no model, no server, no
# real home: HOME is a temp folder with a made-up connector folder.
source "$(dirname "$0")/../lib/lib.sh"
readonly ITEM=7
readonly EXIT_OWNER_STOP=5
readonly LIMIT_LONG=60
readonly SLEEP_STAGE=90
readonly SHORT_STAGE_TIMEOUT=2
readonly SHORT_STALL=2
readonly DRIVER_STAGE_TIMEOUT=60
readonly DRIVER_STALL=60
readonly KILL_FACTOR=4
readonly SHORT_WAIT_SECONDS=0.2
readonly KILL_GRACE_SECONDS=0.3
readonly SIGKILL=9
readonly LOOP_TICKS_PER_SECOND=5
readonly SNIPPET=300
readonly CALL_SECOND=2 CALL_THIRD=3
readonly UUID_RE='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
readonly STOP_LINE="Stopped by: a stop request in Lanify"
readonly STATE_STOPPED="State: stopped (owner)"
readonly STOP_MESSAGE="loop: #$ITEM stopped by a request in Lanify"
readonly FAILED_NOTE='{"role": "Build", "task": "DEM-7", "end": "FAILED"}'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
# shellcheck disable=SC2329 # The EXIT trap invokes this function.
cleanup() {
  for f in "$tmp"/*/stub/*/sleeper.pid; do [ -f "$f" ] && reap "$(cat "$f")"; done
  for f in "$tmp"/*/stub/driver.pid; do [ -f "$f" ] && reap_driver "$(cat "$f")"; done
  rm -rf "$tmp"
}
# shellcheck disable=SC2329 # The EXIT trap invokes cleanup, which calls this function.
reap_driver() { case "$(ps -p "$1" -o command= 2>/dev/null)" in */stages/loop*) kill "$1" 2>/dev/null; sleep "$KILL_GRACE_SECONDS"; kill -"$SIGKILL" "$1" 2>/dev/null ;; esac; return 0; }
reap() { case "$(ps -p "$1" -o command= 2>/dev/null)" in *"sleep $SLEEP_STAGE"*|*codex-stub*|*claude-stub*) kill "$1" 2>/dev/null; sleep "$SHORT_WAIT_SECONDS"; kill -"$SIGKILL" "$1" 2>/dev/null ;; esac; return 0; }
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LOOP CLAUDE_CONFIG_DIR CODEX_HOME CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID AGENT_KIT_LIVE_NOTE
for v in $(env | sed -n 's/=.*//;/^AGENT_KIT_LOOP_/p'); do unset "$v"; done
loop="$src/kit/bin/stages/loop"; live_note="$src/kit/bin/stages/live-note"
export STARTED_BIN="$src/kit/bin/stages/started"
orig_path="$PATH"
[ -x "$loop" ] || { echo "  kit/bin/stages/loop is missing or not executable"; exit 1; }
connector="$HOME/.config/lanify-connect"; notes="$connector/notes"

# --- the stub ------------------------------------------------------------------------------------------------------------------------
# What a session does is the file script/<kind>.<k> (k counts the sessions of that kind), else script/<kind>.default, else `ok`.
#   ok         the stage's own files, then a clean end
#   stop       a person stopped it: the connector's .stopped file for the session, a half-done stage (a dirty file), exit 1
#   stop0      the same, but the turn ended with exit 0 and no handoff
#   stopfirst  the stage finished its work, then the stop came: the handoff is there, the file is there, exit 0
#   stop0 and stopnotready: the same for any session (a playtest that wrote a not-ready verdict): the stage's own gate did not pass
#   resolve    (critic) a diagnosis that the loop may resolve
#   sleepstop  as sleep, but the connector's .stopped file is there at once: a stopped session that hangs
#   crash      exit 1 with an error result
#   sleep      note the role and the task as a stage does, then sleep until the loop ends it
#   owner      (critic) a diagnosis that ends the loop with a question for the owner
mkdir -p "$tmp/real"
cat >"$tmp/real/agent-stub" <<'STUB'
#!/bin/bash
me="$(basename "$0")"; case "$me" in codex*) mode=codex ;; *) mode=claude ;; esac
d="${STUB_DIR:?}/$mode"; mkdir -p "$d"; H="$STUB_HANDOFF"; notes="$HOME/.config/lanify-connect/notes"
n=1; [ -f "$d/calls" ] && n=$(( $(cat "$d/calls") + 1 )); echo "$n" >"$d/calls"
for a in "$@"; do printf 'ARG:%s\n' "${a//$'\n'/ }"; done >"$d/call-$n.argv"
echo "CLAUDE=${CLAUDE_CODE_SESSION_ID-unset} CODEX=${CODEX_THREAD_ID-unset} AGY=${ANTIGRAVITY_CONVERSATION_ID-unset} GROK=${GROK_SESSION_ID-unset} TOOL=${AGENT_KIT_TOOL-unset}" >"$d/call-$n.env"
prompt=""; sid=""
if [ "$mode" = codex ]; then
  if [ $# -gt 0 ]; then prompt="${!#}"; fi
  sid="stub-$n"
else
  prev=""; for a in "$@"; do [ "$prev" = -p ] && prompt="$a"; [ "$prev" = --session-id ] && sid="$a"; prev="$a"; done
fi
case "$prompt" in
  '$build '*|'/build '*) kind=build ;;
  '$playtest '*|'/playtest '*) kind=playtest ;;
  *"Carry out the recommendation"*) kind=resolver ;;
  *stop-*.md*) kind=critic ;;
  *) echo "stub: no kind for the prompt: ${prompt:0:80}" >&2; exit 99 ;;
esac
echo "$kind" >>"$d/kinds"
echo "$sid" >>"$d/sids"
echo "$$" >"$d/call-$n.pid"
printf '%s' "$prompt" >"$d/call-$n.prompt"
echo "session $mode $kind" >>"$EVENTS"
k=1; [ -f "$d/count-$kind" ] && k=$(( $(cat "$d/count-$kind") + 1 )); echo "$k" >"$d/count-$kind"
act=ok
for f in "$d/script/$kind.$k" "$STUB_DIR/script/$kind.$k" "$STUB_DIR/script/$kind.default"; do [ -f "$f" ] && { act="$(cat "$f")"; break; }; done
emit_start() {
  if [ "$mode" = codex ]; then printf '{"type":"thread.started","thread_id":"%s"}\n{"type":"turn.started"}\n' "$sid"
  else printf '{"type":"system","subtype":"init"}\n'; fi
}
emit_end() {   # emit_end ok|fail
  if [ "$mode" = codex ]; then
    if [ "$1" = ok ]; then
      jq -nc --arg t "stub $kind $k" '{type: "item.completed", item: {id: "item_0", type: "agent_message", text: $t}}'
      printf '{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'
    else printf '{"type":"turn.failed","error":{"message":"stub failed"}}\n'; fi
  else
    printf '{"type":"result","subtype":"success","is_error":%s,"result":"stub %s %s"}\n' "$([ "$1" = ok ] && echo false || echo true)" "$kind" "$k"
  fi
}
tip() { git -C "$STUB_MAIN" rev-parse "$STUB_BRANCH"; }
handoff() { [ -f "$H/playtest.md" ] && sleep 1.1
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$STUB_BRANCH" "$(tip)" >"$H/playtest-handoff.md"; }
# The connector's own rule: it writes <id>.stopped only for a session that already has a note.
stopped_by_person() { [ -f "$notes/$sid.json" ] && : >"$notes/$sid.stopped"; return 0; }
# What the stage's first script does (a hand-over gate, or a moment): ask for a role of the same item.
stage_script() { [ "$mode" = claude ] && (cd "${STUB_WT:?}" && CLAUDE_CODE_SESSION_ID="$sid" "$STUB_LIVE_NOTE" role "$1" "$STUB_ITEM"); return 0; }
stopfile() { local sf; sf="$(printf '%s' "$prompt" | grep -Eo "[^ \`\"'()<>]*stop-[0-9]+\.md" | head -1)"; case "$sf" in /*) ;; *) sf="$H/${sf##*/}" ;; esac; echo "$sf"; }
emit_start
case "$kind:$act" in
  build:ok) stage_script Playtest; handoff; emit_end ok; exit 0 ;;
  build:stop|playtest:stop) echo work >dirty.txt; stopped_by_person; emit_end fail; exit 1 ;;
  build:stop0|playtest:stop0|critic:stop0|resolver:stop0) echo work >dirty.txt; stopped_by_person; emit_end ok; exit 0 ;;
  playtest:stopnotready) echo work >dirty.txt; printf '# Playtest\n\nA line failed.\n\nHead: %s\nVerdict: not ready\n' "$(tip)" >"$H/playtest.md"; stopped_by_person; emit_end ok; exit 0 ;;
  critic:resolve)
    sf="$(stopfile)"; text=$'Cause: environment\nVerdict: resolve\nRecommendation: Start the server.\n'
    if [ "$mode" = codex ]; then jq -nc --arg t "$text" '{type: "item.completed", item: {id: "item_0", type: "agent_message", text: $t}}'; printf '{"type":"turn.completed"}\n'
    else printf '%s' "$text" >"$sf"; emit_end ok; fi
    exit 0 ;;
  build:stopfirst) handoff; stopped_by_person; emit_end ok; exit 0 ;;
  build:crash) echo "stub: the build session crashed" >&2; emit_end fail; exit 1 ;;
  build:sleep|playtest:sleep) echo "$$" >"$d/sleeper.pid"; exec sleep 90 ;;
  build:sleepstop) echo work >dirty.txt; stopped_by_person; echo "$$" >"$d/sleeper.pid"; exec sleep 90 ;;   # 90 is SLEEP_STAGE (this heredoc is quoted)
  playtest:ok) stage_script Playtest; printf '# Playtest\n\nEvery line passed.\n\nHead: %s\nVerdict: ready\n' "$(tip)" >"$H/playtest.md"; emit_end ok; exit 0 ;;
  critic:owner)
    sf="$(stopfile)"; text=$'Cause: product decision\nVerdict: owner\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n\nBoth are fine.\n'
    if [ "$mode" = codex ]; then jq -nc --arg t "$text" '{type: "item.completed", item: {id: "item_0", type: "agent_message", text: $t}}'; printf '{"type":"turn.completed"}\n'
    else printf '%s' "$text" >"$sf"; emit_end ok; fi
    exit 0 ;;
  critic:stop) stopped_by_person; emit_end fail; exit 1 ;;
  resolver:ok) printf '\n## Done\nDid it.\n' >>"$(stopfile)"; emit_end ok; exit 0 ;;
esac
echo "stub: no action '$act' for $kind" >&2; exit 99
STUB
chmod +x "$tmp/real/agent-stub"
ln -s "$tmp/real/agent-stub" "$tmp/claude-stub"; ln -s "$tmp/real/agent-stub" "$tmp/codex-stub"

# --- a scene: a made-up project (item 7, size S, autoloop on) with a Lanify tracker --------------------------------------------------
new_scene() {
  S="$tmp/$1"; repo="$S/repo"; H="$repo/private/features/7-x"; wt="$S/repo.worktrees/loop-7"
  EV="$S/events"; NOTES="$S/notes"; STUB_DIR="$S/stub"
  mkdir -p "$STUB_DIR/script" "$S/state" "$connector"; echo '{"/a": {"written": "0"}}' >"$connector/setup.json"; rm -rf "$notes"; : >"$EV"; : >"$NOTES"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  echo one >"$repo/f"
  jq -n --arg ev "$EV" '{
    environments: {dev: {branch: "main"}},
    land: "true", code_host: {merge: "true"},
    tracker: {name: "Lanify", project: "DEM", writes: "auto", moments: {
      "planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null,
      "release-checked": null, "released": null, "sent-back": null,
      "autoloop-stopped": ("echo moment autoloop-stopped <N> >> " + $ev),
      "autoloop-resumed": ("echo moment autoloop-resumed <N> >> " + $ev)}}}' >"$repo/agent-kit.json"
  git -C "$repo" add agent-kit.json f; git -C "$repo" commit -q -m first
  git -C "$repo" checkout -q -b feature/7-x; echo work >"$repo/w"; git -C "$repo" add w; git -C "$repo" commit -q -m work
  git -C "$repo" checkout -q main
  mkdir -p "$H"
  printf 'Title: A thing\nSize: S (owner, /planning, 2026-12-13)\nAutoloop: on (owner, /planning, 2026-12-13)\nDoor: two-way (playtest, 2026-12-14)\n' >"$H/item.md"
  # shellcheck disable=SC2016 # The generated script expands its own argument.
  printf '#!/bin/sh\nprintf "%%s\\n" "$1" >>"%s"\necho "notify $1" >>"%s"\n' "$NOTES" "$EV" >"$S/notify"; chmod +x "$S/notify"
  export STUB_WT="$wt" STUB_LIVE_NOTE="$live_note" STUB_ITEM="$ITEM"
  export STUB_DIR STUB_HANDOFF="$H" STUB_MAIN="$repo" STUB_BRANCH=feature/7-x EVENTS="$EV"
  export AGENT_KIT_LOOP_CLAUDE="$tmp/claude-stub" AGENT_KIT_LOOP_CODEX="$tmp/codex-stub" AGENT_KIT_LOOP_NOTIFY="$S/notify"
  export AGENT_KIT_LOOP_MODEL=stage-model AGENT_KIT_LOOP_CRITIC_MODEL=critic-model
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$DRIVER_STAGE_TIMEOUT" AGENT_KIT_LOOP_STALL="$DRIVER_STALL"
  export AGENT_KIT_CHECK_LOG="$S/state/checks.jsonl" PATH="$orig_path"
  unset AGENT_KIT_LOOP_MAX_RESOLVES AGENT_KIT_LOOP_MAX_STAGES AGENT_KIT_PROJECT AGENT_KIT_LOOP
}
bad() { echo "  $*"; fails=$((fails+1)); }
script() { echo "$2" >"$STUB_DIR/script/$1"; }   # script KIND.K ACTION
drive() {   # drive LIMIT-SECONDS ARGS...: run the driver, kill it by PID at 4 times the limit
  local limit=$(( $1 * KILL_FACTOR )) t=0 pid; shift
  ( cd "$repo" && exec "$loop" "$@" >"$S/out" 2>&1 ) & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$SHORT_WAIT_SECONDS"; t=$((t + 1))
    if [ "$t" -ge $((limit * LOOP_TICKS_PER_SECOND)) ]; then
      kill "$pid" 2>/dev/null; sleep "$KILL_GRACE_SECONDS"; kill -"$SIGKILL" "$pid" 2>/dev/null
      bad "$* (${S##*/}): the driver ran past ${limit}s and was killed"; break
    fi
  done
  wait "$pid" 2>/dev/null; rc=$?
  out="$(cat "$S/out" 2>/dev/null)"
}
kinds_of() { [ -f "$STUB_DIR/$1/kinds" ] && tr '\n' ' ' <"$STUB_DIR/$1/kinds" | sed 's/ $//'; return 0; }
kinds_are() { local got; got="$(kinds_of "$2")"; [ "$got" = "$3" ] || bad "$1: $2 sessions were '$got', want '$3'"; }
state1() { sed -n 1p "$H/loop-status.md" 2>/dev/null; }
status_has() { grep -qF -- "$2" "$H/loop-status.md" 2>/dev/null || bad "$1: loop-status.md lacks '$2': $(head -c "$SNIPPET" "$H/loop-status.md" 2>/dev/null | tr '\n' '|')"; }
status_lacks() { ! grep -qF -- "$2" "$H/loop-status.md" 2>/dev/null || bad "$1: loop-status.md has '$2'"; }
event_has() { grep -qF -- "$2" "$EV" || bad "$1: no event '$2': $(tr '\n' '|' <"$EV")"; }
event_lacks() { ! grep -qF -- "$2" "$EV" || bad "$1: event '$2' happened"; }
nothing_made() { [ ! -e "$connector" ] && [ -z "$(ls -A "$HOME/.config" 2>/dev/null)" ]; }   # the loop made no connector folder
sid_of() { sed -n "${2:-1}p" "$STUB_DIR/$1/sids" 2>/dev/null; }   # sid_of MODE [CALL]
note_of() { cat "$notes/$1.json" 2>/dev/null; }
# stopped LABEL MODE: the common shape of a stop by a person: exit 5, the status, no critic, no notification, nothing made in the notes by the loop
stopped_shape() {
  local l="$1" m="$2"
  check "$l: exit" "$EXIT_OWNER_STOP" "$rc"
  contains "$l: the line" "$STOP_MESSAGE" "$out"
  [ "$(state1)" = "$STATE_STOPPED" ] || bad "$l: state is '$(state1)'"
  status_has "$l" "$STOP_LINE"; status_has "$l" "Work: uncommitted changes stay in $wt"; status_lacks "$l" "Question:"
  event_has "$l" "moment autoloop-stopped $ITEM"; event_lacks "$l" "notify"
  case "$(kinds_of "$m")" in *critic*|*resolver*) bad "$l: a critic or resolver was started: $(kinds_of "$m")" ;; esac
  [ -s "$wt/dirty.txt" ] || bad "$l: the uncommitted file did not stay"
}

# --- 1. a whole flow: every claude session gets its own id and a note with its role from its launch --------------------------------------------------
s_flow() {
  new_scene flow
  drive "$LIMIT_LONG" "$ITEM"; check "flow: exit" 0 "$rc"
  contains "flow: the last line" "loop: #$ITEM ready for merge" "$out"
  kinds_are "flow" claude "build playtest"
  local a b; a="$(sid_of claude 1)"; b="$(sid_of claude $CALL_SECOND)"
  [[ $a =~ $UUID_RE ]] || bad "flow: the build's --session-id '$a' is no UUID"
  [[ $b =~ $UUID_RE ]] || bad "flow: the playtest's --session-id '$b' is no UUID"
  [ "$a" != "$b" ] || bad "flow: two sessions share the id $a"
  [ "$(note_of "$a")" = '{"role": "Build", "task": "DEM-7"}' ] || bad "flow: the build's note is '$(note_of "$a")': the stage's own hand-over must not change the role"
  [ "$(note_of "$b")" = '{"role": "Playtest", "task": "DEM-7"}' ] || bad "flow: the playtest's note is '$(note_of "$b")'"
  [ "$(state1)" = "State: ready" ] || bad "flow: state '$(state1)'"
}

# --- 2. a person's stop ---------------------------------------------------------------------------------------------------------------------
s_stop_claude() {
  new_scene stop; script build.default stop
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "stop (claude, exit 1)" claude
  kinds_are "stop (claude)" claude "build"
  new_scene stop0; script build.default stop0
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "stop (claude, a turn that ended with exit 0 and no handoff)" claude
  kinds_are "stop0 (claude)" claude "build"
  new_scene stopfirst; script build.default stopfirst
  drive "$LIMIT_LONG" "$ITEM"
  check "stop that came after the stage finished: exit" "$EXIT_OWNER_STOP" "$rc"
  [ "$(state1)" = "$STATE_STOPPED" ] || bad "stopfirst: state is '$(state1)'"
  kinds_are "stopfirst" claude "build"
  [ -f "$H/playtest-handoff.md" ] || bad "stopfirst: the finished stage's handoff is gone"
  new_scene stop-playtest; script playtest.default stop
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "stop in the playtest" claude
  kinds_are "stop in the playtest" claude "build playtest"
  new_scene stop-critic; script build.default crash; script critic.default stop
  drive "$LIMIT_LONG" "$ITEM"
  check "stop of the critic: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "stop of the critic" claude "build critic"
  [ "$(state1)" = "$STATE_STOPPED" ] || bad "stop of the critic: state is '$(state1)'"
  status_has "stop of the critic" "$STOP_LINE"
}
s_stop_exit0() {   # a stopped headless session exits 0: only a stage whose gate passed counts as finished
  new_scene stop0-playtest; script playtest.default stop0
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "exit 0, playtest with no playtest.md" claude
  kinds_are "exit 0, playtest with no playtest.md" claude "build playtest"
  new_scene stop0-notready; script playtest.default stopnotready
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "exit 0, playtest with a not-ready verdict" claude
  kinds_are "exit 0, playtest with a not-ready verdict" claude "build playtest"
  new_scene stop0-critic; script build.default crash; script critic.default stop0
  drive "$LIMIT_LONG" "$ITEM"; check "exit 0, critic with no diagnosis: exit" "$EXIT_OWNER_STOP" "$rc"; [ "$(state1)" = "$STATE_STOPPED" ] || bad "exit 0, critic with no diagnosis: state is '$(state1)'"; status_has "exit 0, critic with no diagnosis" "$STOP_LINE"; status_lacks "exit 0, critic with no diagnosis" "Question:"
  kinds_are "exit 0, critic" claude "build critic"
  new_scene stop0-resolver; script build.default crash; script critic.default resolve; script resolver.default stop0
  drive "$LIMIT_LONG" "$ITEM"; check "exit 0, resolver that did nothing: exit" "$EXIT_OWNER_STOP" "$rc"; [ "$(state1)" = "$STATE_STOPPED" ] || bad "exit 0, resolver that did nothing: state is '$(state1)'"; status_has "exit 0, resolver that did nothing" "$STOP_LINE"; status_lacks "exit 0, resolver that did nothing" "Question:"
  kinds_are "exit 0, resolver" claude "build critic resolver"
}
s_codex_silent() {   # Codex runs with its hooks off, so the connector never sees it: the loop writes no note and asks for no stop
  new_scene codex-flow
  mkdir -p "$notes"; : >"$notes/stub-1.stopped"
  drive "$LIMIT_LONG" "$ITEM" --provider codex; check "codex: a whole flow goes on whatever .stopped says" 0 "$rc"
  kinds_are "codex flow" codex "build playtest"
  [ ! -e "$notes/stub-1.json" ] || bad "codex: the loop wrote a note: $(ls "$notes")"
  new_scene codex-crash; script build.default crash; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM" --provider codex; check "codex: a crash goes to the critic" "$EXIT_OWNER_STOP" "$rc"
  [ ! -e "$notes" ] || bad "codex crash: the loop wrote into the notes folder: $(ls "$notes")"
  new_scene codex-timeout; script build.default sleep; script critic.default owner
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  drive "$LIMIT_LONG" "$ITEM" --provider codex; check "codex: a time limit goes to the critic" "$EXIT_OWNER_STOP" "$rc"
  [ ! -e "$notes" ] || bad "codex time limit: the loop wrote into the notes folder: $(ls "$notes")"
}
s_session_env() {   # a child gets the session id of its own tool only
  new_scene env
  CODEX_THREAD_ID=outer-codex ANTIGRAVITY_CONVERSATION_ID=outer-agy GROK_SESSION_ID=outer-grok CLAUDE_CODE_SESSION_ID=outer-claude drive "$LIMIT_LONG" "$ITEM"
  check "env: a whole flow" 0 "$rc"
  local f; for f in "$STUB_DIR"/claude/call-*.env; do
    case "$(cat "$f")" in *CODEX=unset*AGY=unset*GROK=unset*TOOL=claude*) ;; *) bad "claude child sees another tool's session id: $(cat "$f")" ;; esac
  done
  new_scene env-codex
  CODEX_THREAD_ID=outer-codex ANTIGRAVITY_CONVERSATION_ID=outer-agy GROK_SESSION_ID=outer-grok CLAUDE_CODE_SESSION_ID=outer-claude drive "$LIMIT_LONG" "$ITEM" --provider codex
  check "env (codex): a whole flow" 0 "$rc"
  for f in "$STUB_DIR"/codex/call-*.env; do
    case "$(cat "$f")" in CLAUDE=unset*AGY=unset*GROK=unset*TOOL=codex) ;; *) bad "codex child sees another tool's session id: $(cat "$f")" ;; esac
  done
}
s_stop_at_launch() {   # every session has a note from its launch, so a stop of a resolver, a critic or an early build is not missed
  new_scene stop-resolver; script build.default crash; script critic.default resolve; script resolver.default stop
  drive "$LIMIT_LONG" "$ITEM"; check "stop of the resolver: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "stop of the resolver" claude "build critic resolver"
  [ "$(state1)" = "$STATE_STOPPED" ] || bad "stop of the resolver: state is '$(state1)'"
  [ "$(note_of "$(sid_of claude $CALL_SECOND)")" = '{"role": "Critic", "task": "DEM-7"}' ] || bad "the critic's note is '$(note_of "$(sid_of claude $CALL_SECOND)")'"
  [ "$(note_of "$(sid_of claude $CALL_THIRD)")" = '{"role": "Resolver", "task": "DEM-7"}' ] || bad "the resolver's note is '$(note_of "$(sid_of claude $CALL_THIRD)")'"
  new_scene stop-hang; script build.default sleepstop
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  drive "$LIMIT_LONG" "$ITEM"; stopped_shape "a stopped session that hangs past the time limit" claude
  kinds_are "stopped and hanging" claude "build"
  [ "$(note_of "$(sid_of claude 1)")" = '{"role": "Build", "task": "DEM-7"}' ] || bad "stopped and hanging: the note is '$(note_of "$(sid_of claude 1)")' (no end FAILED for a stop)"
  new_scene stop-stall; script build.default sleepstop
  export AGENT_KIT_LOOP_STALL="$SHORT_STALL"
  drive "$LIMIT_LONG" "$ITEM"; check "stopped and stalled: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "stopped and stalled" claude "build"
  status_has "stopped and stalled" "$STOP_LINE"
}
s_stop_other_session() {   # a stop of some other session does not stop this loop
  new_scene other
  mkdir -p "$notes"; : >"$notes/some-other-session.stopped"
  drive "$LIMIT_LONG" "$ITEM"; check "another session's stop: exit" 0 "$rc"
  kinds_are "another session's stop" claude "build playtest"
}

# --- 3. the loop ends a session itself: end FAILED first --------------------------------------------------------------------------------------
s_failed_end() {
  new_scene timeout; script build.default sleep; script critic.default owner
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  drive "$LIMIT_LONG" "$ITEM"; check "time limit (claude): exit" "$EXIT_OWNER_STOP" "$rc"
  [ "$(note_of "$(sid_of claude 1)")" = "$FAILED_NOTE" ] || bad "time limit (claude): the note is '$(note_of "$(sid_of claude 1)")'"
  status_has "time limit (claude)" "Question:"
  new_scene stall; script build.default sleep; script critic.default owner
  export AGENT_KIT_LOOP_STALL="$SHORT_STALL"
  drive "$LIMIT_LONG" "$ITEM"; check "stall (claude): exit" "$EXIT_OWNER_STOP" "$rc"
  [ "$(note_of "$(sid_of claude 1)")" = "$FAILED_NOTE" ] || bad "stall (claude): the note is '$(note_of "$(sid_of claude 1)")'"
  new_scene timeout-project; script build.default sleep; script critic.default owner
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  jq '.tracker.name = "the file tracker"' "$repo/agent-kit.json" >"$repo/a.t" && mv "$repo/a.t" "$repo/agent-kit.json"
  drive "$LIMIT_LONG" "$ITEM"; check "time limit in a project with another tracker: exit" "$EXIT_OWNER_STOP" "$rc"
  [ -z "$(note_of "$(sid_of claude 1)")" ] || bad "another tracker: a note was written: '$(note_of "$(sid_of claude 1)")'"
}

# --- 4. no connector: the same flows, nothing asked and nothing made -----------------------------------------------------------------------
s_no_connector() {
  new_scene none; rm -rf "$connector"; script build.default sleep; script critic.default owner
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  drive "$LIMIT_LONG" "$ITEM"; check "no connector, time limit: exit" "$EXIT_OWNER_STOP" "$rc"
  nothing_made || bad "no connector: something was made under $HOME/.config"
  contains "no connector: the stop is the critic's question" "stopped: Which colour should the button be?" "$out"
  new_scene none-flow; rm -rf "$connector"
  drive "$LIMIT_LONG" "$ITEM"; check "no connector, a whole flow: exit" 0 "$rc"
  contains "no connector: ready" "loop: #$ITEM ready for merge" "$out"
  nothing_made || bad "no connector, a whole flow: something was made under $HOME/.config"
  new_scene none-crash; rm -rf "$connector"; script build.default crash; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM"; check "no connector, a stage that crashes: the critic takes it" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "no connector, a crash" claude "build critic"
  nothing_made || bad "no connector, a crash: something was made under $HOME/.config"
}

s_flow
s_stop_claude
s_codex_silent
s_session_env
s_stop_at_launch
s_stop_exit0
s_stop_other_session
s_failed_end
s_no_connector
exit "$((fails > 0))"
