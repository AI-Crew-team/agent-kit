#!/usr/bin/env bash
# kill-guard: the files around the hook that scripts do not show: its settings fragment, its metadata, a
# real install into a throwaway profile that registers it, the README, the watch hook that drops the npx and deny-shape
# rules, and the changelog line. Text checks match key tokens. The hook's behaviour is tested by its own test.sh.
# shellcheck disable=SC2016
# reads: kit/docs kit/hooks/watch
source "$(dirname "$0")/../lib/lib.sh"
readonly HOOK_TIMEOUT=30
cd "$src" || exit 1
k=kit
frag="$k/settings/claude/kill-guard.json"; meta="$k/hooks/kill-guard/meta.yaml"; run_sh="$k/hooks/kill-guard/run.sh"
for f in "$frag" "$meta" "$run_sh" "$k/hooks/kill-guard/kills.pl" "$k/hooks/kill-guard/test.sh" "$k/README.md"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

# The fragment: one PreToolUse hook on Bash.
if jq -e . "$frag" >/dev/null 2>&1; then
  hit="$(jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select(.type == "command")
                 | select(.command | test("^bash @KIT@/hooks/kill-guard/run\\.sh$")) | .timeout] | first // empty' "$frag")"
  [ "$hit" = "$HOOK_TIMEOUT" ] || { echo "  $frag: want a PreToolUse matcher Bash running 'bash @KIT@/hooks/kill-guard/run.sh' with timeout $HOOK_TIMEOUT, got '$hit'"; fails=$((fails+1)); }
  [ "$(jq -r '.hooks | keys | join(",")' "$frag")" = PreToolUse ] || { echo "  $frag: hooks has events besides PreToolUse"; fails=$((fails+1)); }
else echo "  $frag: missing or not valid JSON"; fails=$((fails+1)); fi

# meta.yaml: origin, licence, share: yes.
if [ -f "$meta" ]; then
  grep -Eq '^origin: *[^ ]' "$meta" || { echo "  $meta: no origin"; fails=$((fails+1)); }
  grep -Eq '^licence: *[^ ]' "$meta" || { echo "  $meta: no licence"; fails=$((fails+1)); }
  grep -Eq '^share: *yes *$' "$meta" || { echo "  $meta: share is not yes"; fails=$((fails+1)); }
fi

# A real install of the kit into a throwaway profile registers the hook in settings.json.
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config" AGENT_KIT_MACHINE_HOOKS=off
unset CLAUDE_CONFIG_DIR
prof="$tmp/profile"; mkdir -p "$prof"
"$src/kit/bin/install" --profile "$prof" --no-brain --no-projects >"$tmp/install.log" 2>&1; rc=$?
check "install into a throwaway profile" 0 "$rc"
got="$(jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | .command | select(test("kill-guard/run\\.sh$"))] | length' "$prof/settings.json" 2>/dev/null)"
[ "$got" = 1 ] || { echo "  install: want one kill-guard command on Bash in settings.json, got '$got'"; fails=$((fails+1)); }
cmd="$(jq -r '[.hooks.PreToolUse[]? | .hooks[]? | .command | select(test("kill-guard/run\\.sh$"))] | first // ""' "$prof/settings.json" 2>/dev/null)"
case "$cmd" in *'@KIT@'*) echo "  install: @KIT@ was not replaced in '$cmd'"; fails=$((fails+1)) ;; esac
script="${cmd#bash }"; [ -f "$script" ] || { echo "  install: the registered script '$script' does not exist"; fails=$((fails+1)); }
[ ! -f "$script" ] || [ -f "$(dirname "$script")/kills.pl" ] || { echo "  install: kills.pl is not next to the registered script"; fails=$((fails+1)); }
[ ! -f "$script" ] || [ -f "$(dirname "$script")/../push-guard/shell-reader.pl" ] || { echo "  install: shell-reader.pl is not in the installed push-guard folder"; fails=$((fails+1)); }

# The README says what it does and how to turn it off.
grep -qF 'kill-guard' "$k/README.md" || { echo "  $k/README.md: no kill-guard paragraph"; fails=$((fails+1)); }
grep -qF 'kill $(cat server.pid)' "$k/README.md" || { echo "  $k/README.md: does not say a PID read from a file passes"; fails=$((fails+1)); }
grep -qF 'pid=$(pgrep x); kill $pid' "$k/README.md" || { echo "  $k/README.md: does not name the variable form"; fails=$((fails+1)); }
grep -qF 'AGENT_KIT_KILL_GUARD=off' "$k/README.md" || { echo "  $k/README.md: does not name AGENT_KIT_KILL_GUARD=off"; fails=$((fails+1)); }

# The watch hook no longer logs npx or deny-shape; it keeps kill-pattern and the rest.
w="$k/hooks/watch/run.sh"; wr="$k/bin/insights/watch-report"
for t in RULE_NPX RULE_DENY_SHAPE NPX_ARGS_GROUP 'deny-shape' 'npx|pnpx'; do
  ! grep -qF -- "$t" "$w" || { echo "  $w still has '$t'"; fails=$((fails+1)); }
done
for t in RULE_KILL_PATTERN RULE_RM_RF RULE_WORKTREE_LOSS RULE_PIPE_TO_SHELL RULE_DB_DROP RULE_SECRET_PATH; do
  grep -qF -- "$t" "$w" || { echo "  $w lost $t"; fails=$((fails+1)); }
done
! grep -q 'npx' "$wr" || { echo "  $wr still names npx"; fails=$((fails+1)); }
! grep -q 'package' "$w" || { echo "  $w still reads a package name"; fails=$((fails+1)); }
! grep -rq 'deny-shape' "$k/hooks/watch" "$wr" "$k/README.md" "$k/docs" tests/tools/watch-report.test.sh || { echo "  deny-shape is still named somewhere"; fails=$((fails+1)); }


[ "$fails" = 0 ] && echo "kill-guard-docs: all tests pass"
exit "$fails"
