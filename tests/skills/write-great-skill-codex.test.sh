#!/usr/bin/env bash
# write-great-skill gives Codex its own line: a new folder under
# $CODEX_HOME/skills, never a linked kit skill, agents/openai.yaml for a typed-only skill, step 7 skipped.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly SKILL="kit/skills/write-great-skill/SKILL.md"
readonly STEPS_HEADING="## Steps"
readonly CODEX_LINE_WANTS=(CODEX_HOME "skills/<name>" openai.yaml "allow_implicit_invocation: false" disable-model-invocation "step 7")

# The Codex line: the paragraph under "## Steps" that names Codex.
codex_line="$(awk -v h="$STEPS_HEADING" '$0 == h {s=1; next} s && /^1\./ {exit} s && /Codex/' "$SKILL")"
[ -n "$codex_line" ] || { echo "  no line about Codex under $STEPS_HEADING"; fails=$((fails+1)); }
for want in "${CODEX_LINE_WANTS[@]}"; do
  grep -qF -- "$want" <<<"$codex_line" || { echo "  Codex line lacks: $want"; fails=$((fails+1)); }
done
exit "$((fails > 0))"
