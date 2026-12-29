#!/usr/bin/env bash
# Every check runs on dev before `release-checked` is announced; `released` is the last moment. Lines the playtest could not try
# (`## Left for the release`) are tried on dev at /release step 4. Only a line Playwright cannot reach even there goes
# under `## After release (exception)`, and only those are checked after `released`. A failed one is a new Bug; the item
# stays released (the stages announce moments and name no status). Reads the kit's docs only.
# Also the CHANGELOG convention (kit/project-checks/README.md): the release that adds project-checks/tracker-moments.sh has a
# `By hand:` line naming it.
source "$(dirname "$0")/../lib/lib.sh"
readonly STEP_TRY_LEFT=4
readonly STEP_ANNOUNCE=5
readonly STEP_ROLLBACK=9
readonly STEP_LAST=10
readonly GAP_SLICES=60
k="$src/kit"
r="$k/skills/release/SKILL.md"
ex='## After release (exception)'
need() { grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} lacks '$2'"; fails=$((fails+1)); }; }
matches() { grep -Eq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }   # matches LABEL ERE TEXT
step() { awk -v n="$1" '/^## Steps/ { on = 1 } on && $0 ~ "^" n "\\. " { print; exit }' "$r"; }

# --- no doc sends a Left for the release line to production ----------------------------------------------------------
hits="$(cd "$src" && grep -rnIF 'Left for the release' kit/docs kit/skills kit/agents | grep -i 'in production' | cut -c1-140 || true)"
[ -z "$hits" ] || { echo "  a Left for the release line is still a check in production:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }

# --- /release: step 4 tries the left lines on dev, before ready-for-release; step 10 lists only the exception ---------
s4="$(step "$STEP_TRY_LEFT")"; s5="$(step "$STEP_ANNOUNCE")"; s9="$(step "$STEP_ROLLBACK")"; s10="$(step "$STEP_LAST")"
contains "release step 4 gives the tester the Left for the release lines" 'Left for the release' "$s4"
contains "release step 4 starts the desktop dev build with a CDP port" 'CDP' "$s4"
contains "release step 4 writes unreachable lines to the exception" "$ex" "$s4"
contains "release step 5 announces release-checked after the tests" 'kit-bin/stages/tracker-moment release-checked' "$s5"
contains "release step 9 announces sent-back after a failed production smoke" 'sent-back' "$s9"
contains "release step 10 lists the exception lines" "$ex" "$s10"
lacks "release step 10 no longer lists every Left for the release line" 'Left for the release' "$s10"
contains "release step 10: a failed exception check is a new Bug" 'new Bug' "$s10"
matches "release step 10: the item stays released" 'stays (`done`|released)' "$s10"
# Status drift: the check runs before step 1 and after step 10; step 10 moves slices before their item.
s1="$(step 1)"
contains "release step 1 runs tracker.check first" 'tracker.check' "$s1"
contains "release step 10 announces released" 'kit-bin/stages/tracker-moment released' "$s10"
matches "release step 10 moves the slices first" 'slices.{0,'"$GAP_SLICES"'}first, then (the|their) item' "$s10"
contains "release step 10 runs tracker.check again" 'tracker.check' "$s10"
contains "release step 10: the check must print nothing" 'must print nothing' "$s10"
need "stages.md step 1 runs tracker.check" 'Run `tracker.check` when the project has it' "$k/docs/stages.md"
sd10="$(grep -E "^$STEP_LAST\\. " "$k/docs/stages.md" | head -n 1)"
contains "stages.md step 10 announces released" '`released`' "$sd10"
matches "stages.md step 10 moves slices first" 'slices.{0,'"$GAP_SLICES"'}(first, )?then (the|their) items?' "$sd10"
need "release stop block names the exception" 'After release (exception)' "$r"

# --- the other docs agree --------------------------------------------------------------------------------------------
for f in agents/manual-tester.md docs/stages.md docs/playwright.md docs/project-adapter.md; do
  need "names the exception heading" "$ex" "$k/$f"
done
need "manual-tester never uses computer use" 'Never use computer use' "$k/agents/manual-tester.md"
matches "stages.md: the item stays released after a failed exception check" 'stays (`done`|released)' "$(cat "$k/docs/stages.md")"

# --- CHANGELOG convention: the release that adds the tracker-moments check asks for the manual step ---------------------------------------
tm="$k/project-checks/tracker-moments.sh"
[ -f "$tm" ] || { echo "  kit/project-checks/tracker-moments.sh does not exist"; fails=$((fails+1)); }
[ ! -f "$tm" ] || matches "tracker-moments.sh: line 2 is the changelog comment" '^# changelog: .' "$(sed -n 2p "$tm")"
[ "$fails" -eq 0 ] || exit 1
exit 0
