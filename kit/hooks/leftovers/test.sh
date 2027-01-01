#!/usr/bin/env bash
# Tests for the leftovers hook: after a session landed or released something, a Stop sends it back while the folder of a
# released task or a temp file of the session is still there, in Claude Code, Codex, Grok and Antigravity. Run directly or through kit/bin/doctor.
# Exit code = number of failures.
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export AGENT_KIT_LEFTOVERS_TMP="$tmp/t" AGENT_KIT_SETTINGS="$tmp/settings.json" AGENT_KIT_HELD="$tmp/held"
unset AGENT_KIT_LEFTOVERS AGENT_KIT_LEFTOVERS_LOG AGENT_KIT_PROJECT
readonly SID=0a1b-session ID=ENG-42
readonly LONG_AFTER=4000000000 LONG_BEFORE=1000000000   # epoch seconds, after and before any file these tests make
readonly RELEASED='$K/stages/tracker-moment released ENG-42'
fails=0
fail() { echo "  $*"; fails=$((fails + 1)); }

repo="$tmp/other repo"; plain="$tmp/plain"; mkdir -p "$plain"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
printf 'private/\n' >"$repo/.gitignore"; echo '{}' >"$repo/agent-kit.json"
git -C "$repo" add -A; git -C "$repo" commit -q -m "feat: done ($ID)"
task="$repo/private/features/$ID-thing"
scratch="$AGENT_KIT_LEFTOVERS_TMP/claude-501/-p/$SID/scratchpad"; mkdir -p "$scratch"
transcript="$tmp/transcript.jsonl"

say() { jq -nc --arg c "$1" --arg d "$plain" --argjson side "${2:-false}" --argjson at "${3:-$LONG_BEFORE}" '{type: "assistant", timestamp: ($at | todate), isSidechain: $side, cwd: $d, message: {content: [{type: "tool_use", name: "Bash", input: {command: $c}}]}}' >>"$transcript"; }
run() {   # run [ACTIVE]: the hook's output
  local out rc
  out="$(jq -nc --arg s "$SID" --arg t "$transcript" --arg c "$plain" --argjson a "${1:-false}" \
    '{hook_event_name: "Stop", session_id: $s, transcript_path: $t, cwd: $c, stop_hook_active: $a}' >"$tmp/in"; bash "$hook" <"$tmp/in" 2>/dev/null)"; rc=$?
  [ "$rc" = 0 ] || fail "exit $rc"
  printf '%s' "$out"
}
quiet() { local o; o="$(run "${2:-false}")"; [ -z "$o" ] || fail "$1: want no output, got $o"; }
fresh() { rm -rf "$HOME/.local"; : >"$transcript"; }

mkdir -p "$task"; echo "Verdict: ready" >"$task/playtest.md"; echo x >"$scratch/a"
fresh; say "cd '$repo' && git status"; quiet "work in progress is left alone"
say "$RELEASED" true; quiet "a subagent's command is not the session's"
say 'git commit -m "docs: say when tracker-moment runs"'; quiet "the word alone is no release"

# The folder is in another repository than the one the session stands in, as after a release of two repositories.
say "$RELEASED"; out="$(run)"
[ "$(jq -r '.decision // ""' <<<"$out")" = block ] || fail "want a block, got '${out:-nothing}'"
for want in "$ID-thing" "handoff-archive --apply $ID" "scratch-clean" "$scratch"; do case "$out" in *"$want"*) ;; *) fail "the block does not name $want: $out" ;; esac; done

# Not cleaned on the second try: the owner sees it, and the turn ends.
out="$(run true)"
[ "$(jq -r '.decision // ""' <<<"$out")" = "" ] || fail "a second block would loop: $out"
case "$(jq -r '.systemMessage // ""' <<<"$out")" in *"$ID-thing"*) ;; *) fail "the owner is not told: $out" ;; esac
run >/dev/null; quiet "the same text is shown at most twice as a block"
say 'git push origin v1.2.3'; [ -n "$(run)" ] || fail "a new release does not count as new"

rm -rf "$task" "$scratch/a"; fresh; say "cd '$repo'"; say "$RELEASED"; quiet "nothing is left"
# A temp path the session named, made after it named it; one that was there before is not the session's.
mkdir -p "$AGENT_KIT_LEFTOVERS_TMP/mine"; say "mkdir -p $AGENT_KIT_LEFTOVERS_TMP/mine" false "$LONG_BEFORE"
case "$(run)" in *"$AGENT_KIT_LEFTOVERS_TMP/mine"*) ;; *) fail "a temp folder outside the scratchpad is not named" ;; esac
fresh; say "$RELEASED"; say "ls $AGENT_KIT_LEFTOVERS_TMP/mine" false "$LONG_AFTER"; quiet "a temp folder that was there before"
rm -rf "$AGENT_KIT_LEFTOVERS_TMP/mine"; fresh; say "cd '$repo'"; say "$RELEASED"
echo x >"$scratch/a"
AGENT_KIT_LEFTOVERS=off; export AGENT_KIT_LEFTOVERS; quiet "the switch"; unset AGENT_KIT_LEFTOVERS
[ -n "$(run)" ] || fail "a temp file alone blocks"
[ -z "$(printf 'not json' | bash "$hook" 2>/dev/null)" ] || fail "bad input is not silent"

