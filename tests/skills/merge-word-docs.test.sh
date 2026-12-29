#!/usr/bin/env bash
# The merge word hook: the files around the hook that scripts do not show. The hook's behaviour is tested by its own
# test (tests/merge-word.test.sh, later kit/hooks/merge-word/test.sh). Here: the settings fragment that registers it, its
# metadata, the two docs that tell the owner and the agents a hook refuses the land command, and the changelog line.
# Text checks only: each one matches key tokens, not whole sentences, so any sensible wording passes.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
readonly HOOK_TIMEOUT=30
readonly PLAYTEST_STEP=8
cd "$src" || exit 1
k=kit
frag="$k/settings/claude/merge-word.json"; meta="$k/hooks/merge-word/meta.yaml"; run_sh="$k/hooks/merge-word/run.sh"
st="$k/docs/stages.md"; play="$k/skills/playtest/SKILL.md"

for f in "$frag" "$meta" "$run_sh" "$st" "$play"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

# --- The settings fragment: a PreToolUse hook on Bash, thirty seconds, running the hook through @KIT@ ---------------------------------------------
if jq -e . "$frag" >/dev/null 2>&1; then
  hit="$(jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select(.type == "command")
                 | select(.command | test("^bash @KIT@/hooks/merge-word/run\\.sh$")) | .timeout] | first // empty' "$frag")"
  [ "$hit" = "$HOOK_TIMEOUT" ] || { echo "  $frag: want a PreToolUse matcher Bash running 'bash @KIT@/hooks/merge-word/run.sh' with timeout $HOOK_TIMEOUT, got timeout '$hit'"; fails=$((fails+1)); }
  [ "$(jq -r '.hooks | keys | join(",")' "$frag")" = PreToolUse ] || { echo "  $frag: hooks has events besides PreToolUse"; fails=$((fails+1)); }
else
  echo "  $frag: missing or not valid JSON"; fails=$((fails+1))
fi

# --- meta.yaml: origin, licence, share: yes (docs/metadata.md) ---------------------------------------------------------------------------------
if [ -f "$meta" ]; then
  grep -Eq '^origin: *[^ ]' "$meta" || { echo "  $meta: no origin"; fails=$((fails+1)); }
  grep -Eq '^licence: *[^ ]' "$meta" || { echo "  $meta: no licence"; fails=$((fails+1)); }
  grep -Eq '^share: *yes *$' "$meta" || { echo "  $meta: share is not yes"; fails=$((fails+1)); }
else
  echo "  $meta does not exist"; fails=$((fails+1))
fi

# --- The docs say a hook refuses the land command until the owner has typed "merge" in this session ---------------------------------------------
gate="$(grep -F 'The land gate' "$st" | head -n 1)"
[ -n "$gate" ] || { echo "  $st: no 'The land gate' bullet"; fails=$((fails+1)); }
grep -qF 'merge-word' <<<"$gate" || { echo "  $st: the land gate bullet does not name merge-word"; fails=$((fails+1)); }
grep -Eiq 'refus' <<<"$gate" || { echo "  $st: the land gate bullet does not say the hook refuses the land command"; fails=$((fails+1)); }
grep -Eq '"merge"|`merge`' <<<"$gate" || { echo "  $st: the land gate bullet does not quote the word merge"; fails=$((fails+1)); }
grep -Eiq 'owner' <<<"$gate" || { echo "  $st: the land gate bullet does not say the owner types the word"; fails=$((fails+1)); }

step8="$(grep -E "^$PLAYTEST_STEP\\. " "$play" | head -n 1)"
[ -n "$step8" ] || { echo "  $play: no step 8"; fails=$((fails+1)); }
grep -qF 'merge-word' <<<"$step8" || { echo "  $play: step 8 does not name merge-word"; fails=$((fails+1)); }
grep -Eiq 'refus' <<<"$step8" || { echo "  $play: step 8 does not say the hook refuses the land command"; fails=$((fails+1)); }
grep -Eiq 'typed|types|says|said' <<<"$step8" || { echo "  $play: step 8 does not say the owner has typed the word"; fails=$((fails+1)); }

if [ "$fails" = 0 ]; then echo "merge-word-docs: all tests pass"; else echo "merge-word-docs: $fails failed"; fi
exit "$fails"
