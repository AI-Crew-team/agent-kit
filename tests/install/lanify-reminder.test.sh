#!/usr/bin/env bash
# The real kit's lanify-reminder hook in the four tools: install registers it once beside an unchanged command guard, the
# installed command says the line, a second install adds nothing, uninstall takes it out and keeps the person's own hook.
# Throwaway homes under mktemp, one for each tool, checked side by side; never a real profile.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-program-stub.sh
source "$src/tests/lib/lanify-program-stub.sh"
readonly KEY=LAN
readonly TOOLS="claude codex grok antigravity"
readonly GUARD_LIMIT_S=60
readonly NAMED_ARGS=2   # the tool and the profile
readonly HOOK_REL=hooks/lanify-reminder/run.sh
readonly MEMBER=agent-kit-lanify GUARD_MEMBER=agent-kit-guard
readonly MINE="true a-hook-of-mine"
readonly T3_HASH=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --file "$tmp/gitconfig" user.email t@example.com; git config --file "$tmp/gitconfig" user.name t
unset CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME T3CODE_HOME AGENT_KIT_PROJECT AGENT_KIT_OS AGENT_KIT_LANIFY_REMINDER

proj="$tmp/project"; git init -q -b main "$proj"
jq -nc --arg k "$KEY" '{tracker: {name: "lanify", project: $k}}' >"$proj/agent-kit.json"
git -C "$proj" add -A; git -C "$proj" commit -qm first

bad() { echo "  $*"; fails=$((fails+1)); }
install_for() {   # install_for TOOL PROFILE [ARGS...]
  local tool="$1" profile="$2"; shift "$NAMED_ARGS"
  case "$tool" in
    claude) "$src/kit/bin/install" --profile "$profile" --no-brain --no-projects "$@" 2>&1 ;;
    *) "$src/kit/bin/install" --target "$tool" --profile "$profile" "$@" 2>&1 ;;
  esac
}
payload() {   # payload TOOL
  case "$1" in
    claude | codex) jq -nc --arg d "$proj" '{hook_event_name: "SessionStart", source: "startup", cwd: $d, session_id: "s"}' ;;
    grok) jq -nc --arg d "$proj" '{hookEventName: "session_start", cwd: $d, workspaceRoot: $d, source: "new", sessionId: "s"}' ;;
    antigravity) jq -nc --arg d "$proj" '{hookEventName: "SessionStart", cwd: $d, conversationId: "c", workspacePaths: [$d]}' ;;
  esac
}
# handlers FILE TOOL: the reminder's handlers at the start of a session, with the keys of the group around each, as a list
handlers() {
  if [ "$2" = antigravity ]; then jq -c --arg m "$MEMBER" --arg h "$HOOK_REL" '[.[$m].SessionStart[]? | select(.command? // "" | contains($h))]' "$1" 2>/dev/null
  else jq -c --arg h "$HOOK_REL" '[.hooks.SessionStart[]? | . as $g | .hooks[]? | select(.command | contains($h)) | ($g | del(.hooks)) + .]' "$1" 2>/dev/null; fi
}
# mentions FILE: how often the file names the reminder's script, anywhere
mentions() { jq --arg h "$HOOK_REL" '[.. | strings | select(contains($h))] | length' "$1" 2>/dev/null; }
registered() {   # registered LABEL FILE TOOL
  local got; got="$(handlers "$2" "$3")"
  [ "$(mentions "$2")" = 1 ] && [ "$(jq length <<<"${got:-[]}")" = 1 ] || { bad "$1: not registered exactly once at the start of a session"; return; }
  jq -e '.[0] | .type == "command" and (.timeout | type == "number" and . > 0)' >/dev/null <<<"$got" || bad "$1: no command with a timeout: $got"
  jq -e '.[0] | has("failClosed") or has("onFailure") or has("matcher") or has("hooks") | not' >/dev/null <<<"$got" || bad "$1: a fail-closed key or a wrapper: $got"
}
guarded() {   # guarded LABEL FILE TOOL PROFILE: the command guard's entry is what it was before this hook
  local script="$src/kit/hooks/command-guard/run.sh" filter
  case "$3" in
    codex) script="$4/kit-bin/../hooks/command-guard/run.sh"
      filter='.hooks.PreToolUse == [{hooks: [{type: "command", command: $c, timeout: $t, onFailure: "block"}]}]' ;;
    grok) filter='.hooks.PreToolUse == [{hooks: [{type: "command", command: $c, timeout: $t, failClosed: true}]}]' ;;
    antigravity) filter='.[$g].PreToolUse == [{matcher: "*", hooks: [{type: "command", command: $c, timeout: $t}]}]' ;;
    claude) return 0 ;;   # Claude Code has no command guard
  esac
  jq -e --arg c "bash '$script' $3" --argjson t "$GUARD_LIMIT_S" --arg g "$GUARD_MEMBER" "$filter" "$2" >/dev/null 2>&1 || bad "$1: the command guard's entry changed"
}
mine_stays() {   # mine_stays LABEL FILE TOOL [only]: the person's hook is there; with `only`, no other hook is left beside it
  local list='[.hooks.SessionStart[]?.hooks[]? | .command]' filter
  [ "$3" != antigravity ] || list='[.mine.SessionStart[]? | .command]'
  filter="$list | index(\$c) != null"
  [ -z "${4-}" ] || filter="$list == [\$c]"
  jq -e --arg c "$MINE" "$filter" "$2" >/dev/null 2>&1 || bad "$1: the person's own SessionStart hook is gone or changed"
}
says_line() {   # says_line LABEL FILE TOOL: the installed command, given that tool's payload, says the line
  local cmd out
  cmd="$(handlers "$2" "$3" | jq -r '.[0].command // empty' 2>/dev/null)"
  [ -n "$cmd" ] || { bad "$1: no installed command to run"; return; }
  rm -rf "$HOME/.local/state"
  out="$(cd "$tmp" && payload "$3" | sh -c "$cmd" 2>&1)"
  case "$out" in *".local/bin/lanify on $KEY"*) ;; *) bad "$1: the installed command says no line: ${out:-nothing}" ;; esac
}