# Codex, Grok and Antigravity: command-guard records what the session does, the Stop hook answers in the tool's own shape.
guard="$here/../command-guard/run.sh"
readonly SECRET=zebra-unique-marker NEXT_SID=9f9f-session
did() {   # did TOOL COMMAND [AGENT]: the tool is about to run COMMAND in the plain folder
  case "$1" in
    codex) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --arg c "$2" --arg a "${3:-}" '{session_id: $s, cwd: $d, tool_name: "Bash", tool_input: {command: $c}, agent_id: $a}' ;;
    grok) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --arg c "$2" --arg a "${3:-}" '{sessionId: $s, cwd: $d, toolName: "run_terminal_command", toolInput: {command: $c}, subagentId: $a}' ;;
    antigravity) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --arg c "$2" --arg a "${3:-}" '{conversationId: $s, cwd: $d, toolCall: {name: "run_command", args: {CommandLine: $c}}, subagentId: $a}' ;;
  esac >"$tmp/in"
  bash "$guard" "$1" <"$tmp/in" 2>/dev/null
}
ends() {   # ends TOOL [ACTIVE]: the hook's answer to the end of a turn
  case "$1" in
    codex) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --argjson a "${2:-false}" '{session_id: $s, cwd: $d, transcript_path: null, hook_event_name: "Stop", stop_hook_active: $a}' ;;
    grok) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --argjson a "${2:-false}" '{sessionId: $s, cwd: $d, hookEventName: "Stop", stopHookActive: $a}' ;;
    antigravity) jq -nc --arg s "$TOOL_SID" --arg d "$plain" --argjson a "${2:-false}" '{conversationId: $s, cwd: $d, continuationActive: $a, fullyIdle: true}' ;;
  esac >"$tmp/in"
  bash "$hook" "$1" <"$tmp/in" 2>/dev/null
}
for tool in codex grok antigravity; do
  fresh; TOOL_SID="$SID"; mkdir -p "$task"; echo "Verdict: ready" >"$task/playtest.md"
  word="block"; [ "$tool" != antigravity ] || word="continue"
  out="$(did "$tool" "cd '$repo' && echo $SECRET && mkdir -p $AGENT_KIT_LEFTOVERS_TMP/of-$tool")"
  [ -z "$out" ] || fail "$tool: recording must not answer: $out"
  mkdir -p "$AGENT_KIT_LEFTOVERS_TMP/of-$tool"
  [ -z "$(ends "$tool")" ] || fail "$tool: work in progress is interrupted"
  did "$tool" "$RELEASED" helper >/dev/null
  [ -z "$(ends "$tool")" ] || fail "$tool: a subagent's command counts"
  did "$tool" "$RELEASED" >/dev/null
  out="$(ends "$tool")"
  [ "$(jq -r '.decision // ""' <<<"$out")" = "$word" ] || fail "$tool: want $word, got '${out:-nothing}'"
  for want in "$ID-thing" "$AGENT_KIT_LEFTOVERS_TMP/of-$tool"; do case "$(jq -r '.reason // ""' <<<"$out")" in *"$want"*) ;; *) fail "$tool: does not name $want: $out" ;; esac; done
  out="$(ends "$tool" true)"
  if [ "$tool" = antigravity ]; then
    # It shows no message of a Stop hook, so the agent has to tell the owner, once.
    case "$(jq -r 'select(.decision == "continue") | .reason' <<<"$out")" in *"$ID-thing"*owner*) ;; *) fail "$tool: the owner is not told: $out" ;; esac
    [ -z "$(ends "$tool" true)" ] || fail "$tool: it loops"
  else
    [ "$(jq -r '.decision // ""' <<<"$out")" = "" ] || fail "$tool: a second block would loop"
    case "$(jq -r '.systemMessage // ""' <<<"$out")" in *"$ID-thing"*) ;; *) fail "$tool: the owner is not told: $out" ;; esac
  fi
  ! grep -rq "$SECRET" "$HOME/.local" || fail "$tool: the record holds text of a command"
  TOOL_SID="$NEXT_SID"; [ -z "$(ends "$tool")" ] || fail "$tool: another session is blamed"
  rm -rf "$task" "$AGENT_KIT_LEFTOVERS_TMP/of-$tool"; TOOL_SID="$SID"
  [ -z "$(ends "$tool")" ] || fail "$tool: clean, but not silent"
done
[ -z "$(ends nothing)" ] || fail "an unknown tool is not silent"

[ "$fails" = 0 ] && echo "leftovers: all tests pass"
exit "$fails"
