#!/usr/bin/env bash
# The guard's entry in the hooks file of Codex, Grok and Antigravity when a person has edited it: a hook of theirs inside
# the kit's group, or a changed setting of the kit's own. There is always one guard after an install and none after an
# uninstall (Codex would refuse every call on a leftover one), and their hook stays. A path with a quote in it, which the
# command could not carry, stops the install. Fake kit and homes under mktemp; no tool runs.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
readonly EXIT_CONFLICT=1 OTHER_LIMIT_S=7
readonly MINE='{"type": "command", "command": "mine-too"}'
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$tmp/kit"; brain="$tmp/brain"
fake_kit "$kit" "$brain"

home="" hooks="" at=""
new_home() {   # new_home TARGET NAME: sets home, its hooks file and the jq path of the guard's list
  home="$tmp/$2"; mkdir -p "$home"
  case "$1" in
    codex) hooks="$home/hooks.json"; at='.hooks.PreToolUse' ;;
    grok) hooks="$home/hooks/agent-kit.json"; at='.hooks.PreToolUse' ;;
    antigravity) hooks="$home/config/hooks.json"; at='.["agent-kit-guard"].PreToolUse' ;;
  esac
}
inst() { "$kit/bin/install" --target "$target" --profile "$home" "$@" 2>&1; }
edit() { jq --argjson m "$MINE" --argjson s "$OTHER_LIMIT_S" "$1" "$hooks" >"$tmp/h" && cp "$tmp/h" "$hooks"; }
count() {   # count TEXT: how many commands of the hooks file hold it
  if [ -f "$hooks" ]; then jq --arg t "$1" '[.. | objects | .command? // empty | select(contains($t))] | length' "$hooks"; else echo 0; fi
}
want() { [ "$(count "$2")" = "$3" ] || { echo "  $target, $1: want $3 of $2, got $(count "$2")"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }; }

for target in codex grok antigravity; do
  for how in '+= [$m]' '|= [$m] + .'; do
    new_home "$target" "$target-$([ "$how" = '+= [$m]' ] && echo after || echo before)"
    out="$(inst)"; check "$target install" 0 $?; edit "${at}[0].hooks $how"
    out="$(inst)"; check "$target reinstall" 0 $?
    want "reinstall over a shared group" command-guard 1; want "reinstall over a shared group" mine-too 1
    contains "$target says it" "hook of yours" "$out"
    out="$(inst)"; contains "$target, a third install changes nothing" "nothing to change" "$out"
    edit "$at |= (map(select(any(.hooks[]; .command == \"mine-too\") | not)) | .[0].hooks $how)"
    want "back in one group" command-guard 1; want "back in one group" mine-too 1
    out="$(inst --uninstall)"; check "$target uninstall" 0 $?
    want "uninstall over a shared group" command-guard 0; want "uninstall over a shared group" mine-too 1
  done
  # The kit's own entry with another limit is still the kit's.
  new_home "$target" "$target-limit"; out="$(inst)"; edit "${at}[0].hooks[0].timeout = \$s"
  out="$(inst)"; want "reinstall over a changed limit" command-guard 1
  edit "$at |= map(.hooks |= map(.timeout = \$s))"
  out="$(inst --uninstall)"; want "uninstall over a changed limit" command-guard 0

  # The command quotes the path with ' and cannot carry one.
  new_home "$target" "o'brien-$target"; before="$(snap_dir "$home")"
  if [ "$target" = codex ]; then out="$(inst)"
  else cp -R "$kit" "$tmp/o'kit"; out="$("$tmp/o'kit/bin/install" --target "$target" --profile "$home" 2>&1)"; fi
  check "$target, a quote in the path" "$EXIT_CONFLICT" $?; contains "$target, a quote in the path" "has a quote (') in it" "$out"
  same "$target, a quote in the path: nothing written" "$before" "$(snap_dir "$home")"
done
exit "$((fails > 0))"
