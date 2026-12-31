#!/usr/bin/env bash
# Tests for the leftovers hook: after a session landed or released something, a Stop sends it back while the folder of a
# released task or a file in the session's temp folder is still there. Run directly or through kit/bin/doctor.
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

say() { jq -nc --arg c "$1" --arg d "$plain" --argjson side "${2:-false}" '{type: "assistant", isSidechain: $side, cwd: $d, message: {content: [{type: "tool_use", name: "Bash", input: {command: $c}}]}}' >>"$transcript"; }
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
echo x >"$scratch/a"
AGENT_KIT_LEFTOVERS=off; export AGENT_KIT_LEFTOVERS; quiet "the switch"; unset AGENT_KIT_LEFTOVERS
[ -n "$(run)" ] || fail "a temp file alone blocks"
[ -z "$(printf 'not json' | bash "$hook" 2>/dev/null)" ] || fail "bad input is not silent"

[ "$fails" = 0 ] && echo "leftovers: all tests pass"
exit "$fails"
