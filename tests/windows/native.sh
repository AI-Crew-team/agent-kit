#!/usr/bin/env bash
# The kit on a real Windows machine. Start it with Git Bash from the repo root: bash tests/windows/native.sh
# It uses the real cygpath, cmd.exe, jq, powershell.exe and pwsh: a throwaway Codex and Claude profile whose path holds a
# space and a non-ASCII letter, the rendered Codex hook run from both PowerShells, the junctions, a reinstall that changes
# nothing and an uninstall. One ok or FAIL line per check; exit 1 when one failed. Under five minutes.
# Needs jq 1.7 or later: AGENT_KIT_JQ, else the one kit/bin/windows/run finds.
set -uo pipefail

readonly TAIL_LINES=20
readonly BAD_DETAIL_ARGS=2 EXPECT_FIXED_ARGS=2 SETTINGS_DEPTH=2
readonly PUSH_COMMAND='git push origin main'
readonly STATUS_COMMAND='git status'
readonly SHELLS="powershell.exe pwsh"

src="$(pwd)"
[ -f "$src/kit/bin/windows/run" ] || { echo "FAIL run it from the repo root: no kit/bin/windows/run here"; exit 1; }
case "$(uname -s)" in MINGW*|MSYS*) ;; *) echo "FAIL this script needs Git Bash on Windows"; exit 1 ;; esac
command -v cygpath >/dev/null 2>&1 || { echo "FAIL no cygpath"; exit 1; }

fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); [ $# -lt "$BAD_DETAIL_ARGS" ] || printf '%s\n' "$2" | tail -n "$TAIL_LINES" | sed 's/^/     /'; }
expect() {   # expect LABEL DETAIL CMD...: ok when CMD succeeds
  local label="$1" detail="$2"; shift "$EXPECT_FIXED_ARGS"
  if "$@"; then ok "$label"; else bad "$label" "$detail"; fi
}

tmp="$(mktemp -d)"
# A junction goes with rmdir, which leaves its target: never remove recursively through one.
cleanup() {
  find "$tmp" -type l -exec rm -f {} + 2>/dev/null
  chmod -R u+w "$tmp" 2>/dev/null
  rm -rf "$tmp"
}
trap cleanup EXIT

base="$tmp/agent kit é"
mkdir -p "$base/home" "$base/codex" "$base/claude" "$base/grok" "$base/repo"
export HOME="$base/home" USERPROFILE
USERPROFILE="$(cygpath -w "$HOME")"
export AGENT_KIT_MACHINE_HOOKS=off GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_OS AGENT_KIT_BASH_EXE AGENT_KIT_SETTINGS
run="$src/kit/bin/windows/run"
git init -q -b main "$base/repo"
git -C "$base/repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m one

# kit SCRIPT ARGS...: a kit script as Windows runs it.
kit() { bash "$run" "$@" 2>&1; }
snap() { (cd "$1" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(sha256sum "$p" | cut -d' ' -f1)"; fi; done); }

for tool in codex claude grok; do
  profile="$base/$tool"
  if out="$(kit install --target "$tool" --profile "$profile")"; then ok "$tool: install"; else bad "$tool: install" "$out"; continue; fi
  for link in kit-bin kit-docs; do
    expect "$tool: $link is a junction" "not a link" test -L "$profile/$link"
    expect "$tool: $link opens" "not a folder" test -d "$profile/$link/"
  done
  expect "$tool: a skill junction" "none" test -n "$(find "$profile/skills" -mindepth 1 -maxdepth 1 -type l 2>/dev/null | head -n 1)"
  expect "$tool: AGENTS.md has LF only" "CR found" bash -c '! grep -q $'"'"'\r'"'"' "$1"' _ "$profile/AGENTS.md"
  expect "$tool: the ## Windows section" "missing" grep -qx '## Windows' "$profile/AGENTS.md"
  before="$(snap "$profile")"
  out="$(kit install --target "$tool" --profile "$profile")"; rc=$?
  if [ "$rc" = 0 ] && [ "$before" = "$(snap "$profile")" ] && ! grep -qE '^  [+~-] ' <<<"$out"; then ok "$tool: reinstall changes nothing"
  else bad "$tool: reinstall changes nothing" "$out"; fi
done

# The rendered Codex hook, from both PowerShells.
hooks="$base/codex/hooks.json"
# jq reads stdin here: a path with a non-ASCII letter stays in bash.
jq_of() { "${AGENT_KIT_JQ:-jq}" -r "$1" <"$2" | tr -d '\r'; }
if ! command -v "${AGENT_KIT_JQ:-jq}" >/dev/null 2>&1; then
  found="$(cygpath -u "${LOCALAPPDATA:-$USERPROFILE}")/agent-kit/tools/jq.exe"
  [ ! -x "$found" ] || export AGENT_KIT_JQ="$found"
fi
jq_of '[.hooks.PreToolUse[].hooks[] | select(.command | test("command-guard"))][0].command' "$hooks" >"$tmp/command.txt"
expect "codex: the hook command is the PowerShell form" "$(cat "$tmp/command.txt")" grep -q "^& '.*bash\.exe' '.*run' '.*command-guard.*' codex$" "$tmp/command.txt"

cwd="$(cygpath -w "$base/repo")"; cwd="${cwd//\\/\\\\}"
payload() {   # payload COMMAND FILE
  printf '{"session_id":"s-1","transcript_path":null,"cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s"}}' "$cwd" "$1" >"$2"
}
payload "$PUSH_COMMAND" "$tmp/push.json"
payload "$STATUS_COMMAND" "$tmp/status.json"
for shell in $SHELLS; do
  command -v "$shell" >/dev/null 2>&1 || { bad "$shell: not found"; continue; }
  # As Codex does: the hook's text is the shell's command, and the call is the shell's own stdin.
  ask() { "$shell" -NoProfile -NonInteractive -Command "$(cat "$tmp/command.txt")" <"$1" 2>"$tmp/err"; }   # ask PAYLOAD-FILE
  out="$(ask "$tmp/push.json" | tr -d '\r')"
  if grep -q '"permissionDecision": *"deny"' <<<"$out"; then ok "$shell: refuses $PUSH_COMMAND"
  else bad "$shell: refuses $PUSH_COMMAND" "$out $(cat "$tmp/err")"; fi
  out="$(ask "$tmp/status.json" | tr -d '\r')"; rc=$?
  if [ "$rc" = 0 ] && [ -z "$out" ]; then ok "$shell: passes $STATUS_COMMAND"
  else bad "$shell: passes $STATUS_COMMAND" "rc=$rc $out $(cat "$tmp/err")"; fi
done

# Claude Code starts bash.exe itself, with the arguments of the hook.
settings="$base/claude/settings.json"
readonly CLAUDE_GUARD='[.hooks.PreToolUse[] | select(.matcher == "PowerShell") | .hooks[]][0]'
claude_bash="$(jq_of "$CLAUDE_GUARD | .command" "$settings")"
claude_args=()
while IFS= read -r arg; do claude_args+=("$arg"); done < <(jq_of "$CLAUDE_GUARD | .args[]" "$settings")
ask_claude() { sed 's/"Bash"/"PowerShell"/' "$1" | "$claude_bash" "${claude_args[@]}" 2>"$tmp/err" | tr -d '\r'; }   # ask_claude PAYLOAD-FILE
out="$(ask_claude "$tmp/push.json")"
if grep -q '"permissionDecision": *"deny"' <<<"$out"; then ok "claude: refuses $PUSH_COMMAND"
else bad "claude: refuses $PUSH_COMMAND" "$out $(cat "$tmp/err")"; fi
out="$(ask_claude "$tmp/status.json")"; rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then ok "claude: passes $STATUS_COMMAND"; else bad "claude: passes $STATUS_COMMAND" "rc=$rc $out $(cat "$tmp/err")"; fi

# Grok runs the hook's text in PowerShell and names the call its own way.
grok_file="$(find "$base/grok" -name '*.json' ! -path '*/.agent-kit/*' -exec grep -l command-guard {} + | head -n 1)"
jq_of '[.hooks.PreToolUse[].hooks[] | select(.command | test("command-guard"))][0].command' "$grok_file" >"$tmp/command.txt"
grok_payload() {   # grok_payload COMMAND FILE
  printf '{"sessionId":"s-1","cwd":"%s","workspaceRoot":"%s","hookEventName":"PreToolUse","toolName":"run_terminal_command","toolInput":{"command":"%s"}}' "$cwd" "$cwd" "$1" >"$2"
}
grok_payload "$PUSH_COMMAND" "$tmp/push.json"; grok_payload "$STATUS_COMMAND" "$tmp/status.json"
shell=powershell.exe
out="$(ask "$tmp/push.json" | tr -d '\r')"
if grep -q '"decision": *"deny"' <<<"$out"; then ok "grok: refuses $PUSH_COMMAND"; else bad "grok: refuses $PUSH_COMMAND" "$out $(cat "$tmp/err")"; fi
out="$(ask "$tmp/status.json" | tr -d '\r')"; rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then ok "grok: passes $STATUS_COMMAND"; else bad "grok: passes $STATUS_COMMAND" "rc=$rc $out $(cat "$tmp/err")"; fi

for tool in codex claude grok; do
  profile="$base/$tool"
  [ -e "$profile/AGENTS.md" ] || continue
  if out="$(kit install --target "$tool" --profile "$profile" --uninstall)"; then ok "$tool: uninstall"; else bad "$tool: uninstall" "$out"; continue; fi
  expect "$tool: no junction left" "$(find "$profile" -type l)" test -z "$(find "$profile" -type l)"
  expect "$tool: AGENTS.md gone" "still there" test ! -e "$profile/AGENTS.md"
  expect "$tool: the kit is still whole" "kit files are gone" test -f "$src/kit/bin/install" -a -d "$src/kit/docs"
  left="$(find "$profile" -maxdepth "$SETTINGS_DEPTH" -name '*.json' ! -path '*/.agent-kit/*' -exec grep -l 'command-guard\|hooks[/\\][a-z-]*[/\\]run\.sh' {} + 2>/dev/null)"
  expect "$tool: no kit hook left" "$left" test -z "$left"
done

echo "$fails check(s) failed"
exit "$((fails > 0))"
