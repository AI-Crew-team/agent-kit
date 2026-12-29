#!/usr/bin/env bash
# Grok gets every kit skill Codex gets, and a skill that tells Codex where its config folder is also tells Grok.
# Runs against the real kit.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1

# fm FILE: the frontmatter. lists FRONTMATTER TOOL: its tools line names TOOL.
fm() { awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f' "$1"; }
lists() { grep -Eq "^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?$2([, ][^]]*)?\]" <<<"$1"; }

n_codex=0
for f in kit/skills/*/SKILL.md; do
  name="$(basename "$(dirname "$f")")"; front="$(fm "$f")"
  if lists "$front" codex; then
    n_codex=$((n_codex+1))
    lists "$front" grok || { echo "  $name: tagged codex but not grok"; fails=$((fails+1)); }
  fi
  if grep -qF 'CODEX_HOME:-' "$f" && ! grep -qF 'GROK_HOME:-' "$f"; then
    echo "  $name: names the Codex config folder but not Grok's"; fails=$((fails+1))
  fi
done
[ "$n_codex" -gt 0 ] || { echo "  the scan found no skill tagged codex: it is broken"; fails=$((fails+1)); }

# A flow skill that starts the loop says that Grok has no loop provider.
for name in planning build release playtest; do
  grep -q '^## Grok' "kit/skills/$name/SKILL.md" || { echo "  $name: no '## Grok' section"; fails=$((fails+1)); }
done
for name in planning build playtest; do
  awk '/^## Grok/{f=1; next} f && /^## /{exit} f' "kit/skills/$name/SKILL.md" | grep -qF 'no Grok provider' \
    || { echo "  $name: the Grok section does not say the loop has no Grok provider"; fails=$((fails+1)); }
done
echo "  scanned $n_codex skills tagged codex"
exit "$((fails > 0))"
