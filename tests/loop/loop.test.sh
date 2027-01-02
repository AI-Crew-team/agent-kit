#!/usr/bin/env bash
# kit/bin/stages/loop N [--dry-run]: the autoloop driver. It runs each stage of an item as its own headless session
# (`claude -p "/<stage> N" ...`), picks the stage from the files on disk, starts a critic on every stop, carries out a
# `resolve`, stops for the owner otherwise, and ends before the land. Every session is a STUB (AGENT_KIT_LOOP_CLAUDE) that logs its arguments, its
# environment and its folder and writes the files a stage would write; no model is reached. The project, the item, the tracker
# commands and the notification command are made up. Scenes run side by side (each in its own folder) to keep the suite short.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/cases.sh"
readonly EXIT_USAGE=2
readonly EXIT_OWNER_STOP=5
readonly ITEM=7
readonly ITEM_OTHER=8
readonly ITEM_MISSING=99
readonly CHILD=57            # the first child of an XL in its build order
readonly CHILD_EARLIER=98    # an id in a list above `## Build order`
readonly CHILD_LOCAL="$ITEM.1"
readonly CHILD_UNDERSCORE="API_$CHILD"   # an id with an underscore inside
readonly LIMIT_SHORT=10
readonly LIMIT_MEDIUM=20
readonly LIMIT_TIMEOUT_SCENE=25
readonly LIMIT_LONG=30
readonly LIMIT_RESOLVE_CAP=40
readonly WAIT_DRIVER_SECONDS=30
readonly WAIT_START_SECONDS=20
readonly POLLS_PER_SECOND=10
readonly POLL_SECONDS=0.1
readonly SHORT_WAIT_SECONDS=0.2
readonly NEWER_SECONDS=1.1   # a file written after this wait is newer by whole seconds
readonly KILL_GRACE_SECONDS=0.3
readonly SIGKILL=9
readonly KILL_FACTOR=4
readonly LOOP_TICKS_PER_SECOND=5
readonly SNIPPET_SHORT=200
readonly SNIPPET_MEDIUM=300
readonly SNIPPET_LONG=400
readonly OLD_TIMESTAMP=202001010000
readonly SLEEP_STAGE=90
readonly SLEEP_RECORDED=4343
readonly DRIVER_STAGE_TIMEOUT=60
readonly DRIVER_STALL=60
readonly ARG_PREFIX_LEN=5
readonly STAGES_HAPPY=2
readonly AWAITED=12
readonly CALL_CRITIC=2
readonly CALL_THIRD=3
readonly CALL_FOURTH=4
readonly CALL_FIFTH=5
readonly WANT_RESOLVERS=2
readonly MAX_STAGES_SCENE=2
readonly MAX_RESOLVES_SCENE=5
readonly WANT_BUILDS_DEFAULT=12
readonly WANT_NOTIFICATIONS=2
readonly FAILED_LINE=2
readonly WANT_MERGE_WORD_SESSIONS=5
readonly LOCK_ATTEMPTS=2
# The short limits apply to every stage of a scene, the stages after a resolve too, so they need room for an ordinary stage
# on a machine running all suites at once. With 2 s, a scene there once ended in an owner stop instead of exit 0.
readonly SHORT_STAGE_TIMEOUT=10
readonly SHORT_STALL=10
readonly CASES_LIMIT=6   # scenes at a time, whatever AGENT_KIT_SUITE_JOBS says
readonly PLAYTEST_STAGE_NUMBER=2
readonly CAP_HIGH=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
cleanup() {
  for f in "$tmp"/*/stub/sleeper.pid "$tmp"/*/stub/recorded.pid; do [ -f "$f" ] && reap "$(cat "$f")"; done
  for f in "$tmp"/*/stub/driver.pid; do [ -f "$f" ] && reap_driver "$(cat "$f")"; done
  rm -rf "$tmp"
}
reap_driver() {   # reap_driver PID: stop a driver a scene started in the background and left running, only when the PID still runs the loop
  case "$(ps -p "$1" -o command= 2>/dev/null)" in */stages/loop*) kill "$1" 2>/dev/null; sleep "$KILL_GRACE_SECONDS"; kill -"$SIGKILL" "$1" 2>/dev/null ;; esac
  return 0
}
reap() {   # reap PID: stop a stub session still running, only when the PID is still one (sleep or the stub), by PID
  case "$(ps -p "$1" -o command= 2>/dev/null)" in *"sleep $SLEEP_STAGE"*|*"sleep $SLEEP_RECORDED"*|*claude-stub*) kill "$1" 2>/dev/null; sleep "$SHORT_WAIT_SECONDS"; kill -"$SIGKILL" "$1" 2>/dev/null ;; esac
  return 0
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
source "$src/tests/lib/held-lib.sh"
unset AGENT_KIT_PROJECT AGENT_KIT_LOOP CLAUDE_CONFIG_DIR
for v in $(env | sed -n 's/=.*//;/^AGENT_KIT_LOOP_/p'); do unset "$v"; done
loop="$src/kit/bin/stages/loop"
export STARTED_BIN="$src/kit/bin/stages/started"
mkdir -p "$tmp/res"

# --- the stub for `claude` ----------------------------------------------------------------------------------------------------
# Kind by what it is given: no Bash in its tools is the critic; a prompt starting /build or /playtest is a stage; the rest is the
# resolver. The action comes from $STUB_DIR/script/<kind>.<k> (the k-th call of that kind), else <kind>.default, else ok.
cat >"$tmp/claude-stub" <<'STUB'
#!/bin/bash
d="${STUB_DIR:?}"; H="$STUB_HANDOFF"
n=1; [ -f "$d/calls" ] && n=$(( $(cat "$d/calls") + 1 )); echo "$n" >"$d/calls"
args=()
for a in "$@"; do
  case "$a" in --*=*) args+=("${a%%=*}" "${a#*=}") ;; *) args+=("$a") ;; esac
done
for a in ${args[@]+"${args[@]}"}; do printf 'ARG:%s\n' "${a//$'\n'/ }"; done >"$d/call-$n.argv"
prompt="" model="" tools="" prev="" intools=0 format=""
for a in ${args[@]+"${args[@]}"}; do
  case "$prev" in -p) prompt="$a" ;; --model) model="$a" ;; --output-format) format="$a" ;; --mcp-config) cp "$a" "$d/call-$n.mcp" ;; esac
  case "$a" in --*) intools=0 ;; esac
  [ "$intools" = 1 ] && tools="$tools $a"
  [ "$a" = --tools ] && intools=1
  prev="$a"
done
case "$tools" in
  *Bash*) case "$prompt" in "/build "*) kind=build ;; "/playtest "*) kind=playtest ;; *) kind=resolver ;; esac ;;
  *) kind=critic ;;
esac
echo "$kind" >>"$d/kinds"
echo "$$" >"$d/call-$n.pid"
echo "${AGENT_KIT_LOOP-unset}" >"$d/call-$n.loop"
echo "${AGENT_KIT_MERGE_WORD-unset}" >"$d/call-$n.mergeword"
echo "${AGENT_KIT_PUSH_GUARD-unset}" >"$d/call-$n.pushguard"
echo "${AGENT_KIT_TOOL-unset}" >"$d/call-$n.tool"
echo "${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS-unset}" >"$d/call-$n.bgwait"
echo "${T3CODE_THREAD_ID-unset}" >"$d/call-$n.t3thread"
pwd -P >"$d/call-$n.cwd"
git rev-parse HEAD >"$d/call-$n.head" 2>&1
git symbolic-ref -q HEAD >/dev/null 2>&1; echo $? >"$d/call-$n.symref"
printf '%s' "$prompt" >"$d/call-$n.prompt"
[ -f "$H/loop-status.md" ] && sed -n 1p "$H/loop-status.md" >"$d/call-$n.state"
echo "session $kind" >>"$EVENTS"
k=1; [ -f "$d/count-$kind" ] && k=$(( $(cat "$d/count-$kind") + 1 )); echo "$k" >"$d/count-$kind"
act=ok
for f in "$d/script/$kind.$k" "$d/script/$kind.default"; do [ -f "$f" ] && { act="$(cat "$f")"; break; }; done
echo "$act" >"$d/call-$n.action"
# json IS_ERROR: the end of a stream-json session. An error result is followed by a system line, as claude -p can write one
# after the result, so the driver must pick the result line and not the last line.
json() { printf '{"type":"assistant","message":{"content":[{"type":"text","text":"working"}]}}\n'
  printf '{"type":"result","subtype":"success","is_error":%s,"result":"stub %s %s"}\n' "$1" "$kind" "$k"
  [ "$1" = false ] || printf '{"type":"system","subtype":"status"}\n'; }
# Like claude -p: only stream-json writes while the session runs; any other format holds its output until the end.
if [ "$format" != stream-json ]; then exec 3>&1 >"$d/held-$$"; trap 'cat "$d/held-$$" >&3' EXIT; fi
printf '{"type":"system","subtype":"init"}\n'
tip() { git -C "$STUB_MAIN" rev-parse "$STUB_BRANCH"; }
handoff() { [ -f "$H/playtest.md" ] && sleep 1.1   # a rewrite after a playtest must be newer than playtest.md, by whole seconds
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$STUB_BRANCH" "$(tip)" >"$H/playtest-handoff.md"; }
# door: what /playtest leaves in item.md; the land check wants the line (once), the other lines stay
door() { [ -f "$H/item.md" ] && /usr/bin/grep -q '^Door: ' "$H/item.md" || echo 'Door: two-way (playtest, 2026-12-14)' >>"$H/item.md"; }
# proof: a plan with one late line in item.md (once), and the matching Proof section for playtest.md when item.md has a plan
plan() { /usr/bin/grep -q 'Proof:' "$H/item.md" || printf '\n## Done when\n1. The line.\n   Proof: late | desktop only | the entry shows\n## Must not break\nnone (nothing nearby)\n' >>"$H/item.md"; }
proofsec() { if [ -f "$H/item.md" ] && /usr/bin/grep -q 'Proof:' "$H/item.md"; then printf '## Proof\n- 1 | late | release | /release step 4\nOpen findings: none\n\n'; fi; }
sleepnow() { echo "$$" >"$d/sleeper.pid"; exec sleep 90; }   # 90 is SLEEP_STAGE (this heredoc is quoted)
# commit_on BRANCH PARENT: one new commit on BRANCH (made when missing), without a checkout
commit_on() { git -C "$STUB_MAIN" update-ref "refs/heads/$1" "$(git -C "$STUB_MAIN" commit-tree "$2^{tree}" -p "$2" -m "stub work $n")"; }
progress() { sleep 1.1; printf 'Slices done: one\n%s\n' "$1" >"$H/build-progress.md"; }   # newer than the launch, by whole seconds
case "$kind:$act" in
  build:progress) commit_on "$STUB_BRANCH" "$(tip)"; progress "Integration branch: \`$STUB_BRANCH\`"; json false; exit 0 ;;
  build:progress-slice) commit_on feature/7.1-s "$(tip)"; progress "Integration branch: $STUB_BRANCH
Slice branch: feature/7.1-s (its tests are red)"; json false; exit 0 ;;
  build:progress-idle) git -C "$STUB_MAIN" branch feature/7.1-s "$(tip)" 2>/dev/null; progress "Integration branch: $STUB_BRANCH
