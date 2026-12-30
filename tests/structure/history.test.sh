#!/usr/bin/env bash
# The history check: against merge-base(base, HEAD) with today's settings. Moved and split piles are no growth; a new file in
# a growing pile is, and so is a rise of the total above the limit. Missing history is a note, or exit 2 in CI. And the run is
# quick on a large repository.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly FIVE=5 TEN=10 FOURTEEN=14 FIFTEEN=15 SIXTEEN=16 TWENTY=20 HALF=15 BIG=30
readonly LARGE_FOLDERS=200 LARGE_PER_FOLDER=12 LARGE_PILES=10 LARGE_LIMIT_SECONDS=10
readonly HOW_TO_FETCH='GIT_DEPTH|fetch-depth|--unshallow'
readonly OLD_PLACE=clients/apple NEW_PLACE=clients/macos
readonly MOVED_PILE=Sources/Planner/Tasks/domain MOVED_NAME=Sources/Planner/misc
readonly FLAT_SOURCE=src FLAT_PILE=src/api PART_PATH=web
readonly RENAMED_SOURCE=lib RENAMED_PILE=web/lib/api
readonly OLD_PILE=app/lib/api NEW_PART_PILE=web/lib/api NEW_PART_NEW_PILE=web/lib/store
readonly ONE_PART='{"parts":{"app":{"path":"app","profile":"vue"}}}'
readonly TWO_PARTS='{"parts":{"app":{"path":"app","profile":"vue"},"web":{"path":"web","profile":"vue"}}}'
readonly LEAVING_PILE=scripts/api ARRIVED_PILE=web/lib/api STAYING_PILE=scripts/tools OUTSIDE=scripts/spare
readonly PART_PILE=lib/store TWENTY_NINE=29
readonly WEB_PART='{"parts":{"web":{"path":"web","profile":"vue"}}}'
readonly WEB_AND_LIB='{"parts":{"web":{"path":"web","profile":"vue"},"lib":{"path":"lib","profile":"scripts"}}}'
# move FROM_DIR TO_DIR COUNT: the files f1.sh..f<COUNT>.sh, renamed FROM_DIR-<n>.sh
move() {
  local i; mkdir -p "$R/$2"
  for ((i = 1; i <= $3; i++)); do git -C "$R" mv "$1/f$i.sh" "$2/$1-$i.sh"; done
}
# adopted NAME DIR COUNT [DIR COUNT]: piles on main, baselined there, work on a branch
adopted() {
  new_repo "$1"; flat scripts; shift
  while [ $# -gt 0 ]; do files "$1" "$2" .sh; shift; shift; done
  commit piles
  run --update-baseline
  base_commit
}
# refuses LABEL: --update-baseline exits 1 and leaves the file
refuses() {
  cp "$R/$BASELINE_NAME" "$tmp/before"
  run --update-baseline
  exits "$1: update refuses" "$EXIT_FINDINGS"
  cmp -s "$tmp/before" "$R/$BASELINE_NAME" || fail "$1: a refused update changed the file"
}

adopted moved billing "$FIFTEEN"
git -C "$R" mv billing invoices
run
exits "moved pile before the update" "$EXIT_FINDINGS"
contains "moved pile: advice" --update-baseline "$all"
no_rule "moved pile is no growth" baseline-growth
run --update-baseline
exits "moved pile: update" "$EXIT_CLEAN"
is "moved pile: new entry" "$FIFTEEN" "$(entry folder-size invoices)"
is "moved pile: old entry gone" none "$(entry folder-size billing)"
run; clean "moved pile after the update"

adopted split billing "$BIG"
move billing invoices "$HALF"
run --update-baseline
exits "split pile: update" "$EXIT_CLEAN"
is "split pile: one half" "$HALF" "$(entry folder-size billing)"
is "split pile: other half" "$HALF" "$(entry folder-size invoices)"
run; clean "split pile after the update"

adopted one-over billing "$FIFTEEN" reports "$FOURTEEN"
move billing reports 1
run --update-baseline
exits "one file from pile to pile: update" "$EXIT_CLEAN"
is "the receiving pile" "$FIFTEEN" "$(entry folder-size reports)"
is "the giving pile" "$FOURTEEN" "$(entry folder-size billing)"
run; clean "one file from pile to pile after the update"

# moves must not raise the total above the limit
adopted excess billing "$FIFTEEN" reports "$TWENTY"
move billing reports "$TEN"
run
rule_says "moves that raise the total are growth" baseline-growth reports
refuses "raised total"

# a new file in a growing pile is growth, also among moved files
adopted mixed billing "$FIFTEEN" reports "$TWENTY"
move billing reports "$FIVE"
files reports 1 .sh new
stage
run
rule_says "moved and new files: the new one is named" baseline-growth new1.sh
refuses "moved and new files"
adopted loose billing "$FIFTEEN" drafts "$FIVE"
move drafts billing 1
run
rule_says "a file moved in from a folder that was no case counts as new" baseline-growth drafts-1.sh

adopted grown billing "$FIFTEEN"
files billing 1 .sh new
stage
run
exits "new file in a pile" "$EXIT_FINDINGS"
rule_says "new file in a pile is growth, and is named" baseline-growth billing new1.sh
refuses "new file in a pile"
contains "refusal names the pile" billing "$all"
write_baseline "$(violation folder-size billing "$SIXTEEN")"
run
exits "hand-raised count" "$EXIT_FINDINGS"
rule_says "a hand-raised count is growth" baseline-growth billing
commit grown
run
rule_says "committed on the branch, still growth" baseline-growth billing

# the base cannot be resolved, on a person's machine: the state check alone
for value in "" false 0; do
  CI="$value" run --base no-such-ref
  exits "no base, CI='$value': the state check passes" "$EXIT_CLEAN"
  contains "no base, CI='$value': a note" "$NOTE_PREFIX" "$all"
  no_rule "no base: no history finding" baseline-growth
done
for value in true 1; do
  CI="$value" run --base no-such-ref
  broken "no base, CI='$value'"
  grep -qE -- "$HOW_TO_FETCH" <<<"$err" || fail "CI='$value': does not say how to fetch the history: $err"
done
run --base no-such-ref --update-baseline
broken "no base: update refuses and asks for one" --base
drop_baseline
run --base no-such-ref --update-baseline
exits "no base and no file yet: update writes" "$EXIT_CLEAN"
is "the first file" "$SIXTEEN" "$(entry folder-size billing)"

# a shallow clone has no common commit with its base
commit settled
git -C "$R" clone -q --depth 1 --no-single-branch --branch work "file://$R" "$tmp/shallow" 2>/dev/null
R="$tmp/shallow"
run
exits "shallow clone on a person's machine" "$EXIT_CLEAN"
contains "shallow clone: a note" "$NOTE_PREFIX" "$all"
CI=true run
broken "shallow clone in CI"
grep -qE -- "$HOW_TO_FETCH" <<<"$err" || fail "shallow in CI: does not say how to fetch the history: $err"

# which base: --base, then the adapter's base, then origin/<dev branch>, then origin/main
adopted bases billing "$FIFTEEN"
files billing 1 .sh new
commit grown
git -C "$R" branch later
write_baseline "$(violation folder-size billing "$SIXTEEN")"
run; rule_says "no origin: the local main" baseline-growth billing
run --base later; clean "--base wins"
git -C "$R" remote add origin "$tmp/nowhere"
git -C "$R" update-ref refs/remotes/origin/main later
git -C "$R" update-ref refs/remotes/origin/dev main
run; clean "with an origin: origin/main"
settings '{"layout":{"profile":"scripts"},"environments":{"dev":{"branch":"dev"}}}'
run; rule_says "the dev branch of origin" baseline-growth billing
settings '{"base":"later","layout":{"profile":"scripts"},"environments":{"dev":{"branch":"dev"}}}'
run; clean "the adapter's base comes before the dev branch"

# the merge base, not the tip of the base branch
adopted fork billing "$FIFTEEN"
git -C "$R" checkout -q main
files billing 1 .sh new
commit "main grows"
git -C "$R" checkout -q work
files billing 1 .sh new
write_baseline "$(violation folder-size billing "$SIXTEEN")"
checked
rule_says "what the base branch added later does not count" baseline-growth billing

# a newly registered part brings its old cases without a complaint
new_repo registered; settings '{"parts":{"web":{"path":"web","profile":"vue"}}}'
put web/src/main.ts
files server/internal/tasks/domain "$FIFTEEN" .go
base_commit
write_baseline
settings '{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server","profile":"go-server"}}}'
checked --update-baseline
exits "a new part: update takes the old cases" "$EXIT_CLEAN"
is "a new part: the entry" "$FIFTEEN" "$(entry folder-size server/internal/tasks/domain)"
run; clean "a new part after the update"

# a whole part or root renamed, with its path in the settings, in one change keeps its old cases
part_at() { settings "{\"parts\":{\"client\":{\"path\":\"$1\",\"profile\":\"swift-macos\"}}}"; }
root_at() { settings "{\"layout\":{\"profile\":\"scripts\",\"roots\":[{\"path\":\"$1\",\"profile\":\"swift-macos\"}]}}"; }
for kind in part root; do
  new_repo "renamed-$kind"; "${kind}_at" "$OLD_PLACE"
  files "$OLD_PLACE/$MOVED_PILE" "$FIFTEEN" .swift
  put "$OLD_PLACE/$MOVED_NAME/Text.swift"
  commit piles
  run --update-baseline
  base_commit
  git -C "$R" mv "$OLD_PLACE" "$NEW_PLACE"
  "${kind}_at" "$NEW_PLACE"
  checked
  no_rule "renamed $kind is no growth" baseline-growth
  run --update-baseline
  exits "renamed $kind: update" "$EXIT_CLEAN"
  is "renamed $kind: the pile's entry" "$FIFTEEN" "$(entry folder-size "$NEW_PLACE/$MOVED_PILE")"
  is "renamed $kind: the old entry is gone" none "$(entry folder-size "$OLD_PLACE/$MOVED_PILE")"
  is "renamed $kind: the folder name's entry" 1 "$(entry family-name "$NEW_PLACE/$MOVED_NAME")"
  run; clean "renamed $kind after the update"
  files "$NEW_PLACE/$MOVED_PILE" 1 .swift new
  checked
  rule_says "renamed $kind: a new file in a pile is growth" baseline-growth new1.swift
  refuses "renamed $kind with a new file"
done

# a flat repository moved unchanged into a part keeps its old cases: the root's old place is the top folder
new_repo into-part; flat vue
files "$FLAT_PILE" "$TWENTY" .ts
base_commit
run --update-baseline
commit adopted
git -C "$R" checkout -q main
git -C "$R" merge -q --ff-only work
git -C "$R" checkout -q work
mkdir -p "$R/$PART_PATH"
git -C "$R" mv "$FLAT_SOURCE" "$PART_PATH/$FLAT_SOURCE"
settings "{\"parts\":{\"web\":{\"path\":\"$PART_PATH\",\"profile\":\"vue\"}}}"
checked
no_rule "flat repository into a part is no growth" baseline-growth
run --update-baseline
exits "into a part: update" "$EXIT_CLEAN"
is "into a part: the pile's entry" "$TWENTY" "$(entry folder-size "$PART_PATH/$FLAT_PILE")"
is "into a part: the old entry is gone" none "$(entry folder-size "$FLAT_PILE")"
run; clean "into a part after the update"
files "$PART_PATH/$FLAT_PILE" 1 .ts new
checked
rule_says "into a part: a new file in the pile is growth" baseline-growth new1.ts
refuses "into a part with a new file"

# the same move with a folder renamed on the way: every file is an exact rename, so the pile stays old
# into_renamed NAME: a pile adopted in a flat repository, then moved into a new part under another folder name
into_renamed() {
  new_repo "$1"; flat vue
  files "$FLAT_PILE" "$FIFTEEN" .ts
  commit piles
  run --update-baseline
  base_commit
  mkdir -p "$R/$PART_PATH"
  git -C "$R" mv "$FLAT_SOURCE" "$PART_PATH/$RENAMED_SOURCE"
  settings "{\"parts\":{\"web\":{\"path\":\"$PART_PATH\",\"profile\":\"vue\"}}}"
}
into_renamed into-part-renamed
checked
no_rule "into a part with a renamed folder is no growth" baseline-growth
run --update-baseline
exits "into a part with a renamed folder: update" "$EXIT_CLEAN"
is "into a part with a renamed folder: the pile's entry" "$FIFTEEN" "$(entry folder-size "$RENAMED_PILE")"
is "into a part with a renamed folder: the old entry is gone" none "$(entry folder-size "$FLAT_PILE")"
run; clean "into a part with a renamed folder after the update"
into_renamed into-part-renamed-grown
files "$RENAMED_PILE" 1 .ts added
checked
rule_says "into a part with a renamed folder: a new file is growth" baseline-growth "$RENAMED_PILE" added1.ts
refuses "into a part with a renamed folder and a new file"

# a new part that took one file from a folder which stays: a new pile in it is new
new_repo part-with-one; settings "$ONE_PART"
files "$OLD_PILE" "$FIFTEEN" .ts
commit piles
run --update-baseline
base_commit
mkdir -p "$R/$NEW_PART_PILE"
git -C "$R" mv "$OLD_PILE/f1.ts" "$NEW_PART_PILE/f1.ts"
files "$NEW_PART_NEW_PILE" "$OVER" .ts added
settings "$TWO_PARTS"
checked
rule_says "a new pile in a new part with one moved file" baseline-growth "$NEW_PART_NEW_PILE" added1.ts
refuses "a new pile in a new part"

# what did not move into the new part stays where it was, also when a folder is renamed on the way
# beside_move NAME DIR COUNT: a pile under scripts/ and the pile DIR, adopted in a flat repository; the first one then
# moves into a new part under another folder name
beside_move() {
  new_repo "$1"; flat vue
  files "$LEAVING_PILE" "$FIFTEEN" .ts
  files "$2" "$3" .ts
  commit piles
  run --update-baseline
  base_commit
  mkdir -p "$R/$(dirname "$ARRIVED_PILE")"
  git -C "$R" mv "$LEAVING_PILE" "$ARRIVED_PILE"
}
# stays LABEL DIR COUNT: no growth, and both piles keep their entries
stays() {
  checked
  no_rule "$1: no growth" baseline-growth
  run --update-baseline
  exits "$1: update" "$EXIT_CLEAN"
  is "$1: the moved pile's entry" "$FIFTEEN" "$(entry folder-size "$ARRIVED_PILE")"
  is "$1: the other pile's entry" "$3" "$(entry folder-size "$2")"
}
beside_move file-out "$STAYING_PILE" "$FIFTEEN"
mkdir -p "$R/$OUTSIDE"
git -C "$R" mv "$STAYING_PILE/f1.ts" "$OUTSIDE/f1.ts"
files "$STAYING_PILE" 1 .ts added
settings "$WEB_PART"
stays "a file moved elsewhere from the same first folder" "$STAYING_PILE" "$FIFTEEN"
beside_move other-part "$PART_PILE" "$BIG"
git -C "$R" rm -q "$PART_PILE/f1.ts" "$PART_PILE/f2.ts"
files "$PART_PILE" 1 .ts added
settings "$WEB_AND_LIB"
stays "a pile in a part named like the new folder" "$PART_PILE" "$TWENTY_NINE"

# about 2,500 files, history comparison included
new_repo large; flat scripts
for ((d = 1; d <= LARGE_FOLDERS; d++)); do files "area$((d % LARGE_PILES))-x/n$d-x" "$LARGE_PER_FOLDER" .sh; done
for ((d = 1; d <= LARGE_PILES; d++)); do files "pile-$d-x" "$BIG" .sh; done
commit large
run --update-baseline
base_commit
git -C "$R" mv pile-1-x moved-x
began=$SECONDS
run
took=$((SECONDS - began))
exits "large repository: the moved pile is reported" "$EXIT_FINDINGS"
no_rule "large repository: no growth" baseline-growth
[ "$took" -le "$LARGE_LIMIT_SECONDS" ] || fail "large repository took ${took}s"
exit "$fails"