one_tool() {   # one_tool TOOL: in a HOME of its own
  local tool="$1" profile file t3="" f out before
  export HOME="$tmp/$tool/user"; mkdir -p "$HOME"
  lanify_program_start "$tmp/$tool/stub"; lanify_program_install off
  local own; own="$(jq -nc --arg c "$MINE" '{hooks: {SessionStart: [{hooks: [{type: "command", command: $c}]}]}}')"
  case "$tool" in
    claude) profile="$HOME/.claude"; file="$profile/settings.json" ;;
    codex) profile="$HOME/.codex"; file="$profile/hooks.json" ;;
    grok) profile="$HOME/.grok"; file="$profile/hooks/agent-kit.json" ;;
    antigravity) profile="$HOME/.gemini"; file="$profile/config/hooks.json"
      t3="$HOME/.t3/userdata/providers/antigravity/$T3_HASH/config/hooks.json"
      own="$(jq -nc --arg c "$MINE" '{mine: {SessionStart: [{type: "command", command: $c}]}}')" ;;
  esac
  for f in "$file" ${t3:+"$t3"}; do mkdir -p "$(dirname "$f")"; printf '%s\n' "$own" >"$f"; done
  out="$(install_for "$tool" "$profile")" || { bad "$tool: install failed: $out"; return; }
  for f in "$file" ${t3:+"$t3"}; do
    local label="$tool"; [ "$f" != "$t3" ] || label="$tool in T3 Code"
    registered "$label" "$f" "$tool"
    guarded "$label" "$f" "$tool" "$profile"
    mine_stays "$label after install" "$f" "$tool"
    says_line "$label" "$f" "$tool"
  done
  before="$(jq -S . "$file" ${t3:+"$t3"})"
  out="$(install_for "$tool" "$profile")" || bad "$tool: second install failed: $out"
  [ "$before" = "$(jq -S . "$file" ${t3:+"$t3"})" ] || bad "$tool: a second install changed the hooks"
  for f in "$file" ${t3:+"$t3"}; do registered "$tool after a second install" "$f" "$tool"; done
  out="$(install_for "$tool" "$profile" --uninstall)" || bad "$tool: uninstall failed: $out"
  for f in "$file" ${t3:+"$t3"}; do
    [ "$(mentions "$f")" = 0 ] || bad "$tool: uninstall left the reminder in $f"
    mine_stays "$tool after uninstall" "$f" "$tool" only
  done
  [ -z "$(git -C "$proj" status --porcelain)" ] || bad "$tool: git status of the project is not clean"
}

for tool in $TOOLS; do
  ( fails=0; one_tool "$tool" >"$tmp/$tool.out" 2>&1; echo "$fails" >"$tmp/$tool.fails" ) &
done
wait
for tool in $TOOLS; do
  cat "$tmp/$tool.out"
  count="$(cat "$tmp/$tool.fails" 2>/dev/null)"; fails=$((fails + ${count:-1}))
done
exit "$((fails > 0))"
