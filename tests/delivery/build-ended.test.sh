#!/usr/bin/env bash
# kit/bin/gates/build-ended N: exit 1 when every slice of item N is reviewed `merge` but step 5 left no valid
# playtest-handoff.md; 0 while work is under way or the handoff is current; 2 on bad input. Fixture data is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly REVIEW_SECOND=2
readonly ITEM_LONE=10
readonly LONE_ISSUE_NUMBER=669
readonly PLAYTEST_STEP=5
readonly LONE_ISSUE_REF="#669"
readonly OPEN_FINDINGS_MANY=13
readonly ITEM_LANDED=11
readonly ITEM_AUTO=12
readonly ITEM_PLANNED=13
readonly ITEM_AUTO_LANDED=14
readonly ITEM_BIG=20
readonly ITEM_TINY=30
readonly ITEM_PLANNING=31
readonly ITEM_OLD=50
readonly ITEM_OLD_LANDED=51
readonly ITEM_OLD_BIG=52
readonly ITEM_TWO_FOLDERS=40
readonly ITEM_MISSING=99
readonly ITEM_CLEANED=16 ITEM_CLEANED_BARE=17 SHORT_SHA=12
readonly SLICE_A=14
readonly SLICE_B=15
readonly BIG_A=21
readonly BIG_B=22
readonly BIG_C=23
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ie="$src/kit/bin/gates/build-ended"

repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
git init -q -b develop "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
echo one >"$repo/f"; g add -A; g commit -q -m first; g branch feature/10-lone
feat="$repo/private/features"
run() { ( cd "${DIR:-$repo}" && "$ie" "$@" 2>&1 ); }
oneline() { [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }; }
review() { mkdir -p "$1"; printf '# Review\nfindings\nVerdict: %s\n' "$3" >"$1/review-$2.md"; }   # review DIR K VERDICT
brief() { mkdir -p "$1"; echo "# Brief" >"$1/brief.md"; }

# A lone item like #669: the files sit in the handoff folder itself.
lone="$feat/10-lone"; brief "$lone"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: brief, no review yet" 0 "$rc"
review "$lone" 1 "fix first"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: review asks for fixes" 0 "$rc"
review "$lone" "$REVIEW_SECOND" merge
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: reviewed merge, no handoff (the $LONE_ISSUE_REF case)" 1 "$rc"; oneline "$LONE_ISSUE_NUMBER case" "$out"
contains "669 case names step 5" "step $PLAYTEST_STEP" "$out"; contains "669 case names /playtest" "/playtest" "$out"
review "$lone" "$ITEM_LONE" "fix first"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: review-10 is newer than review-2" 0 "$rc"
rm "$lone/review-10.md"
printf 'Verdict: fix first\nlater text\nVerdict: merge\n' >"$lone/review-3.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: the last Verdict line counts" 1 "$rc"
touch "$lone/build-progress.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a resume file" 0 "$rc"
rm "$lone/build-progress.md"
printf 'Integration branch: feature/10-lone\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/10-lone)" >"$lone/playtest-handoff.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a current handoff" 0 "$rc"
printf 'Integration branch: feature/10-lone\nHead: %s\n' "$(g rev-parse feature/10-lone)" >"$lone/playtest-handoff.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a handoff that fails its check" 1 "$rc"; oneline "bad handoff" "$out"
contains "bad handoff says why" "Manual check" "$out"

# The item landed: /playtest wrote a ready playtest.md, and landing deleted the integration branch.
g branch feature/11-landed
landed="$feat/11-landed"; brief "$landed"; review "$landed" 1 merge
printf 'Integration branch: feature/11-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/11-landed)" >"$landed/playtest-handoff.md"
g branch -D -q feature/11-landed
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, no playtest.md yet" 1 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: not ready\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, verdict not ready" 1 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, verdict ready" 0 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready (owner accepted: docs only)\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, owner accepted" 0 "$rc"
printf 'Manual check: none (docs)\nHead: %s\n' "$(g rev-parse develop)" >"$landed/playtest-handoff.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "ready, but the handoff names no integration branch" 1 "$rc"
g branch feature/11-landed
printf 'Integration branch: feature/11-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/11-landed)" >"$landed/playtest-handoff.md"
echo two >"$repo/f"; g commit -q -am second; g branch -f feature/11-landed
out="$(run "$ITEM_LANDED")"; rc=$?; check "ready, but the branch exists and moved: not landed" 1 "$rc"
g reset -q --hard HEAD~1

# The autoloop's verdict forms. A slice left with open findings in the loop is `merge (autoloop: <n> open findings)`; it counts as `merge`.
g branch feature/12-auto
auto="$feat/12-auto"; brief "$auto"
for v in "merge (autoloop: 2 open findings)" "merge (autoloop: 0 open findings)" "merge (autoloop: $OPEN_FINDINGS_MANY open findings)" "merge (autoloop: 1 open findings)"; do
  review "$auto" 1 "$v"
  out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: '$v' counts as merge (reviewed, no handoff)" 1 "$rc"; oneline "autoloop merge: $v" "$out"
  contains "autoloop: '$v' names step 5" "step $PLAYTEST_STEP" "$out"
