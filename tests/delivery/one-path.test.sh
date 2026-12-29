#!/usr/bin/env bash
# The delivery flow has one path for every project: the moments build-started to released, ending in the kit's /release.
# No second flow for a project without `environments`, no `kind` that changes the rules, no project-own release, no
# fallback for a required key (tracker and code host included), one adapter template, and only /release archives. Reads the kit's docs only.
source "$(dirname "$0")/../lib/lib.sh"
k="$src/kit"

# --- no doc or skill forks the flow ----------------------------------------------------------------------------------
pat='without `?environments`?|no `environments`|has no `environments`|`kind`|kind (app|service|library|docs)|library or docs|app or service|for every kind|any kind|the `release` key|without a `land` key|no `preview` key|own release|without (a tracker|that key|`tracker|`code_host)|is no tracker|\(no tracker|tracker is optional|Both are optional|git commands for the owner|status\.md` fallback'
hits="$(cd "$src" && grep -rnIiE -- "$pat" kit/docs kit/skills kit/agents kit/templates kit/README.md \
  | grep -vE '^kit/docs/vetting-log.md|^kit/skills/playtest/(references|scripts)/' | cut -c1-140 || true)"
[ -z "$hits" ] || { echo "  the flow still forks:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }

# --- one adapter template, with the required keys and no kind or release key -----------------------------------------
t="$k/templates/project/agent-kit.json"
[ -f "$t" ] && jq -e . "$t" >/dev/null 2>&1 || { echo "  templates/project/agent-kit.json is missing or not JSON"; fails=$((fails+1)); }
for old in agent-kit.app.json agent-kit.library.json; do
  [ ! -e "$k/templates/project/$old" ] || { echo "  templates/project/$old still exists: one template only"; fails=$((fails+1)); }
done
if [ -f "$t" ]; then
  for key in check test_paths environments preview land smoke smoke_prod e2e runtime_paths tracker code_host; do
    [ "$(jq --arg k "$key" 'has($k)' "$t")" = true ] || { echo "  agent-kit.json template lacks $key"; fails=$((fails+1)); }
  done
  for key in writes show new size create_slice file_bug; do
    [ -n "$(jq -r --arg k "$key" '.tracker[$k] // empty' "$t")" ] || { echo "  agent-kit.json template lacks tracker.$key"; fails=$((fails+1)); }
  done
  [ "$(jq '.tracker | has("moments")' "$t")" = true ] || { echo "  agent-kit.json template lacks tracker.moments"; fails=$((fails+1)); }
  for key in set_status release_items; do
    [ "$(jq --arg k "$key" '.tracker | has($k)' "$t")" = false ] || { echo "  agent-kit.json template still has tracker.$key"; fails=$((fails+1)); }
  done
  for key in open_item open merge revert; do
    [ -n "$(jq -r --arg k "$key" '.code_host[$k] // empty' "$t")" ] || { echo "  agent-kit.json template lacks code_host.$key"; fails=$((fails+1)); }
  done
  for key in kind release; do
    [ "$(jq --arg k "$key" 'has($k)' "$t")" = false ] || { echo "  agent-kit.json template still has $key"; fails=$((fails+1)); }
  done
fi

# --- every stage requires the same keys; only /release announces released and archives -----------------------------------------
sentence='Stop and name the key when any of `environments`, `preview`, `land`, `smoke`, `smoke_prod`, `e2e`, `runtime_paths`, a `tracker` key (`writes`, `show`, `new`, `create_slice`, `file_bug`, `moments`) or a `code_host` key (`open_item`, `open`, `merge`, `revert`) is missing.'
for s in planning build playtest release; do
  grep -qF -- "$sentence" "$k/skills/$s/SKILL.md" ||
    { echo "  $s/SKILL.md does not carry the required-keys sentence word for word"; fails=$((fails+1)); }
done
grep -qF 'kit-bin/landing/handoff-archive --apply' "$k/skills/release/SKILL.md" || { echo "  release/SKILL.md does not archive"; fails=$((fails+1)); }
for s in build playtest; do
  ! grep -qF 'handoff-archive' "$k/skills/$s/SKILL.md" || { echo "  $s/SKILL.md still archives: only /release does"; fails=$((fails+1)); }
  ! grep -qE 'set (it|them) to `done`' "$k/skills/$s/SKILL.md" || { echo "  $s/SKILL.md still sets done: only /release does"; fails=$((fails+1)); }
done
for s in planning build playtest; do
  ! grep -qE 'kit-bin/stages/tracker-moment( --run)? released' "$k/skills/$s/SKILL.md" || { echo "  $s/SKILL.md announces released: only /release does"; fails=$((fails+1)); }
done

[ "$fails" -eq 0 ] || exit 1
exit 0
