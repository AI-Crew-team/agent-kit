#!/usr/bin/env bash
# The real kit's leftovers hook in the four tools: install registers it once at the end of a turn, beside the person's own
# hook, the installed command names a file a session left behind, a second install adds nothing, uninstall takes it out.
# Throwaway homes under mktemp, one for each tool; never a real profile.
source "$(dirname "$0")/../lib/lib.sh"
readonly TOOLS="claude codex grok antigravity"
readonly NAMED_ARGS=2   # the tool and the profile
readonly HOOK_REL=hooks/leftovers/run.sh
readonly MEMBER=agent-kit-leftovers
readonly MINE="true a-hook-of-mine"
readonly SESSION=11111111-2222-3333-4444-555555555555
readonly T3_HASH=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
unset CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME T3CODE_HOME AGENT_KIT_PROJECT AGENT_KIT_OS AGENT_KIT_LEFTOVERS

bad() { echo "  $*"; fails=$((fails+1)); }
install_for() {   # install_for TOOL PROFILE [ARGS...]
  local tool="$1" profile="$2"; shift "$NAMED_ARGS"
  case "$tool" in
    claude) "$src/kit/bin/install" --profile "$profile" --no-brain --no-projects "$@" 2>&1 ;;
    *) "$src/kit/bin/install" --target "$tool" --profile "$profile" "$@" 2>&1 ;;
  esac
}
# commands FILE TOOL: every command run at the end of a turn, one per line
commands() {
  if [ "$2" = antigravity ]; then jq -r '.[] | .Stop[]? | .command' "$1"
  else jq -r '.hooks.Stop[]?.hooks[]? | .command' "$1"; fi
}
registered() {   # registered LABEL FILE TOOL
  [ "$(commands "$2" "$3" | grep -c "$HOOK_REL")" = 1 ] || bad "$1: not registered exactly once at the end of a turn"
  [ "$3" != antigravity ] || jq -e --arg m "$MEMBER" '.[$m].Stop | length == 1' "$2" >/dev/null || bad "$1: not in its own member"
  grep -qxF "$MINE" < <(commands "$2" "$3") || bad "$1: the person's own hook is gone or changed"
}
# names_file LABEL FILE TOOL: the installed command reads the record the command guard keeps, and names what is left
names_file() {
  local cmd left out state="$HOME/.local/state/agent-kit/leftovers"
  left="$tmp/$3/left"; : >"$left"; mkdir -p "$state"
  printf 'finished\t1\ntemp\t%s\t1\n' "$left" >"$state/$3-$SESSION.facts"
  cmd="$(commands "$2" "$3" | grep "$HOOK_REL")"
  out="$(jq -nc --arg s "$SESSION" --arg d "$tmp" '{session_id: $s, conversationId: $s, cwd: $d, hook_event_name: "Stop"}' | sh -c "$cmd" 2>&1)"
  case "$out" in *"$left"*) ;; *) bad "$1: the installed command does not name the file: ${out:-nothing}" ;; esac
}

one_tool() {   # one_tool TOOL: in a HOME of its own
  local tool="$1" profile file t3="" f out before own
  export HOME="$tmp/$tool/user"; mkdir -p "$HOME"
  own="$(jq -nc --arg c "$MINE" '{hooks: {Stop: [{hooks: [{type: "command", command: $c}]}]}}')"
  case "$tool" in
    claude) profile="$HOME/.claude"; file="$profile/settings.json" ;;
    codex) profile="$HOME/.codex"; file="$profile/hooks.json" ;;
    grok) profile="$HOME/.grok"; file="$profile/hooks/agent-kit.json" ;;
    antigravity) profile="$HOME/.gemini"; file="$profile/config/hooks.json"
      t3="$HOME/.t3/userdata/providers/antigravity/$T3_HASH/config/hooks.json"
      own="$(jq -nc --arg c "$MINE" '{mine: {Stop: [{type: "command", command: $c}]}}')" ;;
  esac
  for f in "$file" ${t3:+"$t3"}; do mkdir -p "$(dirname "$f")"; printf '%s\n' "$own" >"$f"; done
  out="$(install_for "$tool" "$profile")" || { bad "$tool: install failed: $out"; return; }
  for f in "$file" ${t3:+"$t3"}; do
    registered "$f" "$f" "$tool"
    [ "$tool" = claude ] || names_file "$f" "$f" "$tool"   # Claude Code reads its transcript: the hook's own suite
  done
  before="$(jq -S . "$file" ${t3:+"$t3"})"
  out="$(install_for "$tool" "$profile")" || bad "$tool: second install failed: $out"
  [ "$before" = "$(jq -S . "$file" ${t3:+"$t3"})" ] || bad "$tool: a second install changed the hooks"
  out="$(install_for "$tool" "$profile" --uninstall)" || bad "$tool: uninstall failed: $out"
  for f in "$file" ${t3:+"$t3"}; do
    [ "$(commands "$f" "$tool")" = "$MINE" ] || bad "$tool: after uninstall $f does not hold only the person's hook"
  done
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
