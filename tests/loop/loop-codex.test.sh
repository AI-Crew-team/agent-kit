#!/usr/bin/env bash
# kit/bin/stages/loop N --provider codex: the autoloop on the Codex CLI, without Claude Code. Every session is a STUB: one script that
# plays `codex` (AGENT_KIT_LOOP_CODEX) or `claude` (AGENT_KIT_LOOP_CLAUDE) by the name it is called with, logs its arguments,
# environment and folder, and writes the files a stage would write. No model is reached, the real codex is never run.
# The contract (what the builder must make true):
#   --provider NAME      claude (default) or codex; anything else, or no value, is refused before anything runs: exit 2, one
#                        line `loop: ...` naming the bad value and the two valid ones, no lock, worktree, status or session.
#   codex command        $AGENT_KIT_LOOP_CODEX, else `codex` on PATH; not found: the same refusal, one line naming codex.
#   a codex session      `codex exec ... PROMPT` run in the loop's detached worktree, PROMPT last, with --json, an explicit
#                        `-s/--sandbox workspace-write` (a critic: `read-only`), `--add-dir <handoff folder>` (a stage and a resolver
#                        write there; the critic writes nothing), `-c sandbox_workspace_write.network_access=false` (no network in
#                        any session), `-c approval_policy="never"`, `-m` the
#                        AGENT_KIT_LOOP_MODEL when set (never the Claude default `opus`), and none of the Claude flags
#                        (-p --permission-mode --output-format --tools --disallowedTools --strict-mcp-config). Never
#                        --dangerously-bypass-approvals-and-sandbox, never danger-full-access. Same env as a claude session:
#                        AGENT_KIT_LOOP=1, AGENT_KIT_MERGE_WORD and AGENT_KIT_PUSH_GUARD unset.
#   stage prompt         `$build N` and `$playtest N` (Codex starts a typed-only skill from `$name`), not `/build N`.
#                        The critic and resolver prompts keep their text.
#   critic               returns the diagnosis as its final `item.completed` agent_message (the LAST one when it sent several); the
#                        driver writes it to stop-<n>.md. The critic never writes the file. No agent_message, or one that is no
#                        diagnosis: an owner stop `The critic gave no usable answer`, nothing resolved.
#   ready                Codex's ready notification: `#N is ready; review the playtest handoff and say "merge" in an interactive session`.
#                        Nothing lands: the adapter's land and merge commands never run, and no session may land (AGENT_KIT_LOOP=1).
#   output               stdout is the JSONL of `codex exec --json`, saved as <handoff>/loop/stage-<k>.json (critic-<k>,
#                        resolver-<k> likewise), stderr beside it as .err.
#   success / failure    A codex session fails (a stop: the critic runs) on a non-zero exit, on a `turn.failed` event even
#                        with exit 0, on a run past the stage timeout (killed by PID), and when the stage's handoff file is
#                        missing or the stream lacks `turn.completed`. A clean `turn.completed` with the handoff is a success.
#                        Stop files, resolves, max stages, owner stop and ready work as for claude.
#   default              No --provider, or --provider claude, behaves as before and never starts codex.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly EXIT_OWNER_STOP=5
readonly ITEM=7
readonly LIMIT_SHORT=10
readonly LIMIT_LONG=40
readonly SHORT_WAIT_SECONDS=0.2
readonly KILL_GRACE_SECONDS=0.3
readonly SIGKILL=9
readonly KILL_FACTOR=4
readonly LOOP_TICKS_PER_SECOND=5
readonly SNIPPET_SHORT=200
readonly SNIPPET_LONG=400
readonly ARG_PREFIX_LEN=5
readonly SLEEP_STAGE=90
readonly DRIVER_STAGE_TIMEOUT=60
readonly DRIVER_STALL=60
readonly SHORT_STAGE_TIMEOUT=3
readonly TIMEOUT_SCENE_LIMIT=40
readonly MAX_RESOLVES_SCENE=2
readonly WANT_RESOLVERS=2
readonly WANT_T3_SESSIONS=2   # a build and a playtest
readonly SANDBOX_WANTED=workspace-write
readonly SANDBOX_CRITIC=read-only
readonly NETWORK_OFF=sandbox_workspace_write.network_access=false
readonly NETWORK_ON=sandbox_workspace_write.network_access=true
readonly STAGE_MODEL=stage-model
readonly CLAUDE_DEFAULT_MODEL=opus
readonly CODEX_STRONG_MODEL=fixture-sol
# the standard tier is the same model as the strong one, with no effort of its own
readonly CODEX_STANDARD_MODEL=fixture-sol
readonly CODEX_STRONG_EFFORT='model_reasoning_effort="high"'
readonly PROVIDER_CODEX=codex
readonly PROVIDER_CLAUDE=claude
readonly CALL_SECOND=2 CALL_THIRD=3 CALL_FOURTH=4 CALL_FIFTH=5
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
unset AGENT_KIT_PROJECT AGENT_KIT_LOOP CLAUDE_CONFIG_DIR CODEX_HOME
for v in $(env | sed -n 's/=.*//;/^AGENT_KIT_LOOP_/p'); do unset "$v"; done
loop="$src/kit/bin/stages/loop"
export STARTED_BIN="$src/kit/bin/stages/started"
orig_path="$PATH"
[ -x "$loop" ] || { echo "  kit/bin/stages/loop is missing or not executable"; exit 1; }