done
for v in "merge (autoloop: x open findings)" "merge (autoloop: )" "merge (autoloop:)" "merge (autoloop: two open findings)" "merge (autoloop: 2 open findings" "merge (autoloop: -1 open findings)" "merge (autoloop: 2.5 open findings)" "merge (autoloop 2 open findings)" "merge (Autoloop: 2 open findings)" "merge (owner: 2 open findings)" "merge autoloop: 2 open findings" "fix first (autoloop: 2 open findings)" "merged (autoloop: 2 open findings)"; do
  review "$auto" 1 "$v"
  out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: '$v' is not merge (work under way)" 0 "$rc"
done
review "$auto" 1 "merge (autoloop: 2 open findings)"; review "$auto" "$REVIEW_SECOND" "fix first"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: the highest review file counts (review-2 asks for fixes)" 0 "$rc"
review "$auto" "$REVIEW_SECOND" "merge"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: review-2 merge after an autoloop merge in review-1" 1 "$rc"
rm "$auto/review-2.md"; review "$auto" 1 "merge (autoloop: 2 open findings)"
printf 'Integration branch: feature/12-auto\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/12-auto)" >"$auto/playtest-handoff.md"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: reviewed with open findings, a current handoff" 0 "$rc"
# two slices (a build order of two): each is `merge` in one form or the other
mkdir -p "$feat/13-two"; planned="$feat/13-two"
printf 'Spec: approved\n\n## Build order\n- %s first\n- %s second, after %s\n' "$SLICE_A" "$SLICE_B" "$SLICE_A" >"$planned/planning-handoff.md"
brief "$planned/$SLICE_A"; review "$planned/$SLICE_A" 1 "merge (autoloop: 3 open findings)"
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: 1 of 2 slices reviewed" 0 "$rc"
brief "$planned/$SLICE_B"; review "$planned/$SLICE_B" 1 merge
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: both slices reviewed, one with open findings, no handoff" 1 "$rc"
review "$planned/$SLICE_B" 1 "merge (autoloop: x open findings)"
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: the second slice's verdict is malformed: work under way" 0 "$rc"

# The item landed after an autoloop acceptance: `ready (autoloop accepted: <reason>)` is as good as the owner's form.
g branch feature/14-auto-landed
al="$feat/14-auto-landed"; brief "$al"; review "$al" 1 "merge (autoloop: 2 open findings)"
printf 'Integration branch: feature/14-auto-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/14-auto-landed)" >"$al/playtest-handoff.md"
g branch -D -q feature/14-auto-landed
for v in "ready (autoloop accepted: two findings are listed below)" "ready (autoloop accepted: r)"; do
  printf '# Playtest\nsummary\n\nHead: %s\nVerdict: %s\n' "$(g rev-parse develop)" "$v" >"$al/playtest.md"
  out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: branch gone, '$v'" 0 "$rc"
done
for v in "ready (autoloop accepted: x" "ready (autoloop: x)" "not ready (autoloop accepted: x)" "ready (autoloop accepted x)"; do
  printf '# Playtest\nsummary\n\nHead: %s\nVerdict: %s\n' "$(g rev-parse develop)" "$v" >"$al/playtest.md"
  out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: branch gone, '$v' is not a landing" 1 "$rc"
done
g branch feature/14-auto-landed
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready (autoloop accepted: r)\n' "$(g rev-parse develop)" >"$al/playtest.md"
echo three >"$repo/f"; g commit -q -am third; g branch -f feature/14-auto-landed
out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: the branch exists and moved: not landed" 1 "$rc"
g reset -q --hard HEAD~1; g branch -D -q feature/14-auto-landed

# An item with slices and a build order.
big="$feat/20-big"; mkdir -p "$big"
printf 'Spec: approved\n\n## Build order\n- %s first (wave 1)\n- %s second, after %s\n- %s third, after %s\n\n## Notes\n- not a slice\n' "$BIG_A" "$BIG_B" "$BIG_A" "$BIG_C" "$BIG_B" >"$big/planning-handoff.md"
brief "$big/$BIG_A"; review "$big/$BIG_A" 1 merge
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: 1 of 3 started and reviewed" 0 "$rc"
brief "$big/$BIG_B"; review "$big/$BIG_B" 1 merge
brief "$big/$BIG_C"
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: the last one has no review yet" 0 "$rc"
review "$big/$BIG_C" 1 merge
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: all 3 reviewed, no handoff" 1 "$rc"
mkdir -p "$big/notes"; echo x >"$big/notes/x.md"
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: a folder without brief.md is not a slice" 1 "$rc"
brief "$feat/30-tiny"
out="$(run "$ITEM_TINY")"; rc=$?; check "tiny change without a review file" 0 "$rc"
mkdir -p "$feat/31-empty"
out="$(run "$ITEM_PLANNING")"; rc=$?; check "folder with no brief yet (still planning)" 0 "$rc"

