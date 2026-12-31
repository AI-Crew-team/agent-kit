#!/usr/bin/env bash
# A feature over two repositories: the docs and skill text that must say how it works. Each check reads the one place that
# has to say it and looks for key tokens, not for whole sentences.
# shellcheck disable=SC2016
# reads: kit/docs
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly ADAPTER=kit/docs/project-adapter.md
readonly TAKEN_ARGS=2 GAP_SHORT=100 GAP=200 GAP_WIDE=300 GAP_WIDEST=400
readonly MACHINE=kit/docs/new-machine.md
readonly PLANNING=kit/skills/planning/SKILL.md
readonly SHIP=kit/docs/ship-workflow.md
readonly KIT_README=kit/README.md
readonly SECTION='Prerequisites in other repositories'

for f in kit/bin/host/related-repo kit/bin/gates/prerequisites; do
  [ -x "$f" ] || { echo "  $f: missing or not executable"; fails=$((fails+1)); }
done

needs() {   # needs LABEL TEXT TOKEN...: TEXT is not empty and holds every token
  local label="$1" text="$2" t; shift ${TAKEN_ARGS}
  [ -n "$text" ] || { echo "  $label: the place to check was not found"; fails=$((fails+1)); return; }
  for t in "$@"; do contains "$label" "$t" "$text"; done
}
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1" | tr -s ' \t'; }

needs "adapter: the repositories key" "$(grep '^| `repositories`' "$ADAPTER")" host/owner/repo related-repo
needs "new machine: where a repository lies" "$(grep -F 'settings.json` |' "$MACHINE")" repository_paths
needs "new machine: the folder used without an entry" "$(grep -F repository_paths "$MACHINE")" '../<name>'

P="$(flat "$PLANNING")"
needs "planning" "$P" "$SECTION" 'Needed by:' 'After:'
has "planning: shown at the checkpoint" "checkpoint[^|]{0,${GAP_WIDE}}prerequisite|prerequisite[^|]{0,${GAP_WIDE}}checkpoint" "$P"

S="$(flat "$SHIP")"
needs "ship workflow" "$S" "$SECTION" 'kit-bin/gates/prerequisites'
has "ship: the typed command covers those pairs and the feature" "covers[^.]{0,${GAP}}(pairs|prerequisites)" "$S"
has "ship: nothing else in the other repository" 'nothing else in the other repositor' "$S"
has "ship: each in its own repository" "prerequisite[^|]{0,${GAP_WIDEST}}its own (repository|adapter)" "$S"
has "ship: merged before the next starts to merge" 'before the next' "$S"
has "ship: approve-ship holds them and names the merge order" "approve-ship[^|]{0,${GAP_WIDEST}}merge order" "$S"
has "ship: says when the feature stands on unmerged code" 'unmerged' "$S"
has "ship: a rerun skips a landed one" "skips?[^.]{0,${GAP_SHORT}}landed" "$S"

needs "kit README folder map" "$(cat "$KIT_README")" related-repo '`prerequisites`'
needs "changelog" "$(cat CHANGELOG.md)" related-repo prerequisite

[ "$fails" -eq 0 ] && echo "two-repositories-docs: all tests pass"
exit "$fails"