# --- the stub: `codex-stub` and `claude-stub` are links to one script that picks its mode from its own name --------------------
mkdir -p "$tmp/real"
cat >"$tmp/real/agent-stub" <<'STUB'
#!/bin/bash
me="$(basename "$0")"; case "$me" in codex*) mode=codex ;; *) mode=claude ;; esac
d="${STUB_DIR:?}/$mode"; mkdir -p "$d"; H="$STUB_HANDOFF"
n=1; [ -f "$d/calls" ] && n=$(( $(cat "$d/calls") + 1 )); echo "$n" >"$d/calls"
args=()
for a in "$@"; do
  case "$a" in --*=*) args+=("${a%%=*}" "${a#*=}") ;; *) args+=("$a") ;; esac
done
for a in ${args[@]+"${args[@]}"}; do printf 'ARG:%s\n' "${a//$'\n'/ }"; done >"$d/call-$n.argv"
prompt=""
if [ "$mode" = codex ]; then
  if [ $# -gt 0 ]; then prompt="${!#}"; [ "$prompt" != "-" ] || prompt="$(cat)"; fi
else
  prev=""; for a in "$@"; do [ "$prev" = -p ] && prompt="$a"; prev="$a"; done
fi
case "$prompt" in
  '$build '*|'/build '*) kind=build ;;
  '$playtest '*|'/playtest '*) kind=playtest ;;
  *"Carry out the recommendation"*) kind=resolver ;;
  *stop-*.md*) kind=critic ;;
  *) echo "stub: no kind for the prompt: ${prompt:0:80}" >&2; exit 99 ;;