# The output prefix and the item's command carry the new names.
rm -f "$lone/playtest-handoff.md" "$lone/build-progress.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: no handoff again" 1 "$rc"
contains "the line starts with the new script name and command" "build-ended: /build $ITEM_LONE is not finished" "$out"
lacks "no old script name" "implement-ended" "$out"; lacks "no old command" "/implement" "$out"; lacks "no old stage in the advice" "final-cut" "$out"

# The old file names are gone: a folder that holds only old names behaves as one with no handoff, no resume file, no build order.
g branch feature/50-old
old="$feat/50-old"; brief "$old"; review "$old" 1 merge
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: reviewed, no handoff" 1 "$rc"
touch "$old/implement-progress.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: implement-progress.md is no resume file any more" 1 "$rc"; oneline "old resume file" "$out"
contains "old names: the resume file is not read, the message names the new handoff" "playtest-handoff.md" "$out"
rm "$old/implement-progress.md"
printf 'Integration branch: feature/50-old\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/50-old)" >"$old/final-cut-handoff.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: a current final-cut-handoff.md is not found" 1 "$rc"; oneline "old handoff not found" "$out"
contains "old names: names the file that is missing" "playtest-handoff.md" "$out"; lacks "old names: never sends the owner to the old file" "final-cut-handoff" "$out"
# the new file decides, whatever the old file holds
printf 'Integration branch: feature/50-old\nHead: %s\n' "$(g rev-parse feature/50-old)" >"$old/playtest-handoff.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "both handoff names, the new one fails" 1 "$rc"; contains "both names: says why" "Manual check" "$out"
rm "$old/playtest-handoff.md" "$old/final-cut-handoff.md"
# landed with the old names only: final-cut.md is not a landing proof
g branch feature/51-old-landed
oldl="$feat/51-old-landed"; brief "$oldl"; review "$oldl" 1 merge
printf 'Integration branch: feature/51-old-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/51-old-landed)" >"$oldl/final-cut-handoff.md"
g branch -D -q feature/51-old-landed
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse develop)" >"$oldl/final-cut.md"
out="$(run "$ITEM_OLD_LANDED")"; rc=$?; check "old names: branch gone, final-cut.md says ready: not a landing" 1 "$rc"
# the build order in storyboard-handoff.md is not read: the two slices are not counted against it
oldb="$feat/52-old-big"; mkdir -p "$oldb"
printf 'Spec: approved\n\n## Build order\n- %s first\n- %s second\n' "$BIG_A" "$BIG_B" >"$oldb/storyboard-handoff.md"
brief "$oldb/$BIG_A"; review "$oldb/$BIG_A" 1 merge
out="$(run "$ITEM_OLD_BIG")"; rc=$?; check "old names: 1 of 2 slices reviewed, the old build order is not read" 1 "$rc"

# A folder cleaned when its item landed: item.md, maybe playtest.md, cleanup.md, and the handoff kept for its slices.
# The integration branch can still be there (a squash landing), so the kept handoff no longer passes its own check.
g branch feature/16-cleaned
for pair in "$ITEM_CLEANED:ready" "$ITEM_CLEANED_BARE:"; do
  id="${pair%%:*}"; verdict="${pair#*:}"; c="$feat/$id-cleaned"; mkdir -p "$c"
  echo "Title: cleaned" >"$c/item.md"
  [ -z "$verdict" ] || printf '# Playtest\n\nVerdict: %s\n' "$verdict" >"$c/playtest.md"
  printf 'Integration branch: feature/16-cleaned\nSlices: #%s\nHead: %s\n' "$SLICE_A" "$(g rev-parse feature/16-cleaned)" >"$c/playtest-handoff.md"
  g commit -q --allow-empty -m "feat: cleaned" -m "Refs: #$id"
  printf 'State: landed %s %s\n' "$(g rev-parse HEAD | cut -c1-"$SHORT_SHA")" "$(date +%s)" >"$c/cleanup.md"
  out="$(run "$id")"; rc=$?; check "a cleaned folder (verdict '${verdict:-none}')" 0 "$rc"
done

# Bad input.
out="$(run "$ITEM_MISSING")"; rc=$?; check "no folder" "$EXIT_USAGE" "$rc"
mkdir -p "$feat/40-a" "$feat/40-b"
out="$(run "$ITEM_TWO_FOLDERS")"; rc=$?; check "two folders" "$EXIT_USAGE" "$rc"
out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run "$ITEM_LONE")"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
out="$(run "#$ITEM_LONE")"; rc=$?; check "N given as #10" 1 "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/gates/build-ended N" "$out"

[ "$fails" = 0 ] && echo "build-ended: all tests pass"
exit "$fails"
