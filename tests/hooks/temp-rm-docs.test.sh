#!/usr/bin/env bash
# temp-rm: the files around the hook that scripts do not show: its settings fragment, its metadata, and a real install into a
# throwaway profile that registers the hook and the allow rule, and an uninstall that takes both out again. The hook's
# behaviour is tested by its own test.sh.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
readonly HOOK_TIMEOUT=30
readonly ALLOW_END='/bin/stages/scratch-clean *)'
cd "$src" || exit 1
k=kit
frag="$k/settings/claude/temp-rm.json"; meta="$k/hooks/temp-rm/meta.yaml"
for f in "$frag" "$meta" "$k/hooks/temp-rm/run.sh" "$k/hooks/temp-rm/targets.pl" "$k/hooks/temp-rm/test.sh"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# The fragment: one PreToolUse hook on Bash and one allow rule.
if jq -e . "$frag" >/dev/null 2>&1; then
  hit="$(jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select(.type == "command")
                 | select(.command == "bash @KIT@/hooks/temp-rm/run.sh") | .timeout] | first // empty' "$frag")"
  [ "$hit" = "$HOOK_TIMEOUT" ] || { echo "  $frag: want the temp-rm hook on Bash with timeout $HOOK_TIMEOUT, got '$hit'"; fails=$((fails+1)); }
  [ "$(jq -r '.hooks | keys | join(",")' "$frag")" = PreToolUse ] || { echo "  $frag: hooks has events besides PreToolUse"; fails=$((fails+1)); }
  [ "$(jq -c '.permissions' "$frag")" = '{"allow":["Bash(@KIT@/bin/stages/scratch-clean *)"]}' ] || { echo "  $frag: wrong permissions"; fails=$((fails+1)); }
else echo "  $frag: missing or not valid JSON"; fails=$((fails+1)); fi

# meta.yaml: origin, licence, share: yes.
if [ -f "$meta" ]; then
  grep -Eq '^origin: *[^ ]' "$meta" || { echo "  $meta: no origin"; fails=$((fails+1)); }
  grep -Eq '^licence: *[^ ]' "$meta" || { echo "  $meta: no licence"; fails=$((fails+1)); }
  grep -Eq '^share: *yes *$' "$meta" || { echo "  $meta: share is not yes"; fails=$((fails+1)); }
fi

# A real install into a throwaway profile.
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" TMPDIR="$tmp/temp" AGENT_KIT_HELD="$tmp/held"; mkdir -p "$HOME" "$TMPDIR"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config" AGENT_KIT_MACHINE_HOOKS=off
unset CLAUDE_CONFIG_DIR AGENT_KIT_TEMP_RM
prof="$tmp/profile"; mkdir -p "$prof"
"$src/kit/bin/install" --profile "$prof" --no-brain --no-projects >"$tmp/install.log" 2>&1; rc=$?
check "install into a throwaway profile" 0 "$rc"
hooks_of() { jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | .command | select(test("temp-rm/run\\.sh$"))] | .[]' "$prof/settings.json" 2>/dev/null; }
allows_of() { jq -r '[.permissions.allow[]? | select(test("scratch-clean \\*"))] | .[]' "$prof/settings.json" 2>/dev/null; }
cmd="$(hooks_of)"; rule="$(allows_of)"
[ -n "$cmd" ] && [ "$(wc -l <<<"$cmd" | tr -d ' ')" = 1 ] || { echo "  install: want one temp-rm command, got '$cmd'"; fails=$((fails+1)); }
[ -n "$rule" ] && [ "$(wc -l <<<"$rule" | tr -d ' ')" = 1 ] || { echo "  install: want one scratch-clean allow rule, got '$rule'"; fails=$((fails+1)); }
case "$cmd$rule" in *'@KIT@'*) echo "  install: @KIT@ was not replaced: $cmd $rule"; fails=$((fails+1)) ;; esac
case "$rule" in *"$ALLOW_END") ;; *) echo "  install: the allow rule does not end in $ALLOW_END: $rule"; fails=$((fails+1)) ;; esac
script="${cmd#bash }"; [ -f "$script" ] || { echo "  install: the registered script '$script' does not exist"; fails=$((fails+1)); }
# The command the hook prints starts with the script path of the allow rule.
ruled="${rule#'Bash('}"; ruled="${ruled%' *)'}"
printed="$(jq -nc --arg c "rm -rf $TMPDIR/x" '{tool_name: "Bash", cwd: "/", tool_input: {command: $c}}' | bash "$script" 2>/dev/null |
  jq -r '.hookSpecificOutput.permissionDecisionReason' 2>/dev/null | sed -n 2p)"
case "$printed" in "$ruled "*) ;; *) echo "  the printed command [$printed] does not start with the allowed script [$ruled]"; fails=$((fails+1)) ;; esac

"$src/kit/bin/install" --profile "$prof" --uninstall >"$tmp/uninstall.log" 2>&1; rc=$?
check "uninstall" 0 "$rc"
[ -z "$(hooks_of)$(allows_of)" ] || { echo "  uninstall: left '$(hooks_of)' '$(allows_of)'"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "temp-rm-docs: all tests pass"
exit "$fails"