Slice branch: feature/7.1-s"; json false; exit 0 ;;
  build:commit-only) commit_on "$STUB_BRANCH" "$(tip)"; json false; exit 0 ;;
  build:ok) handoff; json false; exit 0 ;;
  build:envfile) echo build-secret >.env; handoff; json false; exit 0 ;;   # an ignored file that only the loop's worktree has
  build:fail) echo "stub: the build session crashed" >&2; json true; exit 1 ;;
  build:iserror) json true; exit 0 ;;
  build:nohandoff) json false; exit 0 ;;
  build:sleep|playtest:sleep) sleepnow ;;
  build:srvsleep|playtest:srvsleep)   # a server the stage starts and records with `started` (detached, so killing the stage's own tree does not reach it), then a hang
    p="$(sh -c 'sleep 4343 >/dev/null 2>&1 </dev/null & echo $!')"; echo "$p" >"$d/recorded.pid"
    "$STARTED_BIN" add --item 7 --label stage-server "$p"; sleepnow ;;
  build:streamok) i=0; while [ $i -lt 10 ]; do printf '{"type":"assistant","n":%s}\n' "$i"; sleep 0.5; i=$((i+1)); done; handoff; json false; exit 0 ;;
  build:slowok) i=0; while [ $i -lt 10 ]; do date >>"$H/progress.log"; sleep 0.5; i=$((i+1)); done; handoff; json false; exit 0 ;;
  playtest:ok) door; printf '# Playtest\n\nEvery line passed.\n\n%s\n\nHead: %s\nVerdict: ready\n' "$(proofsec)" "$(tip)" >"$H/playtest.md"; json false; exit 0 ;;
  playtest:noproof) door; plan; printf '# Playtest\n\nEvery line passed.\n\nHead: %s\nVerdict: ready\n' "$(tip)" >"$H/playtest.md"; json false; exit 0 ;;   # a ready verdict, the plan in item.md, no Proof rows
  playtest:accepted) door; printf '# Playtest\n\nOne finding is open: listed here.\n\nHead: %s\nVerdict: ready (autoloop accepted: one open finding is listed above)\n' "$(tip)" >"$H/playtest.md"; json false; exit 0 ;;
  playtest:notready) printf '# Playtest\n\nLine %s failed.\n\nHead: %s\nVerdict: not ready\n' "$FAILED_LINE" "$(tip)" >"$H/playtest.md"; json false; exit 0 ;;
  playtest:nofile) json false; exit 0 ;;
  playtest:fail) echo "stub: the playtest session crashed" >&2; json true; exit 1 ;;
  resolver:ok) sf="$(printf '%s' "$prompt" | grep -Eo "[^ \`\"'()<>]*stop-[0-9]+\.md" | head -1)"
    case "$sf" in /*) ;; *) sf="$H/${sf##*/}" ;; esac
    printf '\n## Done\nDid what the recommendation says.\n' >>"$sf"; json false; exit 0 ;;
  critic:*) sf="$(printf '%s' "$prompt" | grep -Eo "[^ \`\"'()<>]*stop-[0-9]+\.md" | head -1)"
    case "$sf" in /*) ;; *) sf="$H/${sf##*/}" ;; esac
    echo "$sf" >"$d/call-$n.stopfile"
    case "$act" in
      env) printf 'Cause: environment\nVerdict: resolve\nRecommendation: Run the install again.\nQuestion: What should the owner do about the environment?\n\nThe stage died on a missing tool.\n' >"$sf" ;;
      gap) printf 'Cause: brief gap\nVerdict: resolve\nRecommendation: Take option A and write it into the brief.\nQuestion: Which option does the owner want?\n\nThe brief does not say.\n' >"$sf" ;;
      kit) printf 'Cause: kit defect\nVerdict: resolve\nRecommendation: Work around it for this item.\nQuestion: Should the kit be fixed first?\n\nThe kit script refuses a valid input.\n' >"$sf" ;;
      risk-resolve) printf 'Cause: risk\nVerdict: resolve\nRecommendation: Keep the old table.\nQuestion: May the migration drop the old table?\n' >"$sf" ;;
      product-resolve) printf 'Cause: product decision\nVerdict: resolve\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n' >"$sf" ;;
      owner) printf 'Cause: product decision\nVerdict: owner\nRecommendation: Pick blue.\nQuestion: Which colour should the button be?\n\nBoth are fine for the build.\n' >"$sf" ;;
      risk-owner) printf 'Cause: risk\nVerdict: owner\nRecommendation: Stop.\nQuestion: Is it safe to run the data migration?\n' >"$sf" ;;
      none) : ;;
      garbage) printf 'I looked at it and it seems broken.\n' >"$sf" ;;
      nocause) printf 'Verdict: owner\nRecommendation: x\nQuestion: Which colour?\n' >"$sf" ;;
      noverdict) printf 'Cause: product decision\nRecommendation: x\nQuestion: Which colour?\n' >"$sf" ;;
      badcause) printf 'Cause: weather\nVerdict: resolve\nRecommendation: x\nQuestion: Which colour?\n' >"$sf" ;;
      badverdict) printf 'Cause: environment\nVerdict: maybe\nRecommendation: x\nQuestion: Which colour?\n' >"$sf" ;;
      noquestion) printf 'Cause: product decision\nVerdict: owner\nRecommendation: x\n' >"$sf" ;;
    esac
    json false; exit 0 ;;
esac
echo "stub: no action '$act' for $kind" >&2; exit 99
STUB
chmod +x "$tmp/claude-stub"

# --- a scene: a made-up project with one item (#7, size S, autoloop on) and the stubs --------------------------------------------
# new_scene NAME [ADAPTER-EXTRA-JSON] [no-adapter]: sets S, repo, H (handoff folder), wt (the driver's worktree), EV (events), NOTES
# and the environment the driver and the stubs read. The integration branch feature/7-x holds one commit of work.
new_scene() {
  local extra="${2:-}"; [ -n "$extra" ] || extra='{}'
  S="$tmp/$1"; repo="$S/repo"; H="$repo/private/features/7-x"; wt="$S/repo.worktrees/loop-7"
  EV="$S/events"; NOTES="$S/notes"; STUB_DIR="$S/stub"
  mkdir -p "$STUB_DIR/script" "$S/state"; : >"$EV"; : >"$NOTES"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  echo one >"$repo/f"
  if [ "${3:-}" != no-adapter ]; then
    jq -n --arg ev "$EV" --arg land "$S/landed" --argjson extra "$extra" '{
      environments: {dev: {branch: "main"}},
      land: ("echo LANDED >> " + $land),
      code_host: {merge: ("echo MERGED >> " + $land)},
      tracker: {name: "fake", writes: "auto", moments: {
        "planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null,
        "release-checked": null, "released": null, "sent-back": null,
        "autoloop-stopped": ("echo moment autoloop-stopped <N> >> " + $ev),
        "autoloop-resumed": ("echo moment autoloop-resumed <N> >> " + $ev)}}} + $extra' >"$repo/agent-kit.json"
    git -C "$repo" add agent-kit.json
  fi
  git -C "$repo" add f; git -C "$repo" commit -q -m first
  git -C "$repo" checkout -q -b feature/7-x; echo work >"$repo/w"; git -C "$repo" add w; git -C "$repo" commit -q -m work
  git -C "$repo" checkout -q main
  mkdir -p "$H"
  printf 'Title: A thing\nSize: S (owner, /planning, 2026-12-13)\nAutoloop: on (owner, /planning, 2026-12-13)\nDoor: two-way (playtest, 2026-12-14)\n' >"$H/item.md"
  printf '#!/bin/sh\nprintf "%%s\\n" "$1" >>"%s"\necho "notify $1" >>"%s"\n' "$NOTES" "$EV" >"$S/notify"; chmod +x "$S/notify"
  export STUB_DIR STUB_HANDOFF="$H" STUB_MAIN="$repo" STUB_BRANCH=feature/7-x EVENTS="$EV"
  export AGENT_KIT_LOOP_CLAUDE="$tmp/claude-stub" AGENT_KIT_LOOP_NOTIFY="$S/notify"
  export AGENT_KIT_LOOP_MODEL=stage-model AGENT_KIT_LOOP_CRITIC_MODEL=critic-model
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$DRIVER_STAGE_TIMEOUT" AGENT_KIT_LOOP_STALL="$DRIVER_STALL"
  export AGENT_KIT_CHECK_LOG="$S/state/checks.jsonl"
  unset AGENT_KIT_LOOP_MAX_RESOLVES AGENT_KIT_LOOP_MAX_STAGES AGENT_KIT_PROJECT AGENT_KIT_LOOP
}
g() { git -C "$repo" "$@"; }
script() { echo "$2" >"$STUB_DIR/script/$1"; }   # script KIND.K ACTION
write_handoff() { printf 'Integration branch: feature/7-x\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/7-x)" >"$H/playtest-handoff.md"; }
bad() { echo "  $*"; }
# drive LIMIT-SECONDS ARGS...: run the driver in the background from $DIR (default the repo), kill it by PID when it runs past the
# limit. LIMIT is the time the work needs on an idle machine; the kill comes at 4 times that, so a machine busy with other suites
# does not kill a driver that is only slow. A stage that ran past its own limit is caught by the elapsed-time checks, not by this.
drive() {
  local limit=$(( $1 * KILL_FACTOR )) t=0 pid; shift
  ( cd "${DIR:-$repo}" && exec "$loop" "$@" >"$S/out" 2>&1 ) & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$SHORT_WAIT_SECONDS"; t=$((t + 1))
    if [ "$t" -ge $((limit * LOOP_TICKS_PER_SECOND)) ]; then
      kill "$pid" 2>/dev/null; sleep "$KILL_GRACE_SECONDS"; kill -"$SIGKILL" "$pid" 2>/dev/null
      bad "$* (${S##*/}): the driver ran past ${limit}s and was killed"; break
    fi
  done
  wait "$pid" 2>/dev/null; rc=$?
  out="$(cat "$S/out" 2>/dev/null)"; drvpid="$pid"
}
# drive_bg ARGS...: start the driver in the background and leave it running; its PID is in $bgpid (and in the scene's stub folder, so
# the cleanup stops it by PID when a failing scene leaves it). Output goes to $S/out1.
drive_bg() {
  ( cd "${DIR:-$repo}" && exec "$loop" "$@" >"$S/out1" 2>&1 ) & bgpid=$!
  echo "$bgpid" >"$STUB_DIR/driver.pid"
}
# wait_file FILE SECONDS: wait for a file to appear
wait_file() { local i; for i in $(seq 1 $(( $2 * POLLS_PER_SECOND ))); do [ -e "$1" ] && return 0; sleep "$POLL_SECONDS"; done; return 1; }
# wait_driver SECONDS: wait for the background driver; sets bgrc; a driver that runs on is stopped by PID and counted
wait_driver() {
  local i
  for i in $(seq 1 $(( $1 * POLLS_PER_SECOND ))); do kill -0 "$bgpid" 2>/dev/null || break; sleep "$POLL_SECONDS"; done
  if kill -0 "$bgpid" 2>/dev/null; then kill "$bgpid" 2>/dev/null; sleep "$KILL_GRACE_SECONDS"; kill -"$SIGKILL" "$bgpid" 2>/dev/null; bad "the background driver $bgpid ran past ${1}s and was stopped"; fails=$((fails+1)); fi
  wait "$bgpid" 2>/dev/null; bgrc=$?
}
# holds_pid PID: some file under the item's loop folder (not the stage JSON or its stderr) has PID as its first word: the lock
holds_pid() { grep -rEl --exclude='*.json*' --exclude='*.md' -- "^$1([[:space:]]|\$)" "$H" >/dev/null 2>&1; }
kinds() { [ -f "$STUB_DIR/kinds" ] && tr '\n' ' ' <"$STUB_DIR/kinds" | sed 's/ $//'; return 0; }
kinds_are() { local got; got="$(kinds)"; [ "$got" = "$2" ] || { bad "$1: sessions were '$got', want '$2'"; fails=$((fails+1)); }; }
count_kind() { local c=0; [ -f "$STUB_DIR/kinds" ] && c="$(grep -cx "$1" "$STUB_DIR/kinds")"; echo "${c:-0}"; }
has_line() { grep -qxF -- "$2" "$3" 2>/dev/null || { bad "$1: no line '$2' in $(basename "$3"): $(head -c "$SNIPPET_LONG" "$3" 2>/dev/null | tr '\n' '|')"; fails=$((fails+1)); }; }
lacks_text() { ! grep -qF -- "$2" "$3" 2>/dev/null || { bad "$1: $(basename "$3") has '$2'"; fails=$((fails+1)); }; }
count_in() { local c; c="$(grep -cF -- "$1" "$2" 2>/dev/null)"; echo "${c:-0}"; }
nlines() { local c; c="$(grep -c '' "$1" 2>/dev/null)"; echo "${c:-0}"; }
state1() { sed -n 1p "$H/loop-status.md" 2>/dev/null; }
status_has() { grep -qxF -- "$2" "$H/loop-status.md" 2>/dev/null || { bad "$1: loop-status.md has no line '$2': $(head -c "$SNIPPET_LONG" "$H/loop-status.md" 2>/dev/null | tr '\n' '|')"; fails=$((fails+1)); }; }
# flagargs FILE FLAG: the arguments after FLAG up to the next flag, one per line
flagargs() { awk -v f="$2" -v skip="$ARG_PREFIX_LEN" '/^ARG:/ { a = substr($0, skip); if (on && a ~ /^--/) on = 0; if (on) print a; if (a == f) on = 1 }' "$1"; }
flagval() { flagargs "$1" "$2" | head -n 1; }
toolset() { flagargs "$1" --tools | tr ', ' '\n\n' | grep -v '^$' | sort | tr '\n' ' ' | sed 's/ $//'; }
has_arg() { grep -qxF -- "ARG:$2" "$1"; }
sdir() { echo "$STUB_DIR"; }
ready_text="#$ITEM is ready; say \"merge\" in the interactive session"
STAGE_TOOLS="Agent Bash Edit Glob Grep Read Skill ToolSearch Write"
CRITIC_TOOLS="Glob Grep Read Write"
DENIED=('Bash(*agent-kit.json*)' 'Edit(**/agent-kit.json)' 'Write(**/agent-kit.json)')

# stage_flags LABEL CALL-NUMBER STAGE: the flags of one stage session, as step b fixes them
stage_flags() {
  local l="$1" f="$STUB_DIR/call-$2.argv" st="$3" e
  [ -f "$f" ] || { bad "$l: no call $2 was logged"; fails=$((fails+1)); return; }
  [ "$(flagval "$f" -p)" = "/$st $ITEM" ] || { bad "$l: -p is '$(flagval "$f" -p)', want '/$st $ITEM'"; fails=$((fails+1)); }
  [ "$(flagval "$f" --model)" = "${MODEL:-stage-model}" ] || { bad "$l: --model is '$(flagval "$f" --model)', want ${MODEL:-stage-model}"; fails=$((fails+1)); }
  [ "$(flagval "$f" --permission-mode)" = auto ] || { bad "$l: --permission-mode is '$(flagval "$f" --permission-mode)', want auto"; fails=$((fails+1)); }
  [ "$(flagval "$f" --output-format)" = stream-json ] || { bad "$l: --output-format is '$(flagval "$f" --output-format)', want stream-json"; fails=$((fails+1)); }
  has_arg "$f" --verbose || { bad "$l: no --verbose (claude -p takes stream-json only with it)"; fails=$((fails+1)); }
  [ "$(toolset "$f")" = "$STAGE_TOOLS" ] || { bad "$l: --tools are '$(toolset "$f")', want '$STAGE_TOOLS'"; fails=$((fails+1)); }
  for e in "${DENIED[@]}"; do
    grep -qF -- "$e" < <(flagargs "$f" --disallowedTools) || { bad "$l: --disallowedTools lacks '$e'"; fails=$((fails+1)); }
  done
  # git push is not denied: the push-guard hook refuses a push to a long-lived branch, and a stage pushes its short-lived one
  grep -qF -- 'git push' < <(flagargs "$f" --disallowedTools) && { bad "$l: --disallowedTools names git push; the push-guard hook guards it"; fails=$((fails+1)); }
  if [ "$st" = build ]; then has_arg "$f" --strict-mcp-config || { bad "$l: the build session lacks --strict-mcp-config"; fails=$((fails+1)); }
  else has_arg "$f" --strict-mcp-config && { bad "$l: the playtest session has --strict-mcp-config (it needs the project's Playwright server)"; fails=$((fails+1)); }
  fi
  [ "$(cat "$STUB_DIR/call-$2.loop")" = 1 ] || { bad "$l: AGENT_KIT_LOOP was '$(cat "$STUB_DIR/call-$2.loop")', want 1"; fails=$((fails+1)); }
  [ "$(cat "$STUB_DIR/call-$2.cwd")" = "$wt" ] || { bad "$l: the session ran in '$(cat "$STUB_DIR/call-$2.cwd")', want the driver's worktree $wt"; fails=$((fails+1)); }
  [ "$(cat "$STUB_DIR/call-$2.state" 2>/dev/null)" = "State: running" ] || { bad "$l: loop-status.md said '$(cat "$STUB_DIR/call-$2.state" 2>/dev/null)' while the session ran, want 'State: running'"; fails=$((fails+1)); }
}
# the denied list is on every session: stage, critic and resolver
denied_everywhere() {   # denied_everywhere LABEL
  local f e
  for f in "$STUB_DIR"/call-*.argv; do
    [ -f "$f" ] || continue
    for e in "${DENIED[@]}"; do
      grep -qF -- "$e" < <(flagargs "$f" --disallowedTools) || { bad "$1: $(basename "$f") lacks '$e' in --disallowedTools"; fails=$((fails+1)); }
    done
    has_arg "$f" --dangerously-skip-permissions && { bad "$1: $(basename "$f") skips permissions"; fails=$((fails+1)); }
    [ "$(flagval "$f" --permission-mode)" = auto ] || { bad "$1: $(basename "$f") permission mode is '$(flagval "$f" --permission-mode)', want auto"; fails=$((fails+1)); }
    [ "$(cat "${f%.argv}.loop")" = 1 ] || { bad "$1: $(basename "$f") ran without AGENT_KIT_LOOP=1"; fails=$((fails+1)); }
  done
  [ ! -e "$S/landed" ] || { bad "$1: the land or merge command ran: $(cat "$S/landed")"; fails=$((fails+1)); }
}
nothing_started() {   # nothing_started LABEL: a refusal starts no session, no worktree, no state file
  [ ! -e "$STUB_DIR/calls" ] || { bad "$1: a session was started"; fails=$((fails+1)); }
  [ ! -e "$wt" ] || { bad "$1: the worktree was made"; fails=$((fails+1)); }
  [ ! -e "$H/loop-status.md" ] || { bad "$1: loop-status.md was written: $(head -n 1 "$H/loop-status.md")"; fails=$((fails+1)); }
  [ ! -s "$EV" ] || { bad "$1: something was announced or sent: $(head -c "$SNIPPET_SHORT" "$EV")"; fails=$((fails+1)); }
}
refused() {   # refused LABEL: exit 2, one line starting `loop:`, nothing started
  check "$1" "$EXIT_USAGE" "$rc"
  [ -n "$out" ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { bad "$1: expected one line, got: ${out:-nothing}"; fails=$((fails+1)); }
  case "$out" in "loop: "*) ;; *) bad "$1: the line does not start with 'loop: ': $out"; fails=$((fails+1)) ;; esac
  nothing_started "$1"
}

# Red until the driver exists: stop here rather than print a failure for every check below.
[ -x "$loop" ] || { echo "  kit/bin/stages/loop is missing or not executable"; exit 1; }

# size_item SIZE...: item.md with autoloop on and one Size line for each SIZE, in that order
size_item() {
  local v
  { echo 'Title: A thing'; for v in "$@"; do printf 'Size: %s (owner)\n' "$v"; done; echo 'Autoloop: on (owner, /planning, 2026-12-13)'; } >"$H/item.md"
}
size_passes() {   # size_passes LABEL SIZE...: the dry run plans the build
  local label="$1"; shift
  size_item "$@"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "$label: dry run" 0 "$rc"; contains "$label starts the build" "would run: build $ITEM" "$out"
}
spec() { printf 'Spec: %s\n\n%b' "$1" "$2" >"$H/planning-handoff.md"; }   # spec STATE BODY (backslash escapes read)
says() { grep -Eq -- "$2" <<<"$out" || { bad "$1: no match for /$2/ in: ${out:-nothing}"; fails=$((fails+1)); }; }   # says LABEL ERE
# refused_xl LABEL TEXT: a refusal that names the item and XL, and says TEXT (the command to run instead)
refused_xl() {
  refused "$1"
  says "$1: names the item" "(^|[^0-9.])#?$ITEM([^0-9.]|\$)"
  says "$1: names the size" '(^|[^A-Za-z])XL([^A-Za-z]|$)'
  contains "$1: names what to run" "$2" "$out"
  lacks_text "$1: plans no session" "would run:" "$S/out"
  [ ! -e "$H/loop" ] || { bad "$1: the loop/ folder was made"; fails=$((fails+1)); }
}
# child_read LABEL BUILD-ORDER-ENTRY ID: the refusal names /planning ID, read from the first entry
child_read() {
  spec approved "## Build order\n$2\n- $CHILD_EARLIER second\n"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused_xl "XL, $1" "/planning $3"
  [[ "$out" == *"/planning $3" ]] || { bad "XL, $1: the line does not end with /planning $3: $out"; fails=$((fails+1)); }
}
# no_child LABEL: no child can be read: the general command, and /planning for the parent to split it first
no_child() {
  refused_xl "XL, $1" '/planning <first child>'
  says "XL, $1: names /planning for the parent" "/planning $ITEM([^0-9.]|\\.?\$|\\.[^0-9])"
}

# an XL whose spec is approved: refused for real, not only in a dry run
s_xl_start() {
  new_scene xl-start
  size_item XL
  spec approved "## Build order\n- $CHILD first\n"
  drive "$LIMIT_LONG" "$ITEM"; refused_xl "XL with an approved spec" "/planning $CHILD"
}
s_xl_children() {
  new_scene xl-children
  size_item XL
  drive "$LIMIT_SHORT" "$ITEM"; no_child "no planning-handoff.md"
  spec 'in progress' "## Build order\n- $CHILD first\n"
  drive "$LIMIT_SHORT" "$ITEM"; refused_xl "XL, Spec: in progress" "/planning $CHILD"
  child_read "a plain id" "- $CHILD text" "$CHILD"
  child_read "an id with #" "- #$CHILD text" "$CHILD"
  child_read "a local child" "- $CHILD_LOCAL (local) text" "$CHILD_LOCAL"
  child_read "a numbered entry" "1. $CHILD text" "$CHILD"
  child_read "an id in backticks" "- \`$CHILD\` text" "$CHILD"
  child_read "an id in bold" "- **$CHILD** text" "$CHILD"
  child_read "an id in underscore bold" "- __${CHILD}__ text" "$CHILD"
  child_read "an id with an underscore inside" "- $CHILD_UNDERSCORE text" "$CHILD_UNDERSCORE"
  child_read "an id followed by a full stop" "- $CHILD. text" "$CHILD"
  ! grep -Eq -- "/planning $CHILD\.\$" <<<"$out" || { bad "XL, an id followed by a full stop: the stop is part of the id: $out"; fails=$((fails+1)); }
  spec approved "## Slices\n- $CHILD_EARLIER other\n\n## Build order\n- $CHILD first\n"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused_xl "XL, a list under an earlier heading" "/planning $CHILD"
  spec approved "## Slices\n- $CHILD_EARLIER other\n"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; no_child "no ## Build order"
  spec approved "## Build order\n\n## Open questions\n- $CHILD_EARLIER other\n"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; no_child "an empty ## Build order"
  spec approved "## Build order\n- none yet\n- $CHILD_EARLIER second\n"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; no_child "a first entry without an id"
}
# autoloop off changes nothing for an XL: it is refused as an XL; an M is still refused for the autoloop being off
off_item() { printf 'Title: A thing\nSize: %s (owner)\nAutoloop: off (owner, /planning, 2026-12-13)\n' "$1" >"$H/item.md"; }
s_xl_off() {
  new_scene xl-off
  off_item XL
  spec approved "## Build order\n- $CHILD first\n"
  drive "$LIMIT_SHORT" "$ITEM"; refused_xl "XL, autoloop off" "/planning $CHILD"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused_xl "XL, autoloop off, with --dry-run" "/planning $CHILD"
  off_item M
  drive "$LIMIT_SHORT" "$ITEM"; refused "size M, autoloop off"
  contains "size M, autoloop off: says the autoloop is off" "autoloop is off" "$out"
}
# a plan saved with CRLF line endings gives the same child, and no carriage return reaches the output
s_xl_crlf() {
  new_scene xl-crlf
  size_item XL
  printf 'Spec: approved\r\n\r\n## Build order\r\n- %s First child\r\n' "$CHILD" >"$H/planning-handoff.md"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused_xl "XL, CRLF plan" "/planning $CHILD"
  case "$out" in *$'\r'*) bad "XL, CRLF plan: the output holds a carriage return"; fails=$((fails+1)) ;; esac
}

# =============================================================================================================================
# (i) refusals: exit 2, nothing started
# =============================================================================================================================
s_refusals() {
  new_scene refuse
  printf 'Title: A thing\nSize: S (owner)\nAutoloop: off (owner, /planning, 2026-12-13)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM"; refused "autoloop off in item.md"
  printf 'Title: A thing\nSize: S (owner)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM"; refused "no Autoloop line and no adapter key"
  printf 'Title: A thing\nSize: S (owner)\nAutoloop: on (owner, /planning, 2026-12-12)\nAutoloop: off (owner, /planning, 2026-12-13)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM"; refused "the last Autoloop line says off"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused "autoloop off, with --dry-run"
  # the adapter key alone turns it on: then the other refusals apply
  new_scene refuse2 '{"autoloop": true}'
  printf 'Title: A thing\nSize: S (owner)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM_MISSING"; refused "no handoff folder for the id (adapter autoloop true)"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "adapter autoloop true, item.md without a line: dry run" 0 "$rc"
  # no adapter: nothing to announce moments through
  new_scene refuse3 '{}' no-adapter
  drive "$LIMIT_SHORT" "$ITEM"; refused "no adapter"
  # size M and larger need an approved spec
  new_scene refuse4
  printf 'Title: A thing\nSize: M (owner)\nAutoloop: on (owner, /planning, 2026-12-13)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM"; refused "size M, no planning-handoff.md"
  printf 'Spec: in progress\n\n## Build order\n- %s first\n' "$ITEM_OTHER" >"$H/planning-handoff.md"
  drive "$LIMIT_SHORT" "$ITEM"; refused "size M, Spec: in progress"
  printf 'Spec: approved\n\n## Build order\n- %s first\n' "$ITEM_OTHER" >"$H/planning-handoff.md"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "size M with Spec: approved" 0 "$rc"; contains "size M with Spec: approved starts the build" "would run: build $ITEM" "$out"
  # only an XL is split into children: the other sizes and no size pass; the last Size line decides
  size_passes "size L with Spec: approved" L
  size_passes "no Size line"
  size_passes "size XL, then M" XL M
  size_item M XL
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; refused_xl "size M, then XL" "/planning $ITEM_OTHER"
  # usage errors
  new_scene refuse5
  drive "$LIMIT_SHORT"; check "no arguments" "$EXIT_USAGE" "$rc"
  drive "$LIMIT_SHORT" "$ITEM" --nope; check "an unknown flag" "$EXIT_USAGE" "$rc"
  drive "$LIMIT_SHORT" --dry-run; check "--dry-run without an id" "$EXIT_USAGE" "$rc"
  drive "$LIMIT_SHORT" "$ITEM" "$ITEM_OTHER"; check "two ids" "$EXIT_USAGE" "$rc"
  drive "$LIMIT_SHORT" 'a/b'; check "an id with a slash" "$EXIT_USAGE" "$rc"
  drive "$LIMIT_SHORT" "$ITEM;touch x"; check "an id with a semicolon" "$EXIT_USAGE" "$rc"
  [ ! -e "$repo/x" ] || { bad "an id with a semicolon: a command ran"; fails=$((fails+1)); }
  nothing_started "usage errors"
  drive "$LIMIT_SHORT" --help; check "--help" 0 "$rc"; contains "--help names the tool" "loop" "$out"; contains "--help names --dry-run" "--dry-run" "$out"
  nothing_started "--help"
}

# =============================================================================================================================
# (ii) --dry-run: the plan, no session
# =============================================================================================================================
s_dry() {
  new_scene dry
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "dry run, nothing on disk" 0 "$rc"
  has_line "dry run prints the first session" "would run: build 7" "$S/out"
  # one line per session it would start, in order: the build, then the playtest
  [ "$(grep '^would run: ' "$S/out" | tr '\n' '|')" = "would run: build 7|would run: playtest 7|" ] \
    || { bad "dry run, nothing on disk: want 'would run: build $ITEM' then 'would run: playtest $ITEM', got: $(tr '\n' '|' <"$S/out")"; fails=$((fails+1)); }
  nothing_started "dry run, nothing on disk"
  drive "$LIMIT_SHORT" --dry-run "$ITEM"; check "--dry-run before the id" 0 "$rc"; has_line "--dry-run before the id" "would run: build $ITEM" "$S/out"
  write_handoff
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "dry run, a current playtest-handoff.md" 0 "$rc"
  has_line "dry run starts at the playtest" "would run: playtest 7" "$S/out"; lacks_text "dry run does not plan the build again" "would run: build 7" "$S/out"
  [ "$(grep '^would run: ' "$S/out" | tr '\n' '|')" = "would run: playtest $ITEM|" ] || { bad "dry run at the playtest: want only 'would run: playtest $ITEM', got: $(tr '\n' '|' <"$S/out")"; fails=$((fails+1)); }
  nothing_started "dry run, handoff on disk"
  [ "$(g rev-parse main)" = "$(g rev-parse HEAD)" ] || { bad "dry run moved the main folder"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (ii-b) a ready end holds the worktree's ignored files and removes it without a word
# =============================================================================================================================
s_ready_held() {
  new_scene ready-held
  export AGENT_KIT_HELD="$S/held"
  echo ".env" >>"$repo/.git/info/exclude"
  script build.1 envfile
  drive "$LIMIT_LONG" "$ITEM"; check "ready-held: exit 0" 0 "$rc"
  has_line "ready-held: the last line" "loop: #7 ready for merge" "$S/out"
  [ ! -e "$wt" ] || { bad "ready-held: the worktree $wt is still there after a ready end"; fails=$((fails+1)); }
  [ -z "$(g worktree list --porcelain | grep -F "loop-7")" ] || { bad "ready-held: git still lists the loop-7 worktree"; fails=$((fails+1)); }
  held_has "ready-held: the ignored file is held, with its path" "$wt/.env" build-secret
  lacks_text "ready-held: nothing is said about kept or held files" "kept" "$S/out"
  lacks_text "ready-held: no .env in the output" ".env" "$S/out"
}

# a ready end whose removal stops half way says so: nothing else names the folder that is left
s_ready_half() {
  new_scene ready-half
  mkdir -p "$S/halfshim"
  local real_git; real_git="$(command -v git)"
  cat >"$S/halfshim/git" <<SHIM
#!/usr/bin/env bash
case " \$* " in
  *" worktree remove "*)
    for last in "\$@"; do :; done
    admin="\$("$real_git" -C "\$last" rev-parse --absolute-git-dir)"
    rm -rf "\$last/.git" "\$admin"
    echo "cannot delete" >&2; exit 1 ;;
esac
exec "$real_git" "\$@"
SHIM
  chmod +x "$S/halfshim/git"
  PATH="$S/halfshim:$PATH" drive "$LIMIT_LONG" "$ITEM"; check "ready-half: exit 0" 0 "$rc"
  case "$(cat "$S/out")" in *"git removed only part of it"*) ;; *) bad "ready-half: nothing says what is left"; fails=$((fails+1)) ;; esac
}

# =============================================================================================================================
# (iii) the happy path, and what every session is started with (xi, xiii)
# =============================================================================================================================
s_happy() {
  new_scene happy
  local main_before; main_before="$(g rev-parse main)"
  drive "$LIMIT_LONG" "$ITEM"; check "happy: exit 0" 0 "$rc"
  has_line "happy: the last line" "loop: #7 ready for merge" "$S/out"
  kinds_are "happy" "build playtest"
  [ "$(state1)" = "State: ready" ] || { bad "happy: loop-status.md starts with '$(state1)', want 'State: ready'"; fails=$((fails+1)); }
  grep -q '^Updated: ' "$H/loop-status.md" || { bad "happy: loop-status.md has no Updated line"; fails=$((fails+1)); }
  lacks_text "happy: no question in a ready state" "Question:" "$H/loop-status.md"
  lacks_text "happy: no wait line without an After line" "Merge waits:" "$H/loop-status.md"
  [ "$(nlines "$NOTES")" = 1 ] || { bad "happy: $(nlines "$NOTES") notifications, want 1"; fails=$((fails+1)); }
  has_line "happy: the notification" "$ready_text" "$NOTES"
  [ "$(count_in autoloop-stopped "$EV")" = 0 ] && [ "$(count_in autoloop-resumed "$EV")" = 0 ] || { bad "happy: a moment was announced: $(cat "$EV" | tr '\n' '|')"; fails=$((fails+1)); }
  stage_flags "happy: build session" 1 build
  # the Bash deny on agent-kit.json blocks a `cat` too, so every stage session is told to read it with the Read tool
  for k in 1 "$STAGES_HAPPY"; do
    flagval "$STUB_DIR/call-$k.argv" --append-system-prompt | grep -q 'agent-kit.json.*Read tool' || { bad "happy: session $k has no --append-system-prompt saying to read agent-kit.json with the Read tool: '$(flagval "$STUB_DIR/call-$k.argv" --append-system-prompt)'"; fails=$((fails+1)); }
  done
  grep -E 'leave out edits to `agent-kit.json`' "$src/kit/docs/stages.md" | grep -q 'Read tool' || { bad "stages.md: the line on the denied tools does not say to read agent-kit.json with the Read tool"; fails=$((fails+1)); }
  grep -E 'leave out edits to `agent-kit.json`' "$src/kit/docs/stages.md" | grep -q 'push-guard' || { bad "stages.md: the line on the denied tools does not say the push-guard hook guards git push"; fails=$((fails+1)); }
  stage_flags "happy: playtest session" "$PLAYTEST_STAGE_NUMBER" playtest
  for k in 1 "$STAGES_HAPPY"; do
    [ "$(cat "$STUB_DIR/call-$k.head")" = "$main_before" ] || { bad "happy: session $k started at '$(cat "$STUB_DIR/call-$k.head")', want the dev tip $main_before"; fails=$((fails+1)); }
    [ "$(cat "$STUB_DIR/call-$k.symref")" = 1 ] || { bad "happy: session $k ran on a branch; the worktree must be detached"; fails=$((fails+1)); }
  done
  # the stage output is saved by stage number
  for k in 1 "$STAGES_HAPPY"; do
    jq -se '[.[] | select(.type == "result")] | last | .is_error == false' "$H/loop/stage-$k.json" >/dev/null 2>&1 || { bad "happy: $H/loop/stage-$k.json is not the session's JSON: $(head -c "$SNIPPET_SHORT" "$H/loop/stage-$k.json" 2>&1)"; fails=$((fails+1)); }
  done
  grep -q 'stub build 1' "$H/loop/stage-1.json" 2>/dev/null || { bad "happy: stage-1.json is not the build session's output"; fails=$((fails+1)); }
  grep -q 'stub playtest 1' "$H/loop/stage-2.json" 2>/dev/null || { bad "happy: stage-2.json is not the playtest session's output"; fails=$((fails+1)); }
  [ ! -e "$H/loop/stage-3.json" ] || { bad "happy: a third stage file"; fails=$((fails+1)); }
  # the loop ends before the land; its worktree is gone when it ends ready; the main folder and the dev branch are as they were
  denied_everywhere "happy"
  [ ! -e "$wt" ] || { bad "happy: the worktree $wt is still there after a ready end"; fails=$((fails+1)); }
  ! g worktree list --porcelain | grep -qF "loop-7" || { bad "happy: git still lists the loop-7 worktree"; fails=$((fails+1)); }
  [ "$(g rev-parse main)" = "$main_before" ] || { bad "happy: the dev branch moved"; fails=$((fails+1)); }
  [ "$(g rev-parse --abbrev-ref HEAD)" = main ] || { bad "happy: the main folder is not on main any more"; fails=$((fails+1)); }
  [ -z "$(g status --porcelain --untracked-files=no)" ] || { bad "happy: the main folder has changes"; fails=$((fails+1)); }
  g show-ref --verify --quiet refs/heads/feature/7-x || { bad "happy: the integration branch is gone"; fails=$((fails+1)); }
  [ -f "$H/item.md" ] && grep -q '^Autoloop: on' "$H/item.md" || { bad "happy: item.md was changed"; fails=$((fails+1)); }
  # the events are in order: build, playtest, then the notification
  [ "$(tr '\n' '|' <"$EV")" = "session build|session playtest|notify $ready_text|" ] || { bad "happy: events were '$(tr '\n' '|' <"$EV")'"; fails=$((fails+1)); }
}

# =============================================================================================================================
# After: a playtest.md whose verdict waits for another item (exit 3) is ready: no new build or playtest, and the end says why
# =============================================================================================================================
after_scene() {   # after_scene NAME LINE: the scene's item carries this After line, and the awaited item has a folder
  new_scene "$1"
  printf '%s\n' "$2" >>"$H/item.md"
  mkdir -p "$repo/private/features/$AWAITED-y"; printf 'Title: the awaited one\n' >"$repo/private/features/$AWAITED-y/item.md"
}
s_after_wait() {
  local line="after $AWAITED (shares the table): not on main yet"
  after_scene after-wait "After: $AWAITED (shares the table)"
  drive "$LIMIT_LONG" "$ITEM"; check "after-wait: exit 0" 0 "$rc"
  has_line "after-wait: the last line" "loop: #7 ready for merge; the merge waits: $line" "$S/out"
  kinds_are "after-wait" "build playtest"
  [ "$(state1)" = "State: ready" ] || { bad "after-wait: loop-status.md starts with '$(state1)', want 'State: ready'"; fails=$((fails+1)); }
  status_has "after-wait" "Merge waits: $line"
  has_line "after-wait: the notification" "#$ITEM is ready; its merge waits: $line" "$NOTES"
  lacks_text "after-wait: the notification does not say merge it" 'say "merge"' "$NOTES"
  # a second start finds it ready: nothing is built or playtested again
  drive "$LIMIT_LONG" "$ITEM"; check "after-wait: second start: exit 0" 0 "$rc"
  has_line "after-wait: second start: the last line" "loop: #7 ready for merge; the merge waits: $line" "$S/out"
  kinds_are "after-wait: second start" "build playtest"
  # a dry run says the same wait, and starts nothing
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "after-wait: dry run: exit 0" 0 "$rc"
  has_line "after-wait: dry run" "loop: #7 is already ready for merge; the merge waits: $line; nothing would run" "$S/out"
  lacks_text "after-wait: dry run: no session planned" "would run:" "$S/out"
  kinds_are "after-wait: dry run" "build playtest"
}
s_after_unreadable() {
  after_scene after-unreadable "after: $AWAITED (shares the table)"
  drive "$LIMIT_LONG" "$ITEM"; check "after-unreadable: exit 0" 0 "$rc"
  kinds_are "after-unreadable" "build playtest"
  [ "$(state1)" = "State: ready" ] || { bad "after-unreadable: loop-status.md starts with '$(state1)', want 'State: ready'"; fails=$((fails+1)); }
  grep -q '^loop: #7 ready for merge; the merge waits: .*features/7-x/item.md' "$S/out" || { bad "after-unreadable: the last line does not name the item.md: $(tail -n 1 "$S/out")"; fails=$((fails+1)); }
  grep -q '^Merge waits: .*features/7-x/item.md' "$H/loop-status.md" || { bad "after-unreadable: loop-status.md has no 'Merge waits:' line that names the item.md"; fails=$((fails+1)); }
}

# by default /build runs on sonnet; playtest, the resolver and the critic on opus (no AGENT_KIT_LOOP_MODEL set)
s_defaults() {
  new_scene defaults
  unset AGENT_KIT_LOOP_MODEL AGENT_KIT_LOOP_CRITIC_MODEL AGENT_KIT_LOOP_STAGE_TIMEOUT AGENT_KIT_LOOP_STALL
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "defaults: exit 0 after one resolve" 0 "$rc"
  kinds_are "defaults" "build critic resolver build playtest"
  for k in "$CALL_THIRD" "$CALL_FIFTH"; do [ "$(flagval "$STUB_DIR/call-$k.argv" --model)" = opus ] || { bad "defaults: call $k --model is '$(flagval "$STUB_DIR/call-$k.argv" --model)', want opus"; fails=$((fails+1)); }; done
  for k in 1 "$CALL_FOURTH"; do [ "$(flagval "$STUB_DIR/call-$k.argv" --model)" = sonnet ] || { bad "defaults: the build's call $k --model is '$(flagval "$STUB_DIR/call-$k.argv" --model)', want sonnet"; fails=$((fails+1)); }; done
  [ "$(flagval "$STUB_DIR/call-2.argv" --model)" = opus ] || { bad "defaults: the critic's --model is '$(flagval "$STUB_DIR/call-2.argv" --model)', want opus"; fails=$((fails+1)); }
  for k in 1 "$CALL_CRITIC"; do [ "$(cat "$STUB_DIR/call-$k.tool")" = claude ] || { bad "defaults: call $k ran with AGENT_KIT_TOOL '$(cat "$STUB_DIR/call-$k.tool")', want claude"; fails=$((fails+1)); }; done
  # the defaults are tiers read from tiers.json, not a model written in the driver
  new_scene tiers-file
  unset AGENT_KIT_LOOP_MODEL AGENT_KIT_LOOP_CRITIC_MODEL
  echo '{"claude": {"strong": {"model": "claude-opus-5-5"}, "standard": {"model": "claude-sonnet-5-5"}}}' >"$tmp/tiers-strong.json"
  script build.1 fail; script critic.default env
  AGENT_KIT_TIERS="$tmp/tiers-strong.json" drive "$LIMIT_LONG" "$ITEM"
  [ "$(flagval "$STUB_DIR/call-1.argv" --model)" = claude-sonnet-5-5 ] || { bad "tiers-file: the build's --model is '$(flagval "$STUB_DIR/call-1.argv" --model)', want claude-sonnet-5-5"; fails=$((fails+1)); }
  [ "$(flagval "$STUB_DIR/call-2.argv" --model)" = opus ] || { bad "tiers-file: the critic's --model is '$(flagval "$STUB_DIR/call-2.argv" --model)', want opus (the models.json name comes before the tier)"; fails=$((fails+1)); }
  # AGENT_KIT_LOOP_MODEL and the critic's model are separate settings
  new_scene models
  export AGENT_KIT_LOOP_MODEL=sonnet AGENT_KIT_LOOP_CRITIC_MODEL=haiku
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"
  [ "$(flagval "$STUB_DIR/call-1.argv" --model)" = sonnet ] || { bad "models: the build's --model is '$(flagval "$STUB_DIR/call-1.argv" --model)', want sonnet"; fails=$((fails+1)); }
  [ "$(flagval "$STUB_DIR/call-2.argv" --model)" = haiku ] || { bad "models: the critic's --model is '$(flagval "$STUB_DIR/call-2.argv" --model)', want haiku"; fails=$((fails+1)); }
}

# an unavailable model: with opus on the unavailable list, the strong tier and the critic's model are off, so no session gets a
# --model argument (an empty one is as wrong as opus): each session follows the session model. AGENT_KIT_LOOP_CRITIC_MODEL still wins.
s_models_off() {
  new_scene models-off
  unset AGENT_KIT_LOOP_MODEL AGENT_KIT_LOOP_CRITIC_MODEL
  printf '# opus is not available here\nopus\n' >"$S/models-off"; export AGENT_KIT_MODELS_OFF="$S/models-off"
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "models-off: exit 0 after one resolve" 0 "$rc"
  kinds_are "models-off" "build critic resolver build playtest"
  for k in 1 "$CALL_FOURTH"; do [ "$(flagval "$STUB_DIR/call-$k.argv" --model)" = sonnet ] || { bad "models-off: the build's call $k --model is '$(flagval "$STUB_DIR/call-$k.argv" --model)', want sonnet"; fails=$((fails+1)); }; done
  for k in "$CALL_CRITIC" "$CALL_THIRD" "$CALL_FIFTH"; do
    has_arg "$STUB_DIR/call-$k.argv" --model && { bad "models-off: call $k was given --model ('$(flagval "$STUB_DIR/call-$k.argv" --model)'), want none"; fails=$((fails+1)); }
  done
  new_scene models-off-critic
  unset AGENT_KIT_LOOP_MODEL; export AGENT_KIT_LOOP_CRITIC_MODEL=haiku
  export AGENT_KIT_MODELS_OFF="$S/models-off"; printf 'opus\n' >"$S/models-off"
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"
  [ "$(flagval "$STUB_DIR/call-2.argv" --model)" = haiku ] || { bad "models-off-critic: the critic's --model is '$(flagval "$STUB_DIR/call-2.argv" --model)', want haiku (the variable wins)"; fails=$((fails+1)); }
  [ "$(flagval "$STUB_DIR/call-1.argv" --model)" = sonnet ] || { bad "models-off-critic: the build's --model is '$(flagval "$STUB_DIR/call-1.argv" --model)', want sonnet"; fails=$((fails+1)); }
  # a list with a comment and blank lines only keeps every default
  new_scene models-off-none
  unset AGENT_KIT_LOOP_MODEL AGENT_KIT_LOOP_CRITIC_MODEL
  printf '# nothing is off\n\n   \n' >"$S/models-off"; export AGENT_KIT_MODELS_OFF="$S/models-off"
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"
  [ "$(flagval "$STUB_DIR/call-2.argv" --model)" = opus ] || { bad "models-off-none: the critic's --model is '$(flagval "$STUB_DIR/call-2.argv" --model)', want opus"; fails=$((fails+1)); }
  [ "$(flagval "$STUB_DIR/call-1.argv" --model)" = sonnet ] || { bad "models-off-none: the build's --model is '$(flagval "$STUB_DIR/call-1.argv" --model)', want sonnet"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (iv) a stop the critic resolves: the resolver runs, the moment is announced, the stage runs again, no notification
# =============================================================================================================================
resolve_case() {   # resolve_case NAME STAGE ACTION CRITIC-ACTION: the first session of STAGE does ACTION, the critic says CRITIC-ACTION
  local name="$1" st="$2" act="$3" crit="$4" want laststage
  new_scene "$name"
  script "$st.1" "$act"; script critic.default "$crit"
  drive "$LIMIT_LONG" "$ITEM"; check "$name: exit 0" 0 "$rc"
  if [ "$st" = build ]; then want="build critic resolver build playtest"; laststage=1
  elif [ "$act" = notready ]; then want="build playtest critic resolver build playtest"; laststage="$PLAYTEST_STAGE_NUMBER"   # a not ready playtest sends the loop back to the build
  else want="build playtest critic resolver playtest"; laststage="$PLAYTEST_STAGE_NUMBER"; fi
  kinds_are "$name" "$want"
  [ "$(state1)" = "State: ready" ] || { bad "$name: loop-status.md starts with '$(state1)', want 'State: ready'"; fails=$((fails+1)); }
  has_line "$name: ends ready" "loop: #7 ready for merge" "$S/out"
  [ "$(nlines "$NOTES")" = 1 ] || { bad "$name: $(nlines "$NOTES") notifications, want only the ready one: $(tr '\n' '|' <"$NOTES")"; fails=$((fails+1)); }
  has_line "$name: the only notification is the ready one" "$ready_text" "$NOTES"
  [ "$(count_in "moment autoloop-resumed $ITEM" "$EV")" = 1 ] || { bad "$name: autoloop-resumed was announced $(count_in "moment autoloop-resumed $ITEM" "$EV") times, want 1"; fails=$((fails+1)); }
  [ "$(count_in autoloop-stopped "$EV")" = 0 ] || { bad "$name: autoloop-stopped was announced for a resolved stop"; fails=$((fails+1)); }
  [ -f "$H/stop-1.md" ] || { bad "$name: no stop-1.md in the handoff folder"; fails=$((fails+1)); }
  [ ! -e "$H/stop-2.md" ] || { bad "$name: a second stop file"; fails=$((fails+1)); }
  grep -q '^## Done' "$H/stop-1.md" 2>/dev/null || { bad "$name: the resolver did not write '## Done' into stop-1.md"; fails=$((fails+1)); }
  grep -qF stop-1.md "$STUB_DIR/call-$(( $(echo "$want" | tr ' ' '\n' | grep -n '^resolver$' | cut -d: -f1) )).prompt" || { bad "$name: the resolver's prompt does not name stop-1.md"; fails=$((fails+1)); }
  grep -qF '## Done' "$STUB_DIR/call-$(( $(echo "$want" | tr ' ' '\n' | grep -n '^resolver$' | cut -d: -f1) )).prompt" || { bad "$name: the resolver's prompt does not name the '## Done' heading"; fails=$((fails+1)); }
  # the critic's prompt names the stop reason, the handoff folder, the last stage JSON and the file to write
  local cn cp; cn="$(echo "$want" | tr ' ' '\n' | grep -n '^critic$' | cut -d: -f1)"; cp="$STUB_DIR/call-$cn.prompt"
  grep -qF "$H" "$cp" || { bad "$name: the critic's prompt does not name the handoff folder $H"; fails=$((fails+1)); }
  grep -qF "stage-$laststage.json" "$cp" || { bad "$name: the critic's prompt does not name the last stage JSON (stage-$laststage.json)"; fails=$((fails+1)); }
  grep -qF "stop-1.md" "$cp" || { bad "$name: the critic's prompt does not name stop-1.md"; fails=$((fails+1)); }
  # the critic's flags
  local cf="$STUB_DIR/call-$cn.argv" e
  [ "$(flagval "$cf" --model)" = critic-model ] || { bad "$name: the critic's --model is '$(flagval "$cf" --model)'"; fails=$((fails+1)); }
  [ "$(toolset "$cf")" = "$CRITIC_TOOLS" ] || { bad "$name: the critic's --tools are '$(toolset "$cf")', want '$CRITIC_TOOLS'"; fails=$((fails+1)); }
  [ "$(flagval "$cf" --permission-mode)" = auto ] || { bad "$name: the critic's permission mode"; fails=$((fails+1)); }
  [ "$(flagval "$cf" --output-format)" = stream-json ] || { bad "$name: the critic's output format"; fails=$((fails+1)); }
  local nst; nst="$(echo "$want" | tr ' ' '\n' | grep -cE '^(build|playtest)$')"
  [ -f "$H/loop/stage-$nst.json" ] || { bad "$name: stage-$nst.json is missing ($nst stage sessions ran)"; fails=$((fails+1)); }
  [ ! -e "$H/loop/stage-$((nst + 1)).json" ] || { bad "$name: a stage file after stage-$nst (critic or resolver output counted as a stage)"; fails=$((fails+1)); }
  denied_everywhere "$name"
  [ ! -e "$wt" ] || { bad "$name: the worktree is still there after a ready end"; fails=$((fails+1)); }
  # the resolver has the stage's flags: the same model and the same tool list
  local rn rf; rn="$(echo "$want" | tr ' ' '\n' | grep -n '^resolver$' | cut -d: -f1)"; rf="$STUB_DIR/call-$rn.argv"
  [ "$(flagval "$rf" --model)" = stage-model ] || { bad "$name: the resolver's --model is '$(flagval "$rf" --model)', want stage-model"; fails=$((fails+1)); }
  [ "$(toolset "$rf")" = "$STAGE_TOOLS" ] || { bad "$name: the resolver's --tools are '$(toolset "$rf")'"; fails=$((fails+1)); }
  for e in "${DENIED[@]}"; do grep -qF -- "$e" < <(flagargs "$rf" --disallowedTools) || { bad "$name: the resolver's --disallowedTools lacks '$e'"; fails=$((fails+1)); }; done
  [ "$(flagval "$rf" --permission-mode)" = auto ] || { bad "$name: the resolver's permission mode"; fails=$((fails+1)); }
  # the stage ran again with the same prompt
  local second rst; second="$(( rn + 1 ))"; rst="$(echo "$want" | tr ' ' '\n' | sed -n "${second}p")"
  [ "$(flagval "$STUB_DIR/call-$second.argv" -p)" = "/$rst $ITEM" ] || { bad "$name: the session after the resolver is not '/$rst $ITEM': '$(flagval "$STUB_DIR/call-$second.argv" -p)'"; fails=$((fails+1)); }
}
s_resolve_env() { resolve_case resolve-env build fail env; }
s_resolve_gap() { resolve_case resolve-gap build fail gap; }
s_stop_is_error() { resolve_case stop-iserror build iserror env; }
s_stop_nohandoff() { resolve_case stop-nohandoff build nohandoff env; }
s_stop_notready() { resolve_case stop-notready playtest notready env; }
s_stop_noproof() { resolve_case stop-noproof playtest noproof env; }   # ready without the proof rows the plan asks for stops the loop
s_stop_nofile() { resolve_case stop-nofile playtest nofile env; }
s_stop_playtest_crash() { resolve_case stop-pcrash playtest fail env; }

# =============================================================================================================================
# (v) the owner: a product decision, a risk or a kit defect, whatever the Verdict line says
# =============================================================================================================================
owner_case() {   # owner_case NAME CRITIC-ACTION QUESTION
  local name="$1" crit="$2" q="$3"
  new_scene "$name"
  script build.1 fail; script critic.default "$crit"
  drive "$LIMIT_LONG" "$ITEM"; check "$name: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "$name" "build critic"
  [ "$(state1)" = "State: stopped (owner)" ] || { bad "$name: loop-status.md starts with '$(state1)', want 'State: stopped (owner)'"; fails=$((fails+1)); }
  grep -q '^Updated: ' "$H/loop-status.md" || { bad "$name: no Updated line"; fails=$((fails+1)); }
  status_has "$name: the question" "Question: $q"
  status_has "$name: the stop file" "See: stop-1.md"
  has_line "$name: the driver says so" "loop: #7 stopped: $q" "$S/out"
  [ "$(count_in "moment autoloop-stopped $ITEM" "$EV")" = 1 ] || { bad "$name: autoloop-stopped announced $(count_in "moment autoloop-stopped $ITEM" "$EV") times, want 1"; fails=$((fails+1)); }
  [ "$(count_in autoloop-resumed "$EV")" = 0 ] || { bad "$name: autoloop-resumed announced on a first run"; fails=$((fails+1)); }
  [ "$(nlines "$NOTES")" = 1 ] || { bad "$name: $(nlines "$NOTES") notifications, want 1"; fails=$((fails+1)); }
  has_line "$name: the notification is the question" "#$ITEM: $q" "$NOTES"
  [ "$crit" = none ] || [ -f "$H/stop-1.md" ] || { bad "$name: no stop-1.md"; fails=$((fails+1)); }
  [ -d "$wt" ] || { bad "$name: the worktree was removed on an owner stop"; fails=$((fails+1)); }
  [ "$(count_kind resolver)" = 0 ] || { bad "$name: a resolver ran"; fails=$((fails+1)); }
  [ ! -e "$H/playtest.md" ] && [ ! -e "$H/playtest-handoff.md" ] || { bad "$name: the loop went on after the stop"; fails=$((fails+1)); }
  denied_everywhere "$name"
}
s_owner_decision() { owner_case owner-decision owner "Which colour should the button be?"; }
s_owner_risk() { owner_case owner-risk risk-owner "Is it safe to run the data migration?"; }
s_owner_tracker_down() {   # the tracker refuses the move: the stop goes on, and the driver prints what the tracker said
  new_scene owner-tracker
  jq '.tracker.moments["autoloop-stopped"] = "echo saved in /x/failed/1 >&2; exit 1"' "$repo/agent-kit.json" >"$S/ak"; cp "$S/ak" "$repo/agent-kit.json"
  git -C "$repo" commit -q -am "tracker down"
  script build.1 fail; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM"; check "tracker down: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  grep -qF "saved in /x/failed/1" "$S/out" || { bad "tracker down: the driver does not say what the tracker said"; fails=$((fails+1)); }
}
s_owner_risk_resolve() { owner_case owner-riskres risk-resolve "May the migration drop the old table?"; }
s_owner_product_resolve() { owner_case owner-prodres product-resolve "Which colour should the button be?"; }
# a kit defect is the owner's even with Verdict: resolve: a workaround in the project spent resolves and hid the defect
s_owner_kit_defect() { owner_case owner-kit kit "Should the kit be fixed first?"; }

# (vi) a missing or malformed stop file is an owner stop with the "no usable answer" question
s_unusable() {
  local act
  for act in none garbage nocause noverdict badcause badverdict noquestion; do
    owner_case "unusable-$act" "$act" "The critic gave no usable answer for the stop; see stop-1.md"
  done
}

# (vii) resolves are capped per stage run
s_cap() {
  local cap
  for cap in 0 1 "$CAP_HIGH"; do
    new_scene "cap-$cap"
    export AGENT_KIT_LOOP_MAX_RESOLVES="$cap"
    script build.default fail; script critic.default env
    drive "$LIMIT_LONG" "$ITEM"; check "cap $cap: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
    [ "$(count_kind resolver)" = "$cap" ] || { bad "cap $cap: $(count_kind resolver) resolvers ran, want $cap"; fails=$((fails+1)); }
    [ "$(state1)" = "State: stopped (owner)" ] || { bad "cap $cap: loop-status.md starts with '$(state1)'"; fails=$((fails+1)); }
    grep -q '^Question: .' "$H/loop-status.md" || { bad "cap $cap: no question in loop-status.md"; fails=$((fails+1)); }
    [ "$(nlines "$NOTES")" = 1 ] || { bad "cap $cap: $(nlines "$NOTES") notifications, want 1"; fails=$((fails+1)); }
    [ "$(count_in autoloop-stopped "$EV")" = 1 ] || { bad "cap $cap: autoloop-stopped announced $(count_in autoloop-stopped "$EV") times, want 1"; fails=$((fails+1)); }
    [ "$(count_kind build)" = "$((cap + 1))" ] || { bad "cap $cap: the build ran $(count_kind build) times, want $((cap + 1))"; fails=$((fails+1)); }
    [ "$(count_in 'moment autoloop-resumed' "$EV")" = "$cap" ] || { bad "cap $cap: autoloop-resumed announced $(count_in 'moment autoloop-resumed' "$EV") times, want $cap (once per resolve)"; fails=$((fails+1)); }
    grep -qF "$(sed -n 's/^Question: //p' "$H/loop-status.md" | head -n 1)" "$NOTES" || { bad "cap $cap: the notification is not the Question line"; fails=$((fails+1)); }
  done
  # the default is two resolves per stage run
  new_scene cap-default
  script build.default fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "cap default: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  [ "$(count_kind resolver)" = "$WANT_RESOLVERS" ] || { bad "cap default: $(count_kind resolver) resolvers ran, want $WANT_RESOLVERS"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (viii) a stage past its time limit or without progress is killed by PID and counts as a stop
# =============================================================================================================================
timeout_case() {   # timeout_case NAME WORD STAGE
  local name="$1" word="$2" st="$3" want pid t0 t1
  new_scene "$name"
  case "$word" in
    timeout) export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT" ;;
    stalled) export AGENT_KIT_LOOP_STALL="$SHORT_STALL" ;;
  esac
  script "$st.1" sleep; script critic.default env
  t0="$(date +%s)"
  drive "$LIMIT_TIMEOUT_SCENE" "$ITEM"; t1="$(date +%s)"
  check "$name: exit 0 after the resolve" 0 "$rc"
  if [ "$st" = build ]; then want="build critic resolver build playtest"; else want="build playtest critic resolver playtest"; fi
  kinds_are "$name" "$want"
  # the stub sleeps SLEEP_STAGE seconds: a stage that was not stopped at its short limit takes all of them and more
  [ "$((t1 - t0))" -lt "$SLEEP_STAGE" ] || { bad "$name: took $((t1 - t0))s; the stage was not stopped at its limit"; fails=$((fails+1)); }
  pid="$(cat "$STUB_DIR/sleeper.pid" 2>/dev/null)"
  [ -n "$pid" ] || { bad "$name: the sleeping stage never started"; fails=$((fails+1)); }
  if [ -n "$pid" ]; then
    case "$(ps -p "$pid" -o command= 2>/dev/null)" in
      *"sleep $SLEEP_STAGE"*|*claude-stub*) bad "$name: the stage process $pid is still running"; fails=$((fails+1)); reap "$pid" ;;
    esac
  fi
  local cn; cn="$(echo "$want" | tr ' ' '\n' | grep -n '^critic$' | cut -d: -f1)"
  grep -qi "$word" "$STUB_DIR/call-$cn.prompt" || { bad "$name: the critic's prompt does not name the stop reason '$word': $(head -c "$SNIPPET_MEDIUM" "$STUB_DIR/call-$cn.prompt")"; fails=$((fails+1)); }
  [ "$(nlines "$NOTES")" = 1 ] || { bad "$name: $(nlines "$NOTES") notifications, want only the ready one"; fails=$((fails+1)); }
  denied_everywhere "$name"
}
s_timeout_build() { timeout_case timeout-build timeout build; }
s_timeout_playtest() { timeout_case timeout-playtest timeout playtest; }
s_stalled() { timeout_case stalled-build stalled build; }
# a stage that keeps changing files in the handoff folder is not stalled
s_progress() {
  new_scene progress
  export AGENT_KIT_LOOP_STALL=3
  script build.1 slowok
  drive "$LIMIT_LONG" "$ITEM"; check "progress: exit 0" 0 "$rc"
  kinds_are "progress: a stage that writes into the handoff folder is not stalled" "build playtest"
  [ ! -e "$H/stop-1.md" ] || { bad "progress: a stop file was written"; fails=$((fails+1)); }
}
# a stage that writes nothing into the handoff folder itself but keeps streaming its output is not stalled
s_progress_stream() {
  new_scene progress-stream
  export AGENT_KIT_LOOP_STALL=3
  script build.1 streamok
  drive "$LIMIT_LONG" "$ITEM"; check "progress-stream: exit 0" 0 "$rc"
  kinds_are "progress-stream: a stage that keeps streaming output is not stalled" "build playtest"
  [ ! -e "$H/stop-1.md" ] || { bad "progress-stream: a stop file was written"; fails=$((fails+1)); }
}
# a stall or a timeout that the critic sends to the owner
s_timeout_owner() {
  new_scene timeout-owner
  export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  script build.1 sleep; script critic.default owner
  drive "$LIMIT_TIMEOUT_SCENE" "$ITEM"; check "timeout, owner: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "timeout, owner" "build critic"
  [ "$(state1)" = "State: stopped (owner)" ] || { bad "timeout, owner: state '$(state1)'"; fails=$((fails+1)); }
  local pid; pid="$(cat "$STUB_DIR/sleeper.pid" 2>/dev/null)"
  case "$(ps -p "$pid" -o command= 2>/dev/null)" in *"sleep $SLEEP_STAGE"*|*claude-stub*) bad "timeout, owner: the stage process $pid is still running"; fails=$((fails+1)); reap "$pid" ;; esac
}

# =============================================================================================================================
# the limits from the optional `loop` object in agent-kit.json; an environment variable still wins
# =============================================================================================================================
s_config_timeout() {
  new_scene cfg-timeout "{\"loop\": {\"stage_timeout\": $SHORT_STAGE_TIMEOUT}}"
  unset AGENT_KIT_LOOP_STAGE_TIMEOUT
  script build.1 sleep; script critic.default env
  local t0 t1; t0="$(date +%s)"; drive "$LIMIT_TIMEOUT_SCENE" "$ITEM"; t1="$(date +%s)"
  check "cfg-timeout: exit 0 after the resolve" 0 "$rc"
  [ "$((t1 - t0))" -lt "$SLEEP_STAGE" ] || { bad "cfg-timeout: took $((t1 - t0))s; loop.stage_timeout was not read"; fails=$((fails+1)); }
  grep -qF "ran past $SHORT_STAGE_TIMEOUT seconds" "$STUB_DIR/call-2.prompt" 2>/dev/null || { bad "cfg-timeout: the critic's prompt does not name the configured limit: $(head -c "$SNIPPET_MEDIUM" "$STUB_DIR/call-2.prompt" 2>/dev/null)"; fails=$((fails+1)); }
}
s_config_stall() {
  new_scene cfg-stall "{\"loop\": {\"stall\": $SHORT_STALL}}"
  unset AGENT_KIT_LOOP_STALL
  script build.1 sleep; script critic.default env
  drive "$LIMIT_TIMEOUT_SCENE" "$ITEM"; check "cfg-stall: exit 0 after the resolve" 0 "$rc"
  grep -qF "changed for $SHORT_STALL seconds" "$STUB_DIR/call-2.prompt" 2>/dev/null || { bad "cfg-stall: the critic's prompt does not name the configured stall: $(head -c "$SNIPPET_MEDIUM" "$STUB_DIR/call-2.prompt" 2>/dev/null)"; fails=$((fails+1)); }
}
s_config_resolves() {
  new_scene cfg-resolves '{"loop": {"max_resolves": 0}}'
  script build.default fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "cfg-resolves: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  [ "$(count_kind resolver)" = 0 ] || { bad "cfg-resolves: $(count_kind resolver) resolvers ran, want 0 (loop.max_resolves)"; fails=$((fails+1)); }
  # the environment variable wins over the key
  new_scene cfg-resolves-env '{"loop": {"max_resolves": 0}}'
  export AGENT_KIT_LOOP_MAX_RESOLVES=1
  script build.default fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "cfg-resolves-env: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  [ "$(count_kind resolver)" = 1 ] || { bad "cfg-resolves-env: $(count_kind resolver) resolvers ran, want 1 (AGENT_KIT_LOOP_MAX_RESOLVES wins)"; fails=$((fails+1)); }
  # a value that is not a whole number is refused before anything starts
  new_scene cfg-bad '{"loop": {"stall": "soon"}}'
  unset AGENT_KIT_LOOP_STALL
  drive "$LIMIT_SHORT" "$ITEM"; refused "cfg-bad: loop.stall is not a number"
  contains "cfg-bad: names the key" "loop.stall" "$out"
  # the adapter doc has the key, next to autoloop, with its three fields
  local row; row="$(grep -E '^\| `loop` \|' "$src/kit/docs/project-adapter.md")"
  [ -n "$row" ] || { bad "project-adapter.md: no table row for the loop key"; fails=$((fails+1)); }
  for k in stage_timeout stall max_resolves AGENT_KIT_LOOP; do grep -qF "$k" <<<"$row" || { bad "project-adapter.md: the loop row lacks $k"; fails=$((fails+1)); }; done
  [ "$(grep -A1 -E '^\| `autoloop` \|' "$src/kit/docs/project-adapter.md" | tail -n 1 | cut -c1-10)" = '| `loop` |' ] || { bad "project-adapter.md: the loop row does not sit next to the autoloop row"; fails=$((fails+1)); }
}

# =============================================================================================================================
# the build session gets the tracker's MCP server, and only that one, when tracker.mcp_server names it
# =============================================================================================================================
LINEAR_ENTRY='{"type":"http","url":"https://mcp.example.com/linear"}'
OTHER_ENTRY='{"command":"npx","args":["other-server"]}'
mcp_key() { jq --arg n "$1" '.tracker.mcp_server = $n' "$repo/agent-kit.json" >"$repo/agent-kit.json.tmp" && mv "$repo/agent-kit.json.tmp" "$repo/agent-kit.json"; }
mcp_one() {   # mcp_one LABEL: the build session (call 1) got --mcp-config with exactly the linear entry; the playtest none
  local f="$STUB_DIR/call-1.mcp"
  [ -f "$f" ] || { bad "$1: the build session got no --mcp-config"; fails=$((fails+1)); return; }
  [ "$(jq -c '.mcpServers | keys' "$f")" = '["linear"]' ] || { bad "$1: --mcp-config holds $(jq -c '.mcpServers | keys' "$f"), want only linear"; fails=$((fails+1)); }
  [ "$(jq -c '.mcpServers.linear' "$f")" = "$LINEAR_ENTRY" ] || { bad "$1: the linear entry is $(jq -c '.mcpServers.linear' "$f"), want $LINEAR_ENTRY"; fails=$((fails+1)); }
  has_arg "$STUB_DIR/call-1.argv" --strict-mcp-config || { bad "$1: the build session lost --strict-mcp-config"; fails=$((fails+1)); }
  [ ! -e "$STUB_DIR/call-$PLAYTEST_STAGE_NUMBER.mcp" ] || { bad "$1: the playtest session got --mcp-config"; fails=$((fails+1)); }
}
s_tracker_mcp() {
  new_scene mcp-project
  mcp_key linear
  jq -n --argjson l "$LINEAR_ENTRY" --argjson o "$OTHER_ENTRY" '{mcpServers: {linear: $l, other: $o}}' >"$repo/.mcp.json"
  drive "$LIMIT_LONG" "$ITEM"; check "mcp-project: exit 0" 0 "$rc"
  mcp_one "mcp-project"
  lacks_text "mcp-project: no line about a missing tracker" "no tracker" "$S/out"
  # from the profile's MCP config when the project's .mcp.json lacks it
  new_scene mcp-profile
  mcp_key linear
  mkdir -p "$S/profile"; export CLAUDE_CONFIG_DIR="$S/profile"
  jq -n --argjson l "$LINEAR_ENTRY" --argjson o "$OTHER_ENTRY" '{mcpServers: {other: $o, linear: $l}}' >"$S/profile/.claude.json"
  drive "$LIMIT_LONG" "$ITEM"; check "mcp-profile: exit 0" 0 "$rc"
  mcp_one "mcp-profile"
  unset CLAUDE_CONFIG_DIR
  # no key and a tracker of plain commands: no --mcp-config on any session, and nothing to say about it
  new_scene mcp-none
  jq -n --argjson l "$LINEAR_ENTRY" '{mcpServers: {linear: $l}}' >"$repo/.mcp.json"
  drive "$LIMIT_LONG" "$ITEM"; check "mcp-none: exit 0" 0 "$rc"
  local f; for f in "$STUB_DIR"/call-*.argv; do has_arg "$f" --mcp-config && { bad "mcp-none: $(basename "$f") got --mcp-config"; fails=$((fails+1)); }; done
  lacks_text "mcp-none: a command tracker needs no server" "no tracker" "$S/out"
  # a name found nowhere, with a tracker of plain commands: the build runs, and a line names the server
  new_scene mcp-missing
  mcp_key nowhere
  drive "$LIMIT_LONG" "$ITEM"; check "mcp-missing: exit 0" 0 "$rc"
  [ ! -e "$STUB_DIR/call-1.mcp" ] || { bad "mcp-missing: the build session got --mcp-config"; fails=$((fails+1)); }
  grep 'no tracker' "$S/out" | grep -qF nowhere || { bad "mcp-missing: the line does not name the server: $(tr '\n' '|' <"$S/out")"; fails=$((fails+1)); }
  grep -qE '^\| `tracker.mcp_server` \|' "$src/kit/docs/project-adapter.md" || { bad "project-adapter.md: no row for tracker.mcp_server"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (xii) the session cap ends with a stop, not a hang
# =============================================================================================================================
s_max_stages() {
  new_scene maxstages
  export AGENT_KIT_LOOP_MAX_STAGES="$MAX_STAGES_SCENE" AGENT_KIT_LOOP_MAX_RESOLVES="$MAX_RESOLVES_SCENE"
  script playtest.default notready; script critic.default env
  drive "$LIMIT_MEDIUM" "$ITEM"; check "max stages: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  [ "$(( $(count_kind build) + $(count_kind playtest) ))" = "$MAX_STAGES_SCENE" ] || { bad "max stages: $(( $(count_kind build) + $(count_kind playtest) )) stage sessions ran, want $MAX_STAGES_SCENE (sessions: $(kinds))"; fails=$((fails+1)); }
  [ "$(state1)" = "State: stopped (owner)" ] || { bad "max stages: loop-status.md starts with '$(state1)'"; fails=$((fails+1)); }
  grep -q '^Question: .' "$H/loop-status.md" || { bad "max stages: no question in loop-status.md"; fails=$((fails+1)); }
  [ "$(nlines "$NOTES")" = 1 ] || { bad "max stages: $(nlines "$NOTES") notifications, want 1"; fails=$((fails+1)); }
  [ "$(count_in autoloop-stopped "$EV")" = 1 ] || { bad "max stages: autoloop-stopped announced $(count_in autoloop-stopped "$EV") times, want 1"; fails=$((fails+1)); }
  [ -d "$wt" ] || { bad "max stages: the worktree was removed on a stop"; fails=$((fails+1)); }
  # the default cap is twelve: a stage that never succeeds ends in a stop, with a resolve cap high enough not to be the reason
  new_scene maxdefault
  export AGENT_KIT_LOOP_MAX_RESOLVES=100
  script build.default fail; script critic.default env
  drive "$LIMIT_RESOLVE_CAP" "$ITEM"; check "max stages default: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"
  [ "$(count_kind build)" = "$WANT_BUILDS_DEFAULT" ] || { bad "max stages default: the build ran $(count_kind build) times, want $WANT_BUILDS_DEFAULT"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (ix) the stage's own handoff is missing after a clean exit; the playtest says not ready
# =============================================================================================================================
s_stage_ends_owner() {
  new_scene end-build
  script build.1 nohandoff; script critic.default owner
  drive "$LIMIT_MEDIUM" "$ITEM"; check "build without a handoff, critic says owner: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"; kinds_are "build without a handoff" "build critic"
  [ ! -e "$H/playtest-handoff.md" ] || { bad "build without a handoff: the handoff exists"; fails=$((fails+1)); }
  new_scene end-playtest
  script playtest.1 notready; script critic.default owner
  drive "$LIMIT_MEDIUM" "$ITEM"; check "playtest not ready, critic says owner: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"; kinds_are "playtest not ready" "build playtest critic"
  [ "$(state1)" = "State: stopped (owner)" ] || { bad "playtest not ready: state '$(state1)'"; fails=$((fails+1)); }
  new_scene end-nofile
  script playtest.1 nofile; script critic.default owner
  drive "$LIMIT_MEDIUM" "$ITEM"; check "playtest without playtest.md, critic says owner: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"; kinds_are "playtest without playtest.md" "build playtest critic"
  new_scene end-error
  script build.1 iserror; script critic.default owner
  drive "$LIMIT_MEDIUM" "$ITEM"; check "a session that reports is_error, critic says owner: exit $EXIT_OWNER_STOP" "$EXIT_OWNER_STOP" "$rc"; kinds_are "is_error" "build critic"
  # the stream has a system line after the error result; the stop reason still carries the result text
  grep -qF 'the session reported an error: stub build 1' "$STUB_DIR/call-2.prompt" || { bad "is_error: the stop reason lacks the result text: $(head -c "$SNIPPET_MEDIUM" "$STUB_DIR/call-2.prompt")"; fails=$((fails+1)); }
}

# =============================================================================================================================
# (x) a rerun after an owner stop: autoloop-resumed first, then on from the files on disk
# =============================================================================================================================
s_resume() {
  new_scene resume
  script playtest.1 fail; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM"; check "resume: the first run stops for the owner" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "resume: first run" "build playtest critic"
  [ -d "$wt" ] || { bad "resume: the worktree was removed on the owner stop"; fails=$((fails+1)); }
  [ -f "$H/playtest-handoff.md" ] || { bad "resume: the build's handoff is gone"; fails=$((fails+1)); }
  mkdir -p "$repo/sub"
  DIR="$repo/sub" drive "$LIMIT_LONG" "$ITEM"; check "resume: the rerun, from a subfolder of the project" 0 "$rc"
  kinds_are "resume: the build is not run again" "build playtest critic playtest"
  [ "$(count_kind build)" = 1 ] || { bad "resume: the build ran $(count_kind build) times, want 1"; fails=$((fails+1)); }
  has_line "resume: ends ready" "loop: #7 ready for merge" "$S/out"
  [ "$(state1)" = "State: ready" ] || { bad "resume: state '$(state1)'"; fails=$((fails+1)); }
  # autoloop-resumed is announced before the first session of the rerun; autoloop-stopped once
  [ "$(count_in "moment autoloop-resumed $ITEM" "$EV")" = 1 ] || { bad "resume: autoloop-resumed announced $(count_in "moment autoloop-resumed $ITEM" "$EV") times, want 1"; fails=$((fails+1)); }
  [ "$(count_in "moment autoloop-stopped $ITEM" "$EV")" = 1 ] || { bad "resume: autoloop-stopped announced $(count_in "moment autoloop-stopped $ITEM" "$EV") times, want 1"; fails=$((fails+1)); }
  local order; order="$(tr '\n' '|' <"$EV")"
  case "$order" in
    "session build|session playtest|session critic|moment autoloop-stopped 7|notify #7: Which colour should the button be?|moment autoloop-resumed 7|session playtest|notify $ready_text|"|\
    "session build|session playtest|session critic|notify #7: Which colour should the button be?|moment autoloop-stopped 7|moment autoloop-resumed 7|session playtest|notify $ready_text|") ;;
    *) bad "resume: events were '$order'"; fails=$((fails+1)) ;;
  esac
  [ "$(cat "$STUB_DIR/call-4.cwd")" = "$wt" ] || { bad "resume: the rerun's session ran in '$(cat "$STUB_DIR/call-4.cwd")', want the same worktree $wt"; fails=$((fails+1)); }
  [ -f "$H/loop/stage-1.json" ] && [ -f "$H/loop/stage-2.json" ] && [ -f "$H/loop/stage-3.json" ] || { bad "resume: stage files are numbered across runs (want stage-1, stage-2 and stage-3)"; fails=$((fails+1)); }
  [ ! -e "$H/loop/stage-4.json" ] || { bad "resume: a fourth stage file"; fails=$((fails+1)); }
  [ "$(nlines "$NOTES")" = "$WANT_NOTIFICATIONS" ] || { bad "resume: $(nlines "$NOTES") notifications, want $WANT_NOTIFICATIONS (the question, then ready)"; fails=$((fails+1)); }
  [ ! -e "$wt" ] || { bad "resume: the worktree is still there after the ready end"; fails=$((fails+1)); }
  denied_everywhere "resume"
  # a third run of a ready item starts no session
  local before; before="$(kinds)"
  drive "$LIMIT_MEDIUM" "$ITEM"; check "resume: a rerun of a ready item" 0 "$rc"
  [ "$(kinds)" = "$before" ] || { bad "resume: a rerun of a ready item started a session: $(kinds)"; fails=$((fails+1)); }
  has_line "resume: a rerun of a ready item says ready" "loop: #7 ready for merge" "$S/out"
  [ "$(count_in 'moment autoloop-resumed' "$EV")" = 1 ] || { bad "resume: a rerun of a ready item announced autoloop-resumed"; fails=$((fails+1)); }
}

# =============================================================================================================================
# the picker reads the disk: a current playtest.md ends it, a stale one does not, a handoff on disk skips the build
# =============================================================================================================================
s_disk() {
  new_scene disk-ready
  write_handoff
  printf '# Playtest\n\nAll good.\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: a current ready playtest.md" 0 "$rc"
  kinds_are "disk: no session for a ready item" ""
  has_line "disk: ready" "loop: #7 ready for merge" "$S/out"; [ "$(state1)" = "State: ready" ] || { bad "disk: state '$(state1)'"; fails=$((fails+1)); }
  has_line "disk: one notification" "$ready_text" "$NOTES"; [ "$(nlines "$NOTES")" = 1 ] || { bad "disk: $(nlines "$NOTES") notifications, want 1"; fails=$((fails+1)); }
  new_scene disk-accepted
  write_handoff
  printf '# Playtest\n\nOne finding is open.\n\nHead: %s\nVerdict: ready (autoloop accepted: one open finding, listed above)\n' "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: a ready (autoloop accepted: ...) playtest.md" 0 "$rc"; kinds_are "disk: accepted" ""
  new_scene disk-owner
  write_handoff
  printf '# Playtest\n\nThe owner took it.\n\nHead: %s\nVerdict: ready (owner accepted: seen elsewhere)\n' "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: a ready (owner accepted: ...) playtest.md" 0 "$rc"; kinds_are "disk: owner accepted" ""
  new_scene disk-stale
  write_handoff
  printf '# Playtest\n\nOld run.\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse main)" >"$H/playtest.md"
  script playtest.1 ok
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: a stale ready playtest.md (Head is not the branch tip)" 0 "$rc"
  kinds_are "disk: a stale playtest.md means a playtest session, no build" "playtest"
  grep -q "Head: $(g rev-parse feature/7-x)" "$H/playtest.md" || { bad "disk: playtest.md was not rewritten by the playtest"; fails=$((fails+1)); }
  new_scene disk-handoff
  write_handoff
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: only a handoff on disk" 0 "$rc"; kinds_are "disk: a handoff on disk skips the build" "playtest"
  new_scene disk-notready
  write_handoff
  printf '# Playtest\n\nLine %s failed.\n\nHead: %s\nVerdict: not ready\n' "$FAILED_LINE" "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  touch -t "$OLD_TIMESTAMP" "$H/playtest.md"   # the handoff was rewritten after the failed playtest
  script playtest.1 ok
  drive "$LIMIT_MEDIUM" "$ITEM"; check "disk: an old not ready playtest.md, a handoff" 0 "$rc"; kinds_are "disk: not ready on disk means a new playtest" "playtest"
  new_scene disk-accepted-run
  script playtest.1 accepted
  drive "$LIMIT_MEDIUM" "$ITEM"; check "an item that ends with ready (autoloop accepted: ...) from the playtest" 0 "$rc"; kinds_are "accepted from the stage" "build playtest"
  has_line "accepted from the stage: ready" "loop: #7 ready for merge" "$S/out"
}

# =============================================================================================================================
# a not ready playtest sends the loop back to the build until the handoff is rewritten (review finding)
# =============================================================================================================================
# notready_files HANDOFF-AGE PLAYTEST-AGE: both files on disk; "old" is a stamp in 2020, "new" is now
notready_files() {
  write_handoff
  printf '# Playtest\n\nLine %s failed.\n\nHead: %s\nVerdict: not ready\n' "$FAILED_LINE" "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  [ "$1" != old ] || touch -t "$OLD_TIMESTAMP" "$H/playtest-handoff.md"
  [ "$2" != old ] || touch -t "$OLD_TIMESTAMP" "$H/playtest.md"
}
s_notready_dry() {
  new_scene nr-dry-a
  notready_files old new
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "not ready, handoff older than playtest.md: dry run" 0 "$rc"
  has_line "not ready, handoff not rewritten: the build is next" "would run: build $ITEM" "$S/out"
  [ "$(grep '^would run: ' "$S/out" | tr '\n' '|')" = "would run: build $ITEM|would run: playtest $ITEM|" ] || { bad "not ready, handoff not rewritten: want the build, then the playtest it leads to, got: $(tr '\n' '|' <"$S/out")"; fails=$((fails+1)); }
  nothing_started "not ready, handoff not rewritten: dry run"
  # the last Verdict line decides: an earlier ready line in the text does not
  printf '# Playtest\n\nVerdict: ready\n\nThen line %s failed.\n\nHead: %s\nVerdict: not ready\n' "$FAILED_LINE" "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; has_line "an earlier ready line does not count; the last Verdict line decides" "would run: build $ITEM" "$S/out"
  new_scene nr-dry-b
  notready_files new old
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "not ready, handoff newer than playtest.md: dry run" 0 "$rc"
  has_line "not ready, handoff rewritten since: the playtest is next" "would run: playtest $ITEM" "$S/out"
  lacks_text "not ready, handoff rewritten since: no build" "would run: build $ITEM" "$S/out"
  [ "$(grep '^would run: ' "$S/out" | tr '\n' '|')" = "would run: playtest $ITEM|" ] || { bad "not ready, handoff rewritten since: want only the playtest, got: $(tr '\n' '|' <"$S/out")"; fails=$((fails+1)); }
  nothing_started "not ready, handoff rewritten since: dry run"
  # a playtest.md that is not a not ready verdict (here: a ready for an old Head) keeps a handoff on disk at the playtest
  new_scene nr-dry-c
  write_handoff
  printf '# Playtest\n\nOld run.\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse main)" >"$H/playtest.md"
  touch -t "$OLD_TIMESTAMP" "$H/playtest-handoff.md"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; has_line "a stale ready playtest.md is no reason to build" "would run: playtest $ITEM" "$S/out"
}
# a full run: the playtest says not ready, the critic resolves, the next session is the build (which rewrites the handoff), then
# the playtest passes. (The build stub waits until its handoff is newer than playtest.md by whole seconds.)
s_notready_rebuild() {
  new_scene nr-run
  script playtest.1 notready; script critic.default env
  drive "$LIMIT_RESOLVE_CAP" "$ITEM"; check "not ready run: exit 0" 0 "$rc"
  kinds_are "not ready run: after a not ready playtest the next stage is the build" "build playtest critic resolver build playtest"
  [ "$(flagval "$STUB_DIR/call-5.argv" -p)" = "/build $ITEM" ] || { bad "not ready run: the session after the resolver is '$(flagval "$STUB_DIR/call-5.argv" -p)', want '/build $ITEM'"; fails=$((fails+1)); }
  [ "$(flagval "$STUB_DIR/call-6.argv" -p)" = "/playtest $ITEM" ] || { bad "not ready run: the last session is '$(flagval "$STUB_DIR/call-6.argv" -p)', want '/playtest $ITEM'"; fails=$((fails+1)); }
  [ "$(state1)" = "State: ready" ] || { bad "not ready run: state '$(state1)', want 'State: ready'"; fails=$((fails+1)); }
  has_line "not ready run: ends ready" "loop: #7 ready for merge" "$S/out"
}

# =============================================================================================================================
# no session the driver starts gets the owner's merge word (review finding): the land stays blocked in a headless session
# =============================================================================================================================
mergeword_case() {   # mergeword_case NAME VALUE
  local name="$1" f c=0
  new_scene "$name"
  export AGENT_KIT_MERGE_WORD="$2" AGENT_KIT_PUSH_GUARD=off
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "$name: exit 0 after one resolve" 0 "$rc"
  kinds_are "$name" "build critic resolver build playtest"
  for f in "$STUB_DIR"/call-*.mergeword; do
    [ -f "$f" ] || continue
    c=$((c + 1))
    [ "$(cat "$f")" = unset ] || { bad "$name: $(basename "${f%.mergeword}") (a $(sed -n "$(basename "${f%.mergeword}" | sed 's/call-//')p" "$STUB_DIR/kinds") session) saw AGENT_KIT_MERGE_WORD='$(cat "$f")', want it unset"; fails=$((fails+1)); }
  done
  [ "$c" = "$WANT_MERGE_WORD_SESSIONS" ] || { bad "$name: $c sessions logged their merge word, want $WANT_MERGE_WORD_SESSIONS"; fails=$((fails+1)); }
  # nor the push-guard off switch: a push to a long-lived branch stays refused in every session the driver starts
  for f in "$STUB_DIR"/call-*.pushguard; do
    [ -f "$f" ] || continue
    [ "$(cat "$f")" = unset ] || { bad "$name: $(basename "${f%.pushguard}") saw AGENT_KIT_PUSH_GUARD='$(cat "$f")', want it unset"; fails=$((fails+1)); }
  done
  unset AGENT_KIT_PUSH_GUARD
}
# =============================================================================================================================
# a child never sees the T3 Code thread id of the session that started the loop: it would hand over to a thread by itself
# =============================================================================================================================
s_t3thread() {
  local f c=0 name=t3thread
  new_scene "$name"
  export T3CODE_THREAD_ID=t3-thread-of-the-driver
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "$name: exit 0 after one resolve" 0 "$rc"
  kinds_are "$name" "build critic resolver build playtest"
  for f in "$STUB_DIR"/call-*.t3thread; do
    [ -f "$f" ] || continue
    c=$((c + 1))
    [ "$(cat "$f")" = unset ] || { bad "$name: $(basename "${f%.t3thread}") saw T3CODE_THREAD_ID='$(cat "$f")', want it unset"; fails=$((fails+1)); }
  done
  [ "$c" = "$WANT_MERGE_WORD_SESSIONS" ] || { bad "$name: $c sessions logged their thread id, want $WANT_MERGE_WORD_SESSIONS"; fails=$((fails+1)); }
  denied_everywhere "$name"   # every session still ran with AGENT_KIT_LOOP=1
}

s_mergeword_off() { mergeword_case mergeword-off off; }
s_mergeword_set() { mergeword_case mergeword-set 'go ahead'; }

# =============================================================================================================================
# the driver itself fails: no worktree can be made
# =============================================================================================================================
s_failed() {
  new_scene failed
  : >"$S/repo.worktrees"   # a file where the folder of worktrees must go
  drive "$LIMIT_MEDIUM" "$ITEM"; check "failed: no worktree could be made" 1 "$rc"
  [ ! -e "$STUB_DIR/calls" ] || { bad "failed: a session was started"; fails=$((fails+1)); }
  [ "$(state1)" = "State: failed" ] || { bad "failed: loop-status.md starts with '$(state1)', want 'State: failed'"; fails=$((fails+1)); }
  [ -n "$out" ] || { bad "failed: no message"; fails=$((fails+1)); }
  case "$out" in *"loop: "*) ;; *) bad "failed: the message does not start with 'loop: ': $out"; fails=$((fails+1)) ;; esac
}

# =============================================================================================================================
# a lock per item: a second driver for the item stops at once; a dead driver's lock is taken over; the lock goes with the driver
# =============================================================================================================================
s_lock_held() {
  new_scene lock-held
  script build.1 sleep; script critic.default owner
  drive_bg "$ITEM"
  wait_file "$STUB_DIR/sleeper.pid" "$WAIT_START_SECONDS" || { bad "lock held: the first driver never started its stage"; fails=$((fails+1)); }
  local first="$bgpid"
  holds_pid "$first" || { bad "lock held: no file under the handoff folder holds the running driver's pid $first (the lock)"; fails=$((fails+1)); }
  local i ev_before; ev_before="$(cat "$EV")"
  for i in 1 "$LOCK_ATTEMPTS"; do   # twice: a refused driver must not take the lock away from the running one
    drive "$LIMIT_SHORT" "$ITEM"
    check "lock held, attempt $i: exit 2" "$EXIT_USAGE" "$rc"
    [ "$out" = "loop: #7 is already running (pid $first)" ] || { bad "lock held, attempt $i: the output is '$out', want 'loop: #7 is already running (pid $first)'"; fails=$((fails+1)); }
    kinds_are "lock held, attempt $i: the second driver starts nothing" "build"
    [ "$(state1)" = "State: running" ] || { bad "lock held, attempt $i: state '$(state1)', want the first driver's 'State: running'"; fails=$((fails+1)); }
  done
  [ "$(cat "$EV")" = "$ev_before" ] || { bad "lock held: the refused drivers added events (a session, an announcement or a notification): $(tr '\n' '|' <"$EV")"; fails=$((fails+1)); }
  # the first driver goes on: its stage is stopped by PID, the critic sends it to the owner (exit 5), and the lock is gone
  reap "$(cat "$STUB_DIR/sleeper.pid" 2>/dev/null)"
  wait_driver "$WAIT_DRIVER_SECONDS"
  check "lock held: the first driver ends with an owner stop" "$EXIT_OWNER_STOP" "$bgrc"
  holds_pid "$first" && { bad "lock held: a file under the handoff folder still holds the finished driver's pid after a stop"; fails=$((fails+1)); }
  drive "$LIMIT_LONG" "$ITEM"
  check "lock held: a driver started after the first one stopped runs" 0 "$rc"
  lacks_text "lock held: not refused after the stop" "already running" "$S/out"
  kinds_are "lock held: the rerun builds and plays" "build critic build playtest"
  holds_pid "$drvpid" && { bad "lock held: a file under the handoff folder still holds the pid of a driver that ended ready"; fails=$((fails+1)); }
}
# a driver killed with KILL cannot clean up: its lock is stale (its pid is dead) and the next driver takes it over
s_lock_stale() {
  new_scene lock-stale
  script build.1 sleep
  drive_bg "$ITEM"
  wait_file "$STUB_DIR/sleeper.pid" "$WAIT_START_SECONDS" || { bad "lock stale: the first driver never started its stage"; fails=$((fails+1)); }
  kill -KILL "$bgpid" 2>/dev/null; wait "$bgpid" 2>/dev/null
  reap "$(cat "$STUB_DIR/sleeper.pid" 2>/dev/null)"
  sleep "$KILL_GRACE_SECONDS"
  drive "$LIMIT_LONG" "$ITEM"
  check "lock stale: the driver takes the dead driver's lock and runs" 0 "$rc"
  lacks_text "lock stale: not refused" "already running" "$S/out"
  kinds_are "lock stale" "build build playtest"
  has_line "lock stale: ends ready" "loop: #7 ready for merge" "$S/out"
}
# after a normal end the lock is gone: a second run of the same item (made runnable again) is not refused, and holds no pid
s_lock_end() {
  new_scene lock-end
  drive "$LIMIT_LONG" "$ITEM"; check "lock end: first run" 0 "$rc"
  holds_pid "$drvpid" && { bad "lock end: a file under the handoff folder still holds the pid of a driver that ended ready"; fails=$((fails+1)); }
  rm -f "$H/playtest.md" "$H/playtest-handoff.md"
  drive "$LIMIT_LONG" "$ITEM"; check "lock end: the second run" 0 "$rc"
  kinds_are "lock end: the second run did its own work" "build playtest build playtest"
  # a refusal leaves no lock behind: the item runs again once it is allowed
  printf 'Title: A thing\nSize: S (owner)\nAutoloop: off (owner, /planning, 2026-12-13)\n' >"$H/item.md"
  drive "$LIMIT_SHORT" "$ITEM"; check "lock end: refused, autoloop off" "$EXIT_USAGE" "$rc"
  printf 'Title: A thing\nSize: S (owner)\nAutoloop: on (owner, /planning, 2026-12-13)\n' >"$H/item.md"
  rm -f "$H/playtest.md" "$H/playtest-handoff.md"
  drive "$LIMIT_LONG" "$ITEM"; check "lock end: after a refusal the item runs" 0 "$rc"
  lacks_text "lock end: not refused for a lock" "already running" "$S/out"
}

# =============================================================================================================================
# --dry-run lists every session it would start: a build is followed by its playtest (the cases with a plan of one session are in s_dry)
# =============================================================================================================================
s_dry_ready() {
  new_scene dry-ready
  write_handoff
  printf '# Playtest\n\nOk.\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse feature/7-x)" >"$H/playtest.md"
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "dry run, ready" 0 "$rc"
  has_line "dry run, ready" "loop: #7 is already ready for merge; nothing would run" "$S/out"
  lacks_text "dry run, ready: no session planned" "would run:" "$S/out"
}

# =============================================================================================================================
# after a timeout or a stall the driver stops the processes the stage recorded with `started`
# =============================================================================================================================
started_case() {   # started_case NAME WORD STAGE CRITIC-ACTION
  local name="$1" word="$2" st="$3" crit="$4" pid t0 t1 want wantrc
  new_scene "$name"
  case "$word" in
    timeout) export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT" ;;
    stalled) export AGENT_KIT_LOOP_STALL="$SHORT_STALL" ;;
  esac
  script "$st.1" srvsleep; script critic.default "$crit"
  if [ "$crit" = env ]; then wantrc=0; else wantrc="$EXIT_OWNER_STOP"; fi
  t0="$(date +%s)"
  drive "$LIMIT_LONG" "$ITEM"; t1="$(date +%s)"
  check "$name: exit" "$wantrc" "$rc"
  [ "$((t1 - t0))" -lt "$SLEEP_STAGE" ] || { bad "$name: took $((t1 - t0))s; the stage was not stopped at its limit"; fails=$((fails+1)); }
  pid="$(cat "$STUB_DIR/recorded.pid" 2>/dev/null)"
  [ -n "$pid" ] || { bad "$name: the stage never recorded its server"; fails=$((fails+1)); return; }
  case "$(ps -p "$pid" -o command= 2>/dev/null)" in
    *"sleep $SLEEP_RECORDED"*) bad "$name: the process $pid the stage recorded with started still runs after the driver ended"; fails=$((fails+1)); reap "$pid" ;;
  esac
  # the driver's output or the files it leaves under the handoff folder show that started stopped it
  if ! grep -qF "stopped $pid" "$S/out" 2>/dev/null && ! grep -rqF "stopped $pid" "$H" 2>/dev/null; then
    bad "$name: neither the driver's output nor a log under the handoff folder says 'stopped $pid': $(head -c "$SNIPPET_MEDIUM" "$S/out" | tr '\n' '|')"; fails=$((fails+1))
  fi
  # the rows of the item are gone: nothing is left for a later `started stop`
  [ -z "$("$STARTED_BIN" list --item "$ITEM" 2>/dev/null | cut -f1 | grep -x "$pid")" ] || { bad "$name: started still lists $pid for item $ITEM"; fails=$((fails+1)); }
}
s_started_timeout() { started_case started-timeout timeout build env; }
s_started_stalled() { started_case started-stalled stalled build env; }
s_started_owner() { started_case started-owner timeout build owner; }

# =============================================================================================================================
# a rerun refreshes the loop's worktree to the dev branch tip, when it is clean and its HEAD is in the dev branch
# =============================================================================================================================
refresh_case() {   # refresh_case NAME clean|dirty|diverged
  local name="$1" how="$2" t0 t1 last want
  new_scene "$name"
  script playtest.1 fail; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM"; check "$name: the first run stops for the owner" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "$name: first run" "build playtest critic"
  [ -d "$wt" ] || { bad "$name: the worktree was removed on the owner stop"; fails=$((fails+1)); return; }
  t0="$(g rev-parse main)"
  [ "$(cat "$STUB_DIR/call-1.head")" = "$t0" ] || { bad "$name: the first session started at '$(cat "$STUB_DIR/call-1.head")', want $t0"; fails=$((fails+1)); }
  want="$t0"
  case "$how" in
    dirty) echo dirty >>"$wt/f" ;;
    diverged) git -C "$wt" commit -q --allow-empty -m "side work in the loop worktree"; want="$(git -C "$wt" rev-parse HEAD)" ;;
  esac
  echo two >"$repo/g2"; g add g2; g commit -q -m "the dev branch moves"
  t1="$(g rev-parse main)"
  [ "$t1" != "$t0" ] || { bad "$name: the scene did not move the dev branch"; fails=$((fails+1)); }
  [ "$how" != clean ] || want="$t1"
  drive "$LIMIT_LONG" "$ITEM"; check "$name: the rerun" 0 "$rc"
  kinds_are "$name: second run" "build playtest critic playtest"
  last="$(cat "$STUB_DIR/calls")"
  [ "$(cat "$STUB_DIR/call-$last.head")" = "$want" ] || { bad "$name: the rerun's session started at '$(cat "$STUB_DIR/call-$last.head")', want $want"; fails=$((fails+1)); }
  [ "$(cat "$STUB_DIR/call-$last.symref")" = 1 ] || { bad "$name: the rerun's session ran on a branch; the worktree must stay detached"; fails=$((fails+1)); }
  [ "$(cat "$STUB_DIR/call-$last.cwd")" = "$wt" ] || { bad "$name: the rerun's session ran in '$(cat "$STUB_DIR/call-$last.cwd")', want $wt"; fails=$((fails+1)); }
  [ "$(g rev-parse main)" = "$t1" ] || { bad "$name: the dev branch moved"; fails=$((fails+1)); }
}
# =============================================================================================================================
# a tracker reached through agent: lines needs its MCP server: without it nothing starts
# =============================================================================================================================
adapter_set() { jq "$1" "$repo/agent-kit.json" >"$repo/agent-kit.json.tmp" && mv "$repo/agent-kit.json.tmp" "$repo/agent-kit.json"; }
mcp_refused() {   # mcp_refused LABEL TEXT ARGS...: exit 2 with TEXT, no session, no state written; the dry run says the same
  local l="$1" t="$2" mode; shift; shift
  for mode in "" --dry-run; do
    # shellcheck disable=SC2086 # no argument when empty
    drive "$LIMIT_SHORT" "$ITEM" "$@" $mode; check "$l $mode: refused" "$EXIT_USAGE" "$rc"
    contains "$l $mode: the reason" "$t" "$out"; contains "$l $mode: the way out" "none" "$out"
    [ -z "$(kinds)" ] || { bad "$l $mode: a session ran: $(kinds)"; fails=$((fails+1)); }
    [ ! -e "$H/loop-status.md" ] || { bad "$l $mode: loop-status.md was written"; fails=$((fails+1)); }
  done
}
s_mcp_agent_refused() {
  new_scene mcp-agent-unset
  adapter_set '.tracker.show = "agent: read <N>" | .tracker.moments["build-started"] = "agent: move <N>" | .tracker.moments.landed = "agent: move <N>"'
  mcp_refused "agent: lines, no server" "tracker.mcp_server is not set"
  contains "agent: lines, no server: the keys /build needs" "(show, moments.build-started)" "$out"
  mcp_key nowhere
  mcp_refused "agent: lines, unknown server" "'nowhere'"
  mcp_key linear; jq -n --argjson l "$LINEAR_ENTRY" '{mcpServers: {linear: $l}}' >"$repo/.mcp.json"
  printf '#!/bin/sh\nexit 1\n' >"$S/codex"; chmod +x "$S/codex"
  AGENT_KIT_LOOP_CODEX="$S/codex" mcp_refused "agent: lines, codex" "Codex session has no MCP server" --provider codex
}
s_mcp_agent_starts() {
  new_scene mcp-agent-found
  adapter_set '.tracker.show = "agent: read <N>"'; mcp_key linear
  jq -n --argjson l "$LINEAR_ENTRY" '{mcpServers: {linear: $l}}' >"$repo/.mcp.json"
  drive "$LIMIT_LONG" "$ITEM"; check "agent: lines with their server: exit 0" 0 "$rc"; mcp_one "mcp-agent-found"
  new_scene mcp-agent-none
  adapter_set '.tracker.show = "agent: run a command line tool for <N>"'; mcp_key none
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "mcp_server none: starts" 0 "$rc"
  # moments that run only on the owner's yes, and moments of other stages, need no server
  new_scene mcp-agent-ask
  adapter_set '.tracker.writes = "ask" | .tracker.moments["build-started"] = "agent: move <N>"'
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "agent: moments in mode ask: starts" 0 "$rc"
  adapter_set '.tracker.writes = "auto" | .tracker.moments["build-started"] = null | .tracker.moments.released = "agent: move <N>"'
  drive "$LIMIT_SHORT" "$ITEM" --dry-run; check "an agent: moment of /release: starts" 0 "$rc"
}
s_mcp_agent_each() {   # every line /build carries out asks for the server, alone: show, size and the moments of the build
  local k set
  for k in show size moments.build-started moments.build-finished moments.sent-back; do
    new_scene "mcp-each-$k"
    case "$k" in moments.*) set=".tracker.${k%%.*}[\"${k#*.}\"]" ;; *) set=".tracker.$k" ;; esac
    adapter_set "$set = \"agent: do it for <N>\""
    mcp_refused "agent: line $k" "($k)"
  done
  # the Codex driver starts a project whose agent: lines say none, and one with no agent: line at all
  new_scene mcp-codex-none
  adapter_set '.tracker.show = "agent: read <N>" | .tracker.mcp_server = "none"'
  printf '#!/bin/sh\nexit 1\n' >"$S/codex"; chmod +x "$S/codex"
  AGENT_KIT_LOOP_CODEX="$S/codex" drive "$LIMIT_SHORT" "$ITEM" --provider codex --dry-run; check "codex, mcp_server none: starts" 0 "$rc"
  new_scene mcp-codex-plain
  printf '#!/bin/sh\nexit 1\n' >"$S/codex"; chmod +x "$S/codex"
  AGENT_KIT_LOOP_CODEX="$S/codex" drive "$LIMIT_SHORT" "$ITEM" --provider codex --dry-run; check "codex, a tracker of commands: starts" 0 "$rc"
}

# =============================================================================================================================
# claude -p waits for its background subagents: every session gets the limit turned off, whatever the caller's value
# =============================================================================================================================
s_bg_wait() {
  new_scene bg-wait
  export CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=600000
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "bg-wait: exit 0" 0 "$rc"
  kinds_are "bg-wait" "build critic resolver build playtest"
  local f; for f in "$STUB_DIR"/call-*.bgwait; do [ "$(cat "$f")" = 0 ] || { bad "bg-wait: $(basename "$f") says $(cat "$f"), want 0"; fails=$((fails+1)); }; done
}

# =============================================================================================================================
# a build session that stops between slices, with its progress saved and new commits, is no stop
# =============================================================================================================================
s_saved_progress() {
  new_scene saved-progress
  script build.1 progress; script build.2 progress-slice
  drive "$LIMIT_LONG" "$ITEM"; check "saved-progress: exit 0" 0 "$rc"
  kinds_are "saved-progress" "build build build playtest"
  [ ! -e "$H/stop-1.md" ] || { bad "saved-progress: a stop file was written"; fails=$((fails+1)); }
  # during a fix: the old handoff and a not-ready playtest are still there
  new_scene saved-progress-fix
  write_handoff; sleep "$NEWER_SECONDS"; printf '# Playtest\n\nVerdict: not ready\n' >"$H/playtest.md"
  script build.1 progress
  drive "$LIMIT_LONG" "$ITEM"; check "saved-progress-fix: exit 0" 0 "$rc"
  kinds_are "saved-progress-fix" "build build playtest"
}
progress_stops() {   # progress_stops NAME ACTION: the critic is called, as for any build without a handoff
  new_scene "$1"; [ "$1" != progress-old ] || printf 'Integration branch: feature/7-x\n' >"$H/build-progress.md"
  touch -t "$OLD_TIMESTAMP" "$H"/build-progress.md 2>/dev/null
  script build.default "$2"; script critic.default owner
  drive "$LIMIT_LONG" "$ITEM"; check "$1: exit 5" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "$1" "build critic"
  grep -qF 'without writing playtest-handoff.md' "$STUB_DIR/call-$CALL_CRITIC.prompt" || { bad "$1: the critic is not told why"; fails=$((fails+1)); }
}
s_progress_idle() { progress_stops progress-idle progress-idle; }        # the file is rewritten, no commit is new
s_progress_old() { progress_stops progress-old commit-only; }            # new commits, but the file is from an earlier session
s_progress_none() { progress_stops progress-none commit-only; }          # new commits and no file
s_progress_cap() {   # it still ends: the limit of stage sessions counts these sessions
  new_scene progress-cap
  export AGENT_KIT_LOOP_MAX_STAGES="$MAX_STAGES_SCENE"
  script build.default progress
  drive "$LIMIT_LONG" "$ITEM"; check "progress-cap: exit 5" "$EXIT_OWNER_STOP" "$rc"
  kinds_are "progress-cap" "build build"
}

s_refresh_clean() { refresh_case refresh-clean clean; }
s_refresh_dirty() { refresh_case refresh-dirty dirty; }
s_refresh_diverged() { refresh_case refresh-diverged diverged; }

# =============================================================================================================================
# every stage session (and the resolver, which has the stage's flags) can load deferred tools: ToolSearch is in --tools
# =============================================================================================================================
s_toolsearch() {
  new_scene toolsearch
  script build.1 fail; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "toolsearch: exit 0" 0 "$rc"
  kinds_are "toolsearch" "build critic resolver build playtest"
  local k kd
  for k in 1 "$CALL_THIRD" "$CALL_FOURTH" "$CALL_FIFTH"; do
    kd="$(sed -n "${k}p" "$STUB_DIR/kinds")"
    grep -qw ToolSearch <<<"$(toolset "$STUB_DIR/call-$k.argv")" || { bad "toolsearch: the $kd session (call $k) has --tools '$(toolset "$STUB_DIR/call-$k.argv")', no ToolSearch"; fails=$((fails+1)); }
    grep -qw Bash <<<"$(toolset "$STUB_DIR/call-$k.argv")" || { bad "toolsearch: the $kd session (call $k) lost Bash from --tools"; fails=$((fails+1)); }
  done
}

# =============================================================================================================================
# the critic's prompt names the failed session's stderr file; after a timeout it says the stage output has no result line
# =============================================================================================================================
critic_prompt_case() {   # critic_prompt_case NAME STAGE ACTION STAGE-K [empty]
  local name="$1" st="$2" act="$3" k="$4" cn
  new_scene "$name"
  [ "$act" != sleep ] || export AGENT_KIT_LOOP_STAGE_TIMEOUT="$SHORT_STAGE_TIMEOUT"
  if [ "$st" = playtest ]; then k="$PLAYTEST_STAGE_NUMBER"; fi
  script "$st.1" "$act"; script critic.default env
  drive "$LIMIT_LONG" "$ITEM"; check "$name: exit 0" 0 "$rc"
  cn="$(sed -n '/^critic$/=' "$STUB_DIR/kinds" | head -n 1)"
  [ -n "$cn" ] || { bad "$name: no critic ran"; fails=$((fails+1)); return; }
  grep -qF "$H/loop/stage-$k.json.err" "$STUB_DIR/call-$cn.prompt" || { bad "$name: the critic's prompt does not name $H/loop/stage-$k.json.err: $(head -c "$SNIPPET_LONG" "$STUB_DIR/call-$cn.prompt")"; fails=$((fails+1)); }
  [ -e "$H/loop/stage-$k.json.err" ] || { bad "$name: the stderr file the prompt names does not exist"; fails=$((fails+1)); }
  if [ "${5:-}" = empty ]; then
    grep -qi 'no result line' "$STUB_DIR/call-$cn.prompt" || { bad "$name: the critic's prompt does not say the stage output has no result line after a timeout: $(head -c "$SNIPPET_LONG" "$STUB_DIR/call-$cn.prompt")"; fails=$((fails+1)); }
  fi
}
s_critic_err_timeout() { critic_prompt_case critic-err-timeout build sleep 1 empty; }
s_critic_err_crash() { critic_prompt_case critic-err-crash build fail 1; }

# --- run the scenes side by side (lib/cases.sh), always at most CASES_LIMIT at a time; a failure line starts with two spaces.
# More at once starve each other when the machine runs other suites too, and a scene then misses its time limits.
scenes="$(case_names s_)" || exit 1
for f in $scenes; do case_start "$tmp/res" "$f" "$f"; done
cases_finish "$tmp/res"

[ "$fails" = 0 ] && echo "loop: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