esac
echo "$kind" >>"$d/kinds"
echo "$$" >"$d/call-$n.pid"
echo "${AGENT_KIT_LOOP-unset}" >"$d/call-$n.loop"
echo "${AGENT_KIT_MERGE_WORD-unset}" >"$d/call-$n.mergeword"
echo "${AGENT_KIT_PUSH_GUARD-unset}" >"$d/call-$n.pushguard"
echo "${AGENT_KIT_TOOL-unset}" >"$d/call-$n.tool"
echo "${T3CODE_THREAD_ID-unset}" >"$d/call-$n.t3thread"
pwd -P >"$d/call-$n.cwd"
git rev-parse HEAD >"$d/call-$n.head" 2>&1
git symbolic-ref -q HEAD >/dev/null 2>&1; echo $? >"$d/call-$n.symref"
printf '%s' "$prompt" >"$d/call-$n.prompt"
[ -f "$H/loop-status.md" ] && sed -n 1p "$H/loop-status.md" >"$d/call-$n.state"
echo "session $mode $kind" >>"$EVENTS"
k=1; [ -f "$d/count-$kind" ] && k=$(( $(cat "$d/count-$kind") + 1 )); echo "$k" >"$d/count-$kind"
act=ok
for f in "$STUB_DIR/script/$kind.$k" "$STUB_DIR/script/$kind.default"; do [ -f "$f" ] && { act="$(cat "$f")"; break; }; done
echo "$act" >"$d/call-$n.action"
# emit ok|fail: the end of a session, in the stream the mode's CLI writes
# emit ok|fail [TEXT...]: codex gets one agent_message per TEXT (default one `stub KIND K`), then turn.completed
emit() {
  local st="$1" t; shift
  if [ "$mode" = codex ]; then
    printf '{"type":"thread.started","thread_id":"stub-%s"}\n{"type":"turn.started"}\n' "$n"
    if [ "$st" = ok ]; then
      [ $# -gt 0 ] || set -- "stub $kind $k"
      for t in "$@"; do jq -nc --arg t "$t" '{type: "item.completed", item: {id: "item_0", type: "agent_message", text: $t}}'; done
      printf '{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'
    else
      printf '{"type":"error","message":"stub %s failed"}\n{"type":"turn.failed","error":{"message":"stub %s failed"}}\n' "$kind" "$kind"
    fi
  else
    printf '{"type":"system","subtype":"init"}\n{"type":"assistant","message":{"content":[{"type":"text","text":"working"}]}}\n'
    printf '{"type":"result","subtype":"success","is_error":%s,"result":"stub %s %s"}\n' "$([ "$st" = ok ] && echo false || echo true)" "$kind" "$k"
  fi
}
tip() { git -C "$STUB_MAIN" rev-parse "$STUB_BRANCH"; }
handoff() { [ -f "$H/playtest.md" ] && sleep 1.1
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$STUB_BRANCH" "$(tip)" >"$H/playtest-handoff.md"; }
sleepnow() { echo "$$" >"$d/sleeper.pid"; exec sleep 90; }   # 90 is SLEEP_STAGE (this heredoc is quoted)
stopfile() { local sf; sf="$(printf '%s' "$prompt" | grep -Eo "[^ \`\"'()<>]*stop-[0-9]+\.md" | head -1)"; case "$sf" in /*) ;; *) sf="$H/${sf##*/}" ;; esac; echo "$sf"; }
# diag TEXT: a claude critic writes the stop file; a codex critic (read-only) returns the text as its final message and writes nothing
diag() {
  if [ "$mode" = codex ]; then
    if [ "$act" = twomessages ]; then emit ok "Looking at the stop now." "$1"; else emit ok "$1"; fi
    if [ -e "$(stopfile)" ]; then echo "stub: the codex critic found its stop file already there" >"$d/call-$n.stopfile-existed"; fi
  else printf '%s' "$1" >"$(stopfile)"; emit ok; fi
  exit 0
}
case "$kind:$act" in
  build:ok) handoff; emit ok; exit 0 ;;
  build:fail) echo "stub: the build session crashed" >&2; emit fail; exit 1 ;;
  build:turnfailed) handoff; emit fail; exit 0 ;;   # the handoff is there and the exit is 0: only the failed turn says it went wrong
  build:incomplete) handoff; printf '{"type":"thread.started"}\n{"type":"turn.started"}\n'; exit 0 ;;
  build:nohandoff) emit ok; exit 0 ;;
  build:sleep|playtest:sleep) sleepnow ;;
  playtest:ok) printf '# Playtest\n\nEvery line passed.\n\nHead: %s\nVerdict: ready\n' "$(tip)" >"$H/playtest.md"; emit ok; exit 0 ;;
  playtest:notready) printf '# Playtest\n\nLine 2 failed.\n\nHead: %s\nVerdict: not ready\n' "$(tip)" >"$H/playtest.md"; emit ok; exit 0 ;;
  resolver:ok) printf '\n## Done\nDid what the recommendation says.\n' >>"$(stopfile)"; emit ok; exit 0 ;;
  critic:env) diag $'Cause: environment\nVerdict: resolve\nRecommendation: Run the install again.\nQuestion: What should the owner do about the environment?\n\nThe stage died.\n' ;;
  critic:owner) diag $'Cause: product decision\nVerdict: owner\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n\nBoth are fine for the build.\n' ;;
  critic:twomessages) diag $'Cause: product decision\nVerdict: owner\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n\nThe last message wins.\n' ;;   # a progress message first, the diagnosis last
  critic:silent) [ "$mode" = codex ] || { echo "stub: critic:silent is a codex case" >&2; exit 99; }; emit ok "" ; exit 0 ;;   # an empty final message: no diagnosis
  critic:garbage) [ "$mode" = codex ] || { echo "stub: critic:garbage is a codex case" >&2; exit 99; }; emit ok "I looked at it and it seems fine."; exit 0 ;;
  critic:nomessage) printf '{"type":"thread.started"}\n{"type":"turn.started"}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'; exit 0 ;;
esac
echo "stub: no action '$act' for $kind" >&2; exit 99
STUB
chmod +x "$tmp/real/agent-stub"
ln -s "$tmp/real/agent-stub" "$tmp/claude-stub"; ln -s "$tmp/real/agent-stub" "$tmp/codex-stub"
mkdir -p "$tmp/bin"; ln -s "$tmp/real/agent-stub" "$tmp/bin/codex"   # `codex` on PATH, for the default command

# --- a scene: a made-up project with one item (#7, size S, autoloop on) -------------------------------------------------------
new_scene() {
  S="$tmp/$1"; repo="$S/repo"; H="$repo/private/features/7-x"; wt="$S/repo.worktrees/loop-7"
  EV="$S/events"; NOTES="$S/notes"; STUB_DIR="$S/stub"
  mkdir -p "$STUB_DIR/script" "$S/state"; : >"$EV"; : >"$NOTES"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  echo one >"$repo/f"
  jq -n --arg ev "$EV" --arg land "$S/landed" '{
    environments: {dev: {branch: "main"}},
    land: ("echo LANDED >> " + $land),
    code_host: {merge: ("echo MERGED >> " + $land)},
    tracker: {name: "fake", writes: "auto", moments: {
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
  export STUB_DIR STUB_HANDOFF="$H" STUB_MAIN="$repo" STUB_BRANCH=feature/7-x EVENTS="$EV"
  export AGENT_KIT_LOOP_CLAUDE="$tmp/claude-stub" AGENT_KIT_LOOP_CODEX="$tmp/codex-stub" AGENT_KIT_LOOP_NOTIFY="$S/notify"
  export AGENT_KIT_LOOP_MODEL="$STAGE_MODEL" AGENT_KIT_LOOP_CRITIC_MODEL=critic-model
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$DRIVER_STAGE_TIMEOUT" AGENT_KIT_LOOP_STALL="$DRIVER_STALL"
  export AGENT_KIT_CHECK_LOG="$S/state/checks.jsonl" PATH="$orig_path"
  unset AGENT_KIT_LOOP_MAX_RESOLVES AGENT_KIT_LOOP_MAX_STAGES AGENT_KIT_PROJECT AGENT_KIT_LOOP
}
g() { git -C "$repo" "$@"; }
path_without() {   # path_without NAME: PATH with every folder that holds an executable NAME left out
  local d out="" IFS=:
  for d in $orig_path; do [ -x "$d/$1" ] || out="${out:+$out:}$d"; done
  echo "$out"
}
script() { echo "$2" >"$STUB_DIR/script/$1"; }   # script KIND.K ACTION
bad() { echo "  $*"; fails=$((fails+1)); }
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
calls() { local c=0; [ -f "$STUB_DIR/$1/calls" ] && c="$(cat "$STUB_DIR/$1/calls")"; echo "$c"; }
kinds_of() { [ -f "$STUB_DIR/$1/kinds" ] && tr '\n' ' ' <"$STUB_DIR/$1/kinds" | sed 's/ $//'; return 0; }
kinds_are() {   # kinds_are LABEL MODE WANT
  local got; got="$(kinds_of "$2")"; [ "$got" = "$3" ] || bad "$1: $2 sessions were '$got', want '$3'"
}
never_ran() { [ "$(calls "$2")" = 0 ] || bad "$1: the $2 stub was started $(calls "$2") time(s)"; }
state1() { sed -n 1p "$H/loop-status.md" 2>/dev/null; }
has_line() { grep -qxF -- "$2" "$3" 2>/dev/null || bad "$1: no line '$2' in $(basename "$3"): $(head -c "$SNIPPET_LONG" "$3" 2>/dev/null | tr '\n' '|')"; }
file_has() { grep -qF -- "$2" "$3" 2>/dev/null || bad "$1: $(basename "$3") lacks '$2'"; }
file_lacks() { ! grep -qF -- "$2" "$3" 2>/dev/null || bad "$1: $(basename "$3") has '$2'"; }
has_arg() { grep -qxF -- "ARG:$2" "$1"; }
# args after FLAG up to the next flag, one per line
flagargs() { awk -v f="$2" -v skip="$ARG_PREFIX_LEN" '/^ARG:/ { a = substr($0, skip); if (on && a ~ /^-/) on = 0; if (on) print a; if (a == f) on = 1 }' "$1"; }
optval() { [ -f "$1" ] || return 0; { flagargs "$1" "$2"; [ -z "${3:-}" ] || flagargs "$1" "$3"; } | head -n 1; }   # optval FILE LONG [SHORT]
nothing_started() {
  [ "$(calls claude)" = 0 ] && [ "$(calls codex)" = 0 ] || bad "$1: a session was started"
  [ ! -e "$wt" ] || bad "$1: the worktree was made"
  [ ! -e "$H/loop-status.md" ] || bad "$1: loop-status.md was written"
  [ ! -e "$H/loop" ] || bad "$1: the loop folder (lock) was made"
  [ ! -s "$EV" ] || bad "$1: something was announced or sent: $(head -c "$SNIPPET_SHORT" "$EV")"
}
refused() {   # refused LABEL WORD...: exit 2, one line `loop: ...` that holds every WORD, nothing started
  local l="$1" w; shift
  check "$l" "$EXIT_USAGE" "$rc"
  [ -n "$out" ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || bad "$l: expected one line, got: ${out:-nothing}"
  case "$out" in "loop: "*) ;; *) bad "$l: the line does not start with 'loop: ': $out" ;; esac
  for w in "$@"; do contains "$l" "$w" "$out"; done
  nothing_started "$l"
}
# codex_session LABEL CALL-NUMBER KIND: the shape of one codex session (stage, critic or resolver)
codex_session() {
  local l="$1" f="$STUB_DIR/codex/call-$2.argv" kind="$3" p sb ad cdv feature c want="${WANT_MODEL-$STAGE_MODEL}" want_sb confs
  [ -f "$f" ] || { bad "$l: no codex call $2 was logged"; return; }
  [ "$(sed -n 1p "$f")" = "ARG:exec" ] || bad "$l: the first argument is '$(sed -n 1p "$f")', want exec"
  has_arg "$f" --json || bad "$l: no --json (the driver reads the JSONL)"
  want_sb="$SANDBOX_WANTED"; [ "$kind" != critic ] || want_sb="$SANDBOX_CRITIC"
  sb="$(optval "$f" --sandbox -s)"; [ "$sb" = "$want_sb" ] || bad "$l: sandbox is '$sb', want $want_sb"
  has_arg "$f" --dangerously-bypass-approvals-and-sandbox && bad "$l: bypasses approvals and the sandbox"
  has_arg "$f" --dangerously-bypass-hook-trust && bad "$l: bypasses hook trust"
  has_arg "$f" danger-full-access && bad "$l: asks for danger-full-access"
  has_arg "$f" --ignore-user-config || bad "$l: loads user configuration"
  [ "$(optval "$f" --config -c)" = 'approval_policy="never"' ] || bad "$l: approval policy must be never"
  for feature in apps hooks skill_mcp_dependency_install; do
    grep -qxF -- "$feature" < <(flagargs "$f" --disable) || bad "$l: $feature is enabled"
  done
  confs="$({ flagargs "$f" --config; flagargs "$f" -c; } | tr '\n' ' ')"
  grep -qF -- "$NETWORK_OFF" <<<"$confs" || bad "$l: the network is not switched off ($NETWORK_OFF); config was: $confs"
  grep -qF -- "$NETWORK_ON" <<<"$confs" && bad "$l: the network is switched on ($NETWORK_ON)"
  has_arg "$f" --search && bad "$l: web search is on (--search)"
  ad="$(flagargs "$f" --add-dir)"
  if [ "$kind" = critic ]; then
    # the critic reads only: a read-only sandbox, and no folder made writable for it, the handoff folder included
    [ -z "$ad" ] || bad "$l: the read-only critic is given a writable folder with --add-dir: $(echo "$ad" | tr '\n' ' ')"
  else
    grep -qxF -- "$H" <<<"$ad" || bad "$l: --add-dir lacks the handoff folder $H (got: $(echo "$ad" | tr '\n' ' '))"
  fi
  for c in -p --print --permission-mode --output-format --tools --disallowedTools --strict-mcp-config --mcp-config --verbose --append-system-prompt; do
    has_arg "$f" "$c" && bad "$l: has the Claude flag $c"
  done
  cdv="$(optval "$f" --cd -C)"; [ -z "$cdv" ] || [ "$cdv" = "$wt" ] || bad "$l: -C is '$cdv', want the loop worktree $wt"
  [ "$(cat "$STUB_DIR/codex/call-$2.cwd")" = "$wt" ] || bad "$l: the session ran in '$(cat "$STUB_DIR/codex/call-$2.cwd")', want $wt"
  [ "$(cat "$STUB_DIR/codex/call-$2.loop")" = 1 ] || bad "$l: AGENT_KIT_LOOP was '$(cat "$STUB_DIR/codex/call-$2.loop")', want 1"
  [ "$(cat "$STUB_DIR/codex/call-$2.mergeword")" = unset ] || bad "$l: AGENT_KIT_MERGE_WORD reached the session"
  [ "$(cat "$STUB_DIR/codex/call-$2.pushguard")" = unset ] || bad "$l: AGENT_KIT_PUSH_GUARD reached the session"
  [ "$(cat "$STUB_DIR/codex/call-$2.symref")" = 1 ] || bad "$l: the session ran on a branch; the worktree must be detached"
  p="$(optval "$f" --model -m)"
  if [ -n "$want" ] && [ "$kind" != critic ]; then [ "$p" = "$want" ] || bad "$l: model is '$p', want $want"; fi
  has_arg "$f" "$CLAUDE_DEFAULT_MODEL" && bad "$l: passes the Claude default model $CLAUDE_DEFAULT_MODEL to codex"
  case "$kind" in
    build|playtest) [ "$(cat "$STUB_DIR/codex/call-$2.state")" = "State: running" ] || bad "$l: loop-status.md said '$(cat "$STUB_DIR/codex/call-$2.state" 2>/dev/null)' while the stage ran"
      case "$(cat "$STUB_DIR/codex/call-$2.prompt")" in "\$$kind $ITEM"*) ;; *) bad "$l: the prompt is '$(cat "$STUB_DIR/codex/call-$2.prompt")', want it to start with \$$kind $ITEM" ;; esac ;;
  esac
}

# =============================================================================================================================
# (i) the provider is chosen and checked before anything runs
# =============================================================================================================================
s_refusals() {
  new_scene refuse
  local p
  for p in grok grok-build cursor opencode; do
    drive "$LIMIT_SHORT" "$ITEM" --provider "$p"; refused "--provider $p" "$p" claude codex
    drive "$LIMIT_SHORT" "$ITEM" --provider "$p" --dry-run; refused "--provider $p --dry-run" "$p" claude codex
    drive "$LIMIT_SHORT" --provider "$p" "$ITEM"; refused "--provider $p before the id" "$p" claude codex
  done
  drive "$LIMIT_SHORT" "$ITEM" --provider; refused "--provider without a value" --provider claude codex
  drive "$LIMIT_SHORT" "$ITEM" --provider ""; refused "--provider with an empty value" claude codex
  # the executable: a named one that is missing, and no codex on PATH at all
  new_scene noexe
  export AGENT_KIT_LOOP_CODEX="$tmp/no-such-codex"
  drive "$LIMIT_SHORT" "$ITEM" --provider codex; refused "AGENT_KIT_LOOP_CODEX names a missing file" codex
  export AGENT_KIT_LOOP_CODEX="$S"   # a folder is no executable
  drive "$LIMIT_SHORT" "$ITEM" --provider codex; refused "AGENT_KIT_LOOP_CODEX names a folder" codex
  unset AGENT_KIT_LOOP_CODEX
  PATH="$(path_without codex)"
  export PATH
  if command -v codex >/dev/null 2>&1; then bad "the test PATH still finds a codex; the no-codex case cannot run"
  else drive "$LIMIT_SHORT" "$ITEM" --provider codex; refused "no codex on PATH" codex; fi
  export PATH="$orig_path"
  # a missing codex is no problem for the default provider
  new_scene claude-without-codex
  export AGENT_KIT_LOOP_CODEX="$tmp/no-such-codex"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "claude default with a broken AGENT_KIT_LOOP_CODEX: dry run" 0 "$rc"
  contains "claude default dry run plans the build" "would run: build $ITEM" "$out"
  # --help
  drive "$LIMIT_SHORT" --help; check "--help" 0 "$rc"; contains "--help names --provider" "--provider" "$out"
  contains "--help names the codex command variable" "AGENT_KIT_LOOP_CODEX" "$out"
}

# =============================================================================================================================
# (ii) dry run: the same plan, nothing started
# =============================================================================================================================
s_dry() {
  new_scene dry
  drive "$LIMIT_SHORT" "$ITEM" --provider codex --dry-run; check "codex dry run" 0 "$rc"
  [ "$(grep '^would run: ' "$S/out" | tr '\n' '|')" = "would run: build $ITEM|would run: playtest $ITEM|" ] \
    || bad "codex dry run: want the build then the playtest, got: $(tr '\n' '|' <"$S/out")"
  nothing_started "codex dry run"
}

# =============================================================================================================================
# (iii) the default is unchanged: claude, and codex is never started
# =============================================================================================================================
s_default_claude() {
  local mode f
  for mode in default explicit; do
    new_scene "claude-$mode"
    if [ "$mode" = explicit ]; then drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CLAUDE"; else drive "$LIMIT_LONG" "$ITEM"; fi
    check "claude $mode: exit" 0 "$rc"
    has_line "claude $mode: the last line" "loop: #$ITEM ready for merge" "$S/out"
    kinds_are "claude $mode" claude "build playtest"; never_ran "claude $mode" codex
    for k in 1 "$CALL_SECOND"; do
      f="$STUB_DIR/claude/call-$k.argv"
      [ -f "$f" ] || { bad "claude $mode: call $k not logged"; continue; }
      st=build; [ "$k" = "$CALL_SECOND" ] && st=playtest
      [ "$(optval "$f" -p)" = "/$st $ITEM" ] || bad "claude $mode: -p is '$(optval "$f" -p)', want '/$st $ITEM'"
      [ "$(optval "$f" --model)" = "$STAGE_MODEL" ] || bad "claude $mode: --model is '$(optval "$f" --model)'"
      [ "$(optval "$f" --permission-mode)" = auto ] || bad "claude $mode: --permission-mode is not auto"
      [ "$(optval "$f" --output-format)" = stream-json ] || bad "claude $mode: --output-format is not stream-json"
      has_arg "$f" exec && bad "claude $mode: a codex argument (exec) in a claude session"
    done
    [ "$(state1)" = "State: ready" ] || bad "claude $mode: state '$(state1)'"
    jq -se '[.[] | select(.type == "result")] | last | .is_error == false' "$H/loop/stage-1.json" >/dev/null 2>&1 || bad "claude $mode: stage-1.json is not the session's JSON"
  done
}

# =============================================================================================================================
# (iv) a codex run to the end: sessions, flags, output, state
# =============================================================================================================================
s_codex_happy() {
  new_scene codex-happy
  local main_before; main_before="$(g rev-parse main)"
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex happy: exit" 0 "$rc"
  has_line "codex happy: the last line" "loop: #$ITEM ready for merge" "$S/out"
  kinds_are "codex happy" codex "build playtest"; never_ran "codex happy" claude
  codex_session "codex happy: build" 1 build
  codex_session "codex happy: playtest" "$CALL_SECOND" playtest
  [ "$(cat "$STUB_DIR/codex/call-1.head" 2>/dev/null)" = "$main_before" ] || bad "codex happy: the build started at '$(cat "$STUB_DIR/codex/call-1.head" 2>/dev/null)', want the dev tip $main_before"
  [ "$(state1)" = "State: ready" ] || bad "codex happy: state '$(state1)'"
  [ "$(wc -l <"$NOTES" | tr -d ' ')" = 1 ] || bad "codex happy: $(wc -l <"$NOTES" | tr -d ' ') notifications, want 1"
  has_line "codex happy: the notification" "#$ITEM is ready; review the playtest handoff and say \"merge\" in an interactive session" "$NOTES"
  [ ! -e "$S/landed" ] || bad "codex happy: the land or merge command ran"
  for k in 1 "$CALL_SECOND"; do
    jq -se 'any(.[]; .type == "turn.completed")' "$H/loop/stage-$k.json" >/dev/null 2>&1 || bad "codex happy: stage-$k.json is not the codex JSONL: $(head -c "$SNIPPET_SHORT" "$H/loop/stage-$k.json" 2>&1)"
    [ -e "$H/loop/stage-$k.json.err" ] || bad "codex happy: no stage-$k.json.err beside the output"
  done
  [ ! -e "$wt" ] || bad "codex happy: the worktree was kept after ready"
}
# a child never sees the T3 Code thread id of the session that started the loop, whichever tool it runs
s_t3thread() {
  local mode f c
  for mode in "$PROVIDER_CODEX" "$PROVIDER_CLAUDE"; do
    new_scene "t3thread-$mode"
    export T3CODE_THREAD_ID=t3-thread-of-the-driver
    drive "$LIMIT_LONG" "$ITEM" --provider "$mode"; check "t3thread $mode: exit" 0 "$rc"
    kinds_are "t3thread $mode" "$mode" "build playtest"
    c=0
    for f in "$STUB_DIR/$mode"/call-*.t3thread; do
      [ -f "$f" ] || continue
      c=$((c + 1))
      [ "$(cat "$f")" = unset ] || bad "t3thread $mode: $(basename "${f%.t3thread}") saw T3CODE_THREAD_ID='$(cat "$f")', want it unset"
      [ "$(cat "${f%.t3thread}.loop")" = 1 ] || bad "t3thread $mode: $(basename "${f%.t3thread}") ran without AGENT_KIT_LOOP=1"
    done
    [ "$c" = "$WANT_T3_SESSIONS" ] || bad "t3thread $mode: $c sessions logged their thread id, want $WANT_T3_SESSIONS"
    unset T3CODE_THREAD_ID
  done
}
s_codex_model_unset() {
  new_scene codex-nomodel
  unset AGENT_KIT_LOOP_MODEL AGENT_KIT_LOOP_CRITIC_MODEL
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex without AGENT_KIT_LOOP_MODEL: exit" 0 "$rc"
  WANT_MODEL="$CODEX_STANDARD_MODEL" codex_session "codex without a model: build" 1 build
  [ "$(optval "$STUB_DIR/codex/call-1.argv" --model -m)" = "$CODEX_STANDARD_MODEL" ] || bad "codex without AGENT_KIT_LOOP_MODEL: the build's model is '$(optval "$STUB_DIR/codex/call-1.argv" --model -m)', want the standard tier's $CODEX_STANDARD_MODEL"
  { flagargs "$STUB_DIR/codex/call-1.argv" --config; flagargs "$STUB_DIR/codex/call-1.argv" -c; } | grep -q '^model_reasoning_effort' && bad "codex without AGENT_KIT_LOOP_MODEL: the build got an effort the standard tier does not name"
  [ "$(optval "$STUB_DIR/codex/call-$CALL_SECOND.argv" --model -m)" = "$CODEX_STRONG_MODEL" ] || bad "codex without AGENT_KIT_LOOP_MODEL: playtest's model is '$(optval "$STUB_DIR/codex/call-$CALL_SECOND.argv" --model -m)', want the strong tier's $CODEX_STRONG_MODEL"
  { flagargs "$STUB_DIR/codex/call-$CALL_SECOND.argv" --config; flagargs "$STUB_DIR/codex/call-$CALL_SECOND.argv" -c; } | grep -qxF -- "$CODEX_STRONG_EFFORT" || bad "codex without AGENT_KIT_LOOP_MODEL: playtest got no $CODEX_STRONG_EFFORT"
  [ "$(cat "$STUB_DIR/codex/call-1.tool")" = codex ] || bad "codex session ran with AGENT_KIT_TOOL '$(cat "$STUB_DIR/codex/call-1.tool")', want codex"
}
s_codex_model_set_no_effort() {
  new_scene codex-model-set
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex with AGENT_KIT_LOOP_MODEL: exit" 0 "$rc"
  [ "$(optval "$STUB_DIR/codex/call-1.argv" --model -m)" = "$STAGE_MODEL" ] || bad "codex with AGENT_KIT_LOOP_MODEL: model is '$(optval "$STUB_DIR/codex/call-1.argv" --model -m)'"
  { flagargs "$STUB_DIR/codex/call-1.argv" --config; flagargs "$STUB_DIR/codex/call-1.argv" -c; } | grep -q '^model_reasoning_effort' && bad "codex with AGENT_KIT_LOOP_MODEL: the strong tier's effort was passed with another model"
}
s_codex_default_command() {
  new_scene codex-path
  unset AGENT_KIT_LOOP_CODEX; export PATH="$tmp/bin:$orig_path"
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex from PATH: exit" 0 "$rc"
  kinds_are "codex from PATH" codex "build playtest"
}

# =============================================================================================================================
# (v) failure and success as codex reports them
# =============================================================================================================================
s_codex_crash_resolve() {   # a non-zero exit is a stop; an environment stop is resolved and the stage runs again
  new_scene codex-crash
  script build.1 fail; script critic.1 env
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex crash, resolved: exit" 0 "$rc"
  kinds_are "codex crash, resolved" codex "build critic resolver build playtest"; never_ran "codex crash, resolved" claude
  codex_session "codex crash: critic" "$CALL_SECOND" critic; codex_session "codex crash: resolver" "$CALL_THIRD" resolver
  codex_session "codex crash: build again" "$CALL_FOURTH" build; codex_session "codex crash: playtest" "$CALL_FIFTH" playtest
  file_has "codex crash: the critic is told the exit code" "exited with code 1" "$STUB_DIR/codex/call-2.prompt"
  file_has "codex crash: the critic is told the stderr" "the build session crashed" "$STUB_DIR/codex/call-2.prompt"
  file_has "codex crash: the critic is told to return the diagnosis as its final response" "as your final response" "$STUB_DIR/codex/call-2.prompt"
  file_lacks "codex crash: the critic is not told to write the stop file" "Write your diagnosis to" "$STUB_DIR/codex/call-2.prompt"
  [ ! -e "$STUB_DIR/codex/call-2.stopfile-existed" ] || bad "codex crash: the stop file existed before the critic answered"
  has_line "codex crash: the driver wrote the critic's diagnosis to stop-1.md" "Cause: environment" "$H/stop-1.md"
  has_line "codex crash: the stop file holds the question" "Question: What should the owner do about the environment?" "$H/stop-1.md"
  jq -se 'any(.[]; .type == "item.completed" and .item.type == "agent_message")' "$H/loop/critic-1.json" >/dev/null 2>&1 || bad "codex crash: critic-1.json holds no agent_message"
  [ -s "$H/stop-1.md" ] || bad "codex crash: no stop-1.md"
  [ "$(grep -c autoloop-resumed "$EV")" = 1 ] || bad "codex crash: autoloop-resumed announced $(grep -c autoloop-resumed "$EV") times, want 1"
  [ "$(state1)" = "State: ready" ] || bad "codex crash: state '$(state1)'"
  jq -se 'any(.[]; .type == "turn.failed")' "$H/loop/stage-1.json" >/dev/null 2>&1 || bad "codex crash: stage-1.json does not hold the failed run"
  [ -e "$H/loop/critic-1.json" ] && [ -e "$H/loop/resolver-1.json" ] || bad "codex crash: no critic-1.json or resolver-1.json"
}
s_codex_turn_failed() {   # exit 0 and the handoff on disk, but the turn failed: still a stop, and nothing runs after it
  new_scene codex-turnfailed
  script build.default turnfailed; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex turn.failed with exit 0: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex turn.failed" codex "build critic"
  [ "$(state1)" = "State: stopped (owner)" ] || bad "codex turn.failed: state '$(state1)', want 'State: stopped (owner)'"
  grep -qxF 'Question: Which colour should the button be?' "$H/loop-status.md" || bad "codex turn.failed: no Question line in loop-status.md"
  has_line "codex turn.failed: the push" "#$ITEM: Which colour should the button be?" "$NOTES"
  [ "$(grep -c autoloop-stopped "$EV")" = 1 ] || bad "codex turn.failed: autoloop-stopped announced $(grep -c autoloop-stopped "$EV") times, want 1"
  file_has "codex turn.failed: the critic gets the failed turn's message" "stub build failed" "$STUB_DIR/codex/call-2.prompt"
  file_lacks "codex turn.failed: not ready for merge" "ready for merge" "$S/out"
}
s_codex_no_handoff() {   # a clean run that leaves no handoff is a stop, as for claude
  new_scene codex-nohandoff
  script build.default nohandoff; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex without handoff: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex without handoff" codex "build critic"
  file_has "codex without handoff: the critic is told" "without writing playtest-handoff.md" "$STUB_DIR/codex/call-2.prompt"
}
s_codex_incomplete() {
  new_scene codex-incomplete
  script build.default incomplete; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex incomplete turn: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex incomplete turn" codex "build critic"
  [ -s "$H/playtest-handoff.md" ] || bad "codex incomplete turn: the stub left no build handoff"
  has_line "codex incomplete turn: state" "State: stopped (owner)" "$H/loop-status.md"
  file_has "codex incomplete turn: the critic is told" "without a turn.completed event" "$STUB_DIR/codex/call-2.prompt"
}
s_codex_not_ready() {   # Verdict: not ready ends in an owner stop after the playtest, never in ready
  new_scene codex-notready
  script playtest.default notready; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex playtest not ready: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex playtest not ready" codex "build playtest critic"
  [ "$(state1)" = "State: stopped (owner)" ] || bad "codex playtest not ready: state '$(state1)'"
  file_lacks "codex playtest not ready: not ready for merge" "ready for merge" "$S/out"
}

# =============================================================================================================================
# (vi) the loop is bounded
# =============================================================================================================================
s_codex_max_stages() {
  new_scene codex-maxstages
  export AGENT_KIT_LOOP_MAX_STAGES=1
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex max stages: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex max stages" codex "build"
  contains "codex max stages: says why" "ran 1 stage sessions" "$out"
  [ "$(state1)" = "State: stopped (owner)" ] || bad "codex max stages: state '$(state1)'"
}
s_codex_resolve_cap() {   # every stop is an environment stop the critic says to resolve: two resolves, then the owner
  new_scene codex-resolvecap
  export AGENT_KIT_LOOP_MAX_RESOLVES="$MAX_RESOLVES_SCENE"
  script build.default fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex resolve cap: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex resolve cap" codex "build critic resolver build critic resolver build critic"
  [ "$(grep -cx resolver "$STUB_DIR/codex/kinds")" = "$WANT_RESOLVERS" ] || bad "codex resolve cap: resolvers started: $(grep -cx resolver "$STUB_DIR/codex/kinds")"
  never_ran "codex resolve cap" claude
}
s_codex_timeout() {   # a session past the stage timeout is stopped by PID, then the critic reads it
  new_scene codex-timeout
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  script build.1 sleep; script critic.default owner
  local t0 t1; t0="$(date +%s)"
  drive "$TIMEOUT_SCENE_LIMIT" "$ITEM" --provider "$PROVIDER_CODEX"; t1="$(date +%s)"
  check "codex timeout: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex timeout" codex "build critic"
  file_has "codex timeout: the critic is told" "timeout" "$STUB_DIR/codex/call-2.prompt"
  [ $((t1 - t0)) -lt $((SHORT_STAGE_TIMEOUT + TIMEOUT_SCENE_LIMIT)) ] || bad "codex timeout: the run took $((t1 - t0))s"
  if [ -f "$STUB_DIR/codex/sleeper.pid" ] && kill -0 "$(cat "$STUB_DIR/codex/sleeper.pid")" 2>/dev/null; then bad "codex timeout: the stage session still runs"; reap "$(cat "$STUB_DIR/codex/sleeper.pid")"; fi
}

# =============================================================================================================================
# (vii) the critic answers by message, read-only; the driver writes the stop file
# =============================================================================================================================
s_codex_critic_last_message() {   # the LAST agent_message is the diagnosis; an earlier progress message is not
  new_scene codex-critic-last
  script build.default fail; script critic.default twomessages
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex critic, two messages: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex critic, two messages" codex "build critic"
  codex_session "codex critic, two messages: critic" "$CALL_SECOND" critic
  has_line "codex critic, two messages: the stop file starts with the diagnosis" "Cause: product decision" "$H/stop-1.md"
  file_lacks "codex critic, two messages: the progress message is not in the stop file" "Looking at the stop now." "$H/stop-1.md"
  has_line "codex critic, two messages: the push" "#$ITEM: Which colour should the button be?" "$NOTES"
}
# no usable answer from the critic: an owner stop, nothing resolved, no resolver started
critic_no_answer() {   # critic_no_answer ACTION
  new_scene "codex-critic-$1"
  script build.default fail; script critic.default "$1"
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex critic $1: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex critic $1" codex "build critic"
  codex_session "codex critic $1: critic" "$CALL_SECOND" critic
  [ "$(state1)" = "State: stopped (owner)" ] || bad "codex critic $1: state '$(state1)', want 'State: stopped (owner)'"
  contains "codex critic $1: the owner is told" "The critic gave no usable answer" "$(cat "$H/loop-status.md" "$S/out" 2>/dev/null)"
  [ "$(grep -c autoloop-stopped "$EV")" = 1 ] || bad "codex critic $1: autoloop-stopped announced $(grep -c autoloop-stopped "$EV") times, want 1"
  [ ! -e "$H/loop/resolver-1.json" ] || bad "codex critic $1: a resolver ran on no diagnosis"
  never_ran "codex critic $1" claude
  [ ! -e "$S/landed" ] || bad "codex critic $1: the land or merge command ran"
}
s_codex_critic_silent() { critic_no_answer silent; }
s_codex_critic_garbage() { critic_no_answer garbage; }
s_codex_critic_nomessage() { critic_no_answer nomessage; }
s_codex_critic_resolve_cap() {   # the driver still caps the resolves when the diagnosis arrives by message
  new_scene codex-critic-cap
  export AGENT_KIT_LOOP_MAX_RESOLVES=1
  script build.default fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM" --provider "$PROVIDER_CODEX"; check "codex critic cap: exit" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "codex critic cap" codex "build critic resolver build critic"
  codex_session "codex critic cap: second critic" "$CALL_FIFTH" critic
  [ -s "$H/stop-2.md" ] || bad "codex critic cap: the second diagnosis was not written to stop-2.md"
}
# the claude loop is unchanged: its critic writes the stop file itself and is not read-only codex
s_claude_critic_writes_file() {
  new_scene claude-critic-file
  script build.1 fail; script critic.1 env
  drive "$LIMIT_LONG" "$ITEM"; check "claude critic: exit" 0 "$rc"
  kinds_are "claude critic" claude "build critic resolver build playtest"; never_ran "claude critic" codex
  file_has "claude critic: the critic is told to write the file" "Write your diagnosis to" "$STUB_DIR/claude/call-2.prompt"
  file_lacks "claude critic: no codex wording" "as your final response" "$STUB_DIR/claude/call-2.prompt"
  has_arg "$STUB_DIR/claude/call-2.argv" --sandbox && bad "claude critic: has a codex sandbox flag"
  has_line "claude critic: the file is the critic's" "Cause: environment" "$H/stop-1.md"
}

s_refusals
s_dry
s_default_claude
s_codex_happy
s_t3thread
s_codex_model_unset
s_codex_model_set_no_effort
s_codex_default_command
s_codex_crash_resolve
s_codex_turn_failed
s_codex_incomplete
s_codex_no_handoff
s_codex_not_ready
s_codex_max_stages
s_codex_resolve_cap
s_codex_timeout
s_codex_critic_last_message
s_codex_critic_silent
s_codex_critic_garbage
s_codex_critic_nomessage
s_codex_critic_resolve_cap
s_claude_critic_writes_file
exit "$((fails > 0))"
