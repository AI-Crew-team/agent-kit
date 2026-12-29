#!/usr/bin/env bash
# The two ship skills and their shared procedure as a person gets them: installed into throwaway profiles for
# Claude Code, Codex, Grok and Antigravity. Never a real profile.
# reads: kit bin
source "$(dirname "$0")/../lib/lib.sh"
readonly TAIL_LINES=5
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$src/kit"
for p in docs/ship-workflow.md skills/auto-ship/SKILL.md skills/approve-ship/SKILL.md skills/auto-ship/agents/openai.yaml \
         skills/approve-ship/agents/openai.yaml templates/ship-plan.md bin/gates/ship-plan bin/models/ship-roles ship-roles.json; do
  [ -f "$kit/$p" ] || { echo "  the kit lacks $p"; fails=$((fails+1)); }
done

for target in claude codex grok antigravity; do
  home="$tmp/profile-$target"; mkdir -p "$home"
  out="$("$kit/bin/install" --target "$target" --profile "$home" --no-brain 2>&1)"; rc=$?
  check "install $target" 0 "$rc"; [ "$rc" = 0 ] || printf '%s\n' "$out" | tail -n "$TAIL_LINES"
  dir="$home"; [ "$target" != antigravity ] || dir="$home/config"
  [ -f "$dir/kit-docs/ship-workflow.md" ] || { echo "  $target: no kit-docs/ship-workflow.md"; fails=$((fails+1)); }
  for s in auto-ship approve-ship; do
    f="$dir/skills/$s/SKILL.md"
    [ -f "$f" ] || { echo "  $target: skill $s is not there"; fails=$((fails+1)); continue; }
    grep -q '^disable-model-invocation: true' "$f" || { echo "  $target: $s is not typed only"; fails=$((fails+1)); }
    [ "$target" != codex ] || grep -qE '^[[:space:]]+allow_implicit_invocation: false' "$dir/skills/$s/agents/openai.yaml" 2>/dev/null ||
      { echo "  codex: $s may be started by the model"; fails=$((fails+1)); }
  done
done

exit "$fails"
