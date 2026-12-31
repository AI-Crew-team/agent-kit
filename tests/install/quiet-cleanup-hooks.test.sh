#!/usr/bin/env bash
# the files around the session-sweep (SessionStart), cleanup-handback and leftovers (Stop) hooks that scripts do not show: each hook's
# settings fragment, metadata and test.sh, a real install into a throwaway profile that registers both, the README and the
# changelog. The hooks' behaviour is tested by their own test.sh files.
source "$(dirname "$0")/../lib/lib.sh"
readonly CASES="session-sweep:SessionStart:AGENT_KIT_SESSION_SWEEP cleanup-handback:Stop:AGENT_KIT_CLEANUP_HANDBACK leftovers:Stop:AGENT_KIT_LEFTOVERS"
cd "$src" || exit 1
k=kit

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config" AGENT_KIT_MACHINE_HOOKS=off
unset CLAUDE_CONFIG_DIR
prof="$tmp/profile"; mkdir -p "$prof"
"$src/kit/bin/install" --profile "$prof" --no-brain --no-projects >"$tmp/install.log" 2>&1; rc=$?
check "install into a throwaway profile" 0 "$rc"

for c in $CASES; do
  name="${c%%:*}"; rest="${c#*:}"; event="${rest%%:*}"; off="${rest#*:}"
  frag="$k/settings/claude/$name.json"; meta="$k/hooks/$name/meta.yaml"; run_sh="$k/hooks/$name/run.sh"

  for f in "$frag" "$meta" "$run_sh" "$k/hooks/$name/test.sh"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

  # The fragment: one command hook on the event, and no other event.
  if jq -e . "$frag" >/dev/null 2>&1; then
    hit="$(jq -r --arg e "$event" --arg n "$name" '[.hooks[$e][]? | .hooks[]? | select(.type == "command")
                 | select(.command == ("bash @KIT@/hooks/" + $n + "/run.sh")) | .timeout] | first // empty' "$frag")"
    case "$hit" in ''|*[!0-9]*) echo "  $frag: want a $event command 'bash @KIT@/hooks/$name/run.sh' with a numeric timeout, got '$hit'"; fails=$((fails+1)) ;; esac
    [ "$(jq -r '.hooks | keys | join(",")' "$frag")" = "$event" ] || { echo "  $frag: hooks has events besides $event"; fails=$((fails+1)); }
  else echo "  $frag: missing or not valid JSON"; fails=$((fails+1)); fi

  # meta.yaml: origin, licence, share: yes.
  if [ -f "$meta" ]; then
    grep -Eq '^origin: *[^ ]' "$meta" || { echo "  $meta: no origin"; fails=$((fails+1)); }
    grep -Eq '^licence: *[^ ]' "$meta" || { echo "  $meta: no licence"; fails=$((fails+1)); }
    grep -Eq '^share: *yes *$' "$meta" || { echo "  $meta: share is not yes"; fails=$((fails+1)); }
  fi

  # The install registered it once, with @KIT@ replaced, and the script it names exists.
  got="$(jq -r --arg e "$event" --arg n "$name" '[.hooks[$e][]? | .hooks[]? | .command | select(test($n + "/run\\.sh$"))] | length' "$prof/settings.json" 2>/dev/null)"
  [ "$got" = 1 ] || { echo "  install: want one $name command on $event in settings.json, got '$got'"; fails=$((fails+1)); }
  cmd="$(jq -r --arg n "$name" '[.hooks[]?[]? | .hooks[]? | .command | select(test($n + "/run\\.sh$"))] | first // ""' "$prof/settings.json" 2>/dev/null)"
  case "$cmd" in *'@KIT@'*) echo "  install: @KIT@ was not replaced in '$cmd'"; fails=$((fails+1)) ;; esac
  script="${cmd#bash }"; [ -f "$script" ] || { echo "  install: the registered script '$script' does not exist"; fails=$((fails+1)); }

  # The README names the hook and its off switch.
  grep -qF "$name" "$k/README.md" || { echo "  $k/README.md: does not name $name"; fails=$((fails+1)); }
  grep -qF "$off=off" "$k/README.md" || { echo "  $k/README.md: does not name $off=off"; fails=$((fails+1)); }
done


[ "$fails" = 0 ] && echo "quiet-cleanup-hooks: all tests pass"
exit "$fails"
