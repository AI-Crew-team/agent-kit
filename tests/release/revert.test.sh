#!/usr/bin/env bash
# kit/bin/outcomes/revert --item N | --release REF [--items N,M] [--dry-run]: the one command that reverts, and the only writer of
# `reverted` events. --item reverts an item's landing commit on the local dev branch; --release reverts a release merge
# commit on the production branch (through code_host.revert when the adapter has it) and records one event per item.
# Fixture repos, ids and the code_host stub are made up; nothing is pushed anywhere.
source "$(dirname "$0")/../lib/revert-lib.sh"
readonly EXIT_USAGE=2
readonly WANT_TWO_EVENTS=2
readonly WANT_ITEMS=2
readonly ITEM_LOGGED=2
readonly ITEM_UNLOGGED=3
readonly ITEM_LOG_WINS=4
readonly ITEM_FOREIGN=9
readonly ITEM_DATED=21
readonly ITEM_SAFE=31
readonly ITEM_TARGET=32
readonly ITEM_NEVER_LANDED=77
readonly ITEM_CONFLICT=41
readonly ITEM_CONFLICT_LATER=42
readonly ITEM_DRY_FIRST=51
readonly ITEM_DRY=52
readonly ITEM_RAW_REVERTED=61
readonly ITEM_RAW_LATER=62
readonly ITEM_REL_A=11
readonly ITEM_REL_B=12
readonly TITLE_BOX_COUNT=99
readonly SHA_UNKNOWN_SEED=5
readonly SHA_MIN=7
readonly SHA_MAX=40
readonly DATE_YEAR_DIGITS=4
readonly DATE_PART_DIGITS=2
need "$revert"; need "$outcome"

# A stub for code_host.revert: it records its argument and its working folder, prints a link, and fails when STUB_FAIL is 1.
stub="$tmp/stub-revert.sh"
cat >"$stub" <<'EOF'
#!/bin/sh
printf '%s\n' "$1" >>"$STUB_CALLS"
pwd -P >"$STUB_PWD"
[ "${STUB_FAIL:-0}" = 1 ] && { echo "stub: cannot open the change request" >&2; exit 1; }
echo "https://example.invalid/change-requests/7"
EOF
export STUB_CALLS="$tmp/stub.calls" STUB_PWD="$tmp/stub.pwd"
fresh() { mkdir -p "$(dirname "$log")"; : >"$log"; }   # an empty log: every section counts only its own events
trailer() { git -C "$1" log -1 --format='%(trailers:key=Reverts,valueonly,separator=%x2C)' "${2:-HEAD}" | tr -d '\n'; }   # trailer REPO [REF]

# ======================================================== --item: a merge landing, found through the log ============================
fresh; r="$tmp/r1"; mkrepo "$r"
land "$r" 1; land "$r" "$ITEM_LOGGED"; m2="$LANDED"; land "$r" "$ITEM_UNLOGGED"; m3="$LANDED"
git init -q --bare "$tmp/r1.origin"; git -C "$r" remote add origin "$tmp/r1.origin"; git -C "$r" push -q origin main develop
origin_before="$(git -C "$tmp/r1.origin" rev-parse develop)"
( cd "$r" && "$outcome" landed "$ITEM_LOGGED" --commit "$m2" --date 2026-11-02 >/dev/null 2>&1 )
before="$(head_of "$r")"
run "$r" "$revert" --item "$ITEM_LOGGED"; eq "--item $ITEM_LOGGED" 0 "$rc"
after="$(head_of "$r")"
eq "one new commit on the dev branch" "$before" "$(git -C "$r" rev-parse HEAD~1 2>/dev/null)"
eq "still on develop" develop "$(git -C "$r" rev-parse --abbrev-ref HEAD)"
eq "the item's work is gone" no "$([ -e "$r/file-$ITEM_LOGGED" ] && echo yes || echo no)"
eq "the other items stay" yes "$([ -e "$r/file-1" ] && [ -e "$r/file-$ITEM_UNLOGGED" ] && echo yes || echo no)"
eq "the new commit has the trailer Reverts: #2" "#$ITEM_LOGGED" "$(trailer "$r")"
contains "the commit says what it reverts (git's own line)" "This reverts commit $m2" "$(git -C "$r" log -1 --format=%B 2>/dev/null)"
eq "one reverted event" 1 "$(nevents '.event == "reverted"')"
ev="$(events '.event == "reverted"' | head -n 1)"
eq "event keys" '["commit","date","event","item","project","revert_commit","via"]' "$(jq -c 'keys' <<<"$ev" 2>/dev/null)"
eq "event item" "$ITEM_LOGGED" "$(jq -r '.item' <<<"$ev" 2>/dev/null)"
eq "event project" "$r" "$(jq -r '.project' <<<"$ev" 2>/dev/null)"
eq "event commit is the reverted landing commit" "$m2" "$(jq -r '.commit' <<<"$ev" 2>/dev/null)"
eq "event revert_commit is the new commit (full sha)" "$after" "$(jq -r '.revert_commit' <<<"$ev" 2>/dev/null)"
contains "event via" "kit-bin/outcomes/revert --item" "$(jq -r '.via' <<<"$ev" 2>/dev/null)"
matches "event date is a date" '^[0-9]{'"$DATE_YEAR_DIGITS"'}-[0-9]{'"$DATE_PART_DIGITS"'}-[0-9]{'"$DATE_PART_DIGITS"'}$' "$(jq -r '.date' <<<"$ev" 2>/dev/null)"
eq "it never pushes" "$origin_before" "$(git -C "$tmp/r1.origin" rev-parse develop)"

# ======================================================== --item: no landed event, so landed-refs finds the landing ==================
run "$r" "$revert" --item "#$ITEM_UNLOGGED"; eq "--item #3 (no landed event, leading #)" 0 "$rc"
eq "item $ITEM_UNLOGGED's work is gone" no "$([ -e "$r/file-$ITEM_UNLOGGED" ] && echo yes || echo no)"
eq "item $ITEM_UNLOGGED's event commit is the commit landed-refs finds" "$m3" "$(events '.item == "'"$ITEM_UNLOGGED"'" and .event == "reverted"' | jq -r '.commit' | head -n 1)"
eq "item $ITEM_UNLOGGED's trailer" "#$ITEM_UNLOGGED" "$(trailer "$r")"

# ======================================================== --item: the log's commit wins, a one-parent landing, another project's event ignored ====
fresh; r2="$tmp/r2"; mkrepo "$r2"
land "$r2" "$ITEM_LOG_WINS" squash; s4="$LANDED"
land "$r2" "$ITEM_FOREIGN" squash; s9="$LANDED"
land "$r2" "${ITEM_LOG_WINS}b" squash                       # a later commit that lists item 4b only
git -C "$r2" commit -q --amend -m "Later commit" -m "Refs: #$ITEM_LOG_WINS"   # landed-refs 4 now finds this one first
( cd "$r2" && "$outcome" landed "$ITEM_LOG_WINS" --commit "$s4" --date 2026-11-02 >/dev/null 2>&1 )
seed /some/other/project "$ITEM_FOREIGN" landed 2026-11-02 "$(sha40 "$ITEM_FOREIGN")"
run "$r2" "$revert" --item "$ITEM_LOG_WINS"; eq "--item $ITEM_LOG_WINS (log says $s4, landed-refs says another)" 0 "$rc"
eq "the logged landing commit is the one reverted" "$s4" "$(events '.item == "'"$ITEM_LOG_WINS"'" and .event == "reverted"' | jq -r '.commit' | head -n 1)"
eq "a one-parent landing reverts without -m" no "$([ -e "$r2/file-$ITEM_LOG_WINS" ] && echo yes || echo no)"
run "$r2" "$revert" --item "$ITEM_FOREIGN"; eq "--item $ITEM_FOREIGN (another project's landed event is not used)" 0 "$rc"
eq "item 9 reverted at its own landing, not the foreign commit" "$s9" "$(events '.item == "'"$ITEM_FOREIGN"'" and .event == "reverted"' | jq -r '.commit' | head -n 1)"

# ======================================================== --item: a squash landing behind a merge commit ===========================================
# A host that merges with a merge commit on top of the squash: the dev line holds the merge; the squash commit with `Refs:` and the
# task id suffix is its second parent. --item reverts the squash commit's change on the dev branch.
readonly ITEM_BEHIND_MERGE=81
readonly ITEM_AFTER_MERGE=82
fresh; r2m="$tmp/r2m"; mkrepo "$r2m"
git -C "$r2m" checkout -q -b "chore/$ITEM_BEHIND_MERGE-x" develop
echo "$ITEM_BEHIND_MERGE" >"$r2m/file-$ITEM_BEHIND_MERGE"; git -C "$r2m" add -A
git -C "$r2m" commit -q -m "feat: item $ITEM_BEHIND_MERGE (#$ITEM_BEHIND_MERGE)" -m "Refs: #$ITEM_BEHIND_MERGE"
sq81="$(git -C "$r2m" rev-parse HEAD)"
git -C "$r2m" checkout -q develop; git -C "$r2m" merge -q --no-ff -m "Merge branch 'chore/$ITEM_BEHIND_MERGE-x' into 'develop'" "chore/$ITEM_BEHIND_MERGE-x"
land "$r2m" "$ITEM_AFTER_MERGE" squash
before="$(head_of "$r2m")"
run "$r2m" "$revert" --item "$ITEM_BEHIND_MERGE"; eq "--item $ITEM_BEHIND_MERGE, the landing is a squash behind a merge commit" 0 "$rc"
eq "one new commit on the dev branch" "$before" "$(git -C "$r2m" rev-parse HEAD~1 2>/dev/null)"
eq "the squash commit's change is reverted" no "$([ -e "$r2m/file-$ITEM_BEHIND_MERGE" ] && echo yes || echo no)"
eq "the later landing stays" yes "$([ -e "$r2m/file-$ITEM_AFTER_MERGE" ] && echo yes || echo no)"
eq "the event names the squash commit" "$sq81" "$(events '.item == "'"$ITEM_BEHIND_MERGE"'" and .event == "reverted"' | jq -r '.commit' | head -n 1)"
eq "the trailer Reverts" "#$ITEM_BEHIND_MERGE" "$(trailer "$r2m")"

# ======================================================== --item: --date ====================================================================
fresh; r3="$tmp/r3"; mkrepo "$r3"; land "$r3" "$ITEM_DATED"
run "$r3" "$revert" --item "$ITEM_DATED" --date 2026-03-15; eq "--item with --date" 0 "$rc"
eq "the reverted event is dated --date" 2026-03-15 "$(events '.item == "'"$ITEM_DATED"'" and .event == "reverted"' | jq -r '.date' | head -n 1)"

# ======================================================== --item: refusals write nothing ==========================================================
fresh; r4="$tmp/r4"; mkrepo "$r4"; land "$r4" "$ITEM_SAFE"; land "$r4" "$ITEM_TARGET"; h4="$(head_of "$r4")"; m4="$(git -C "$r4" rev-parse main)"
n="$(nevents)"
run "$r4" "$revert" --item "$ITEM_NEVER_LANDED"; refused "an item that never landed"
eq "an item that never landed: no event" "$n" "$(nevents)"; eq "an item that never landed: no commit" "$h4" "$(head_of "$r4")"
echo dirty >>"$r4/file-$ITEM_SAFE"
run "$r4" "$revert" --item "$ITEM_TARGET"; refused "a dirty tree"
eq "a dirty tree: no event" "$n" "$(nevents)"; eq "a dirty tree: no commit" "$h4" "$(head_of "$r4")"
git -C "$r4" checkout -q -- file-$ITEM_SAFE
git -C "$r4" checkout -q main
run "$r4" "$revert" --item "$ITEM_TARGET"; refused "not on the dev branch"
eq "not on the dev branch: no event" "$n" "$(nevents)"; eq "not on the dev branch: main untouched" "$m4" "$(git -C "$r4" rev-parse main)"
eq "not on the dev branch: develop untouched" "$h4" "$(git -C "$r4" rev-parse develop)"
git -C "$r4" checkout -q develop

# ======================================================== --item: a conflict is left for the owner ===========================================
fresh; r5="$tmp/r5"; mkrepo "$r5"
printf 'line one\n' >"$r5/shared.txt"; git -C "$r5" add -A; git -C "$r5" commit -q -m "Add the shared file"
git -C "$r5" checkout -q -b feature/$ITEM_CONFLICT develop; printf 'line one changed by %s\n' "$ITEM_CONFLICT" >"$r5/shared.txt"; git -C "$r5" commit -q -am "Work on $ITEM_CONFLICT"
git -C "$r5" checkout -q develop; git -C "$r5" merge -q --no-ff -m "Merge feature/$ITEM_CONFLICT" -m "Refs: #$ITEM_CONFLICT" feature/$ITEM_CONFLICT
git -C "$r5" checkout -q -b feature/$ITEM_CONFLICT_LATER develop; printf 'line one changed again by %s\n' "$ITEM_CONFLICT_LATER" >"$r5/shared.txt"; git -C "$r5" commit -q -am "Work on $ITEM_CONFLICT_LATER"
git -C "$r5" checkout -q develop; git -C "$r5" merge -q --no-ff -m "Merge feature/$ITEM_CONFLICT_LATER" -m "Refs: #$ITEM_CONFLICT_LATER" feature/$ITEM_CONFLICT_LATER
h5="$(head_of "$r5")"; n="$(nevents)"
run "$r5" "$revert" --item "$ITEM_CONFLICT"; eq "--item $ITEM_CONFLICT conflicts" 1 "$rc"
eq "a conflict leaves the revert in progress" yes "$(git -C "$r5" rev-parse -q --verify REVERT_HEAD >/dev/null 2>&1 && echo yes || echo no)"
eq "a conflict makes no commit" "$h5" "$(head_of "$r5")"
eq "a conflict writes no event" "$n" "$(nevents)"
matches "a real conflict says it has conflicts" 'has conflicts' "$out"
git -C "$r5" revert --abort >/dev/null 2>&1

# ======================================================== --item: git revert fails with no conflict in progress ===========================================
# Item 61's landing commit was already reverted by a raw `git revert`: the second revert has nothing to commit and leaves no REVERT_HEAD.
fresh; r5b="$tmp/r5b"; mkrepo "$r5b"; land "$r5b" "$ITEM_RAW_REVERTED" squash; l61="$LANDED"; land "$r5b" "$ITEM_RAW_LATER" squash
git -C "$r5b" revert --no-edit "$l61" >/dev/null 2>&1
h5b="$(head_of "$r5b")"; n="$(nevents)"
run "$r5b" "$revert" --item "$ITEM_RAW_REVERTED"; eq "--item $ITEM_RAW_REVERTED after a raw git revert" 1 "$rc"
eq "no conflict is in progress" no "$(git -C "$r5b" rev-parse -q --verify REVERT_HEAD >/dev/null 2>&1 && echo yes || echo no)"
contains "the message says git revert failed" "git revert failed" "$out"
lacks "the message does not claim conflicts" "has conflicts" "$out"
eq "no commit" "$h5b" "$(head_of "$r5b")"
eq "no event" "$n" "$(nevents)"

# ======================================================== --item: --dry-run ====================================================================
fresh; r6="$tmp/r6"; mkrepo "$r6"; land "$r6" "$ITEM_DRY_FIRST"; land "$r6" "$ITEM_DRY"; h6="$(head_of "$r6")"; n="$(nevents)"
run "$r6" "$revert" --item "$ITEM_DRY" --dry-run; eq "--item --dry-run" 0 "$rc"
[ -n "$out" ] || { echo "  --item --dry-run prints nothing"; fails=$((fails+1)); }
eq "dry run: no commit" "$h6" "$(head_of "$r6")"
eq "dry run: the work is still there" yes "$([ -e "$r6/file-$ITEM_DRY" ] && echo yes || echo no)"
eq "dry run: no revert in progress" no "$(git -C "$r6" rev-parse -q --verify REVERT_HEAD >/dev/null 2>&1 && echo yes || echo no)"
eq "dry run: no event" "$n" "$(nevents)"
eq "dry run: a clean tree" "" "$(git -C "$r6" status --porcelain)"

# ======================================================== --item: the same event is not written twice ===========================================
# Item 52 reverted through the command once; asking again must not add a second event for the same commit.
run "$r6" "$revert" --item "$ITEM_DRY"; eq "--item $ITEM_DRY first time" 0 "$rc"
eq "one event" 1 "$(nevents '.item == "'"$ITEM_DRY"'" and .event == "reverted"')"
run "$r6" "$revert" --item "$ITEM_DRY"
eq "asking again: still one event for the same commit" 1 "$(nevents '.item == "'"$ITEM_DRY"'" and .event == "reverted"')"
# The log goes on with other items: the item is still known as reverted.
seed /some/other/project "$ITEM_FOREIGN" landed 2026-11-02 "$(sha40 "$ITEM_FOREIGN")"
h6="$(head_of "$r6")"
run "$r6" "$revert" --item "$ITEM_DRY"; eq "asking again with later lines in the log" 0 "$rc"
contains "asking again with later lines: says it is recorded" "already recorded as reverted" "$out"
eq "asking again with later lines: no commit" "$h6" "$(head_of "$r6")"
eq "asking again with later lines: still one event" 1 "$(nevents '.item == "'"$ITEM_DRY"'" and .event == "reverted"')"
git -C "$r6" revert --abort >/dev/null 2>&1 || true

# ======================================================== --release: a merge commit holding two items ===============================================
fresh; r7="$tmp/r7"; mkrepo "$r7"
mkdir -p "$r7/private/features/$ITEM_REL_A-search" "$r7/private/features/$ITEM_REL_B-login"
printf 'Title: Add %s search boxes\n' "$TITLE_BOX_COUNT" >"$r7/private/features/$ITEM_REL_A-search/item.md"      # a title with digits in it
land "$r7" "$ITEM_REL_A"; land "$r7" "$ITEM_REL_B"; release "$r7"; git -C "$r7" checkout -q main
before="$(head_of "$r7")"; short="$(git -C "$r7" rev-parse --short "$REL")"
run "$r7" "$revert" --release "$REL"; eq "--release (merge commit, no code_host.revert)" 0 "$rc"
after="$(head_of "$r7")"
eq "one new commit on main, on top of the release" "$before" "$(git -C "$r7" rev-parse HEAD~1 2>/dev/null)"
eq "still on main" main "$(git -C "$r7" rev-parse --abbrev-ref HEAD)"
eq "both items' work is gone from main" no "$([ -e "$r7/file-$ITEM_REL_A" ] || [ -e "$r7/file-$ITEM_REL_B" ] && echo yes || echo no)"
eq "the trailer lists both items, in landing order" "#$ITEM_REL_A, #$ITEM_REL_B" "$(trailer "$r7")"
matches "the summary line" "^release revert: [0-9a-f]{$SHA_MIN,$SHA_MAX} \\($WANT_ITEMS items: $ITEM_REL_A, $ITEM_REL_B\\)\$" "$out"
sha_in_line="$(sed -n 's/^release revert: \([0-9a-f]*\) .*/\1/p' <<<"$out" | head -n 1)"
case "$REL" in "$sha_in_line"*) ;; *) echo "  the summary line's short sha '$sha_in_line' is not a prefix of the release commit $REL"; fails=$((fails+1)) ;; esac
[ -n "$sha_in_line" ] || { echo "  the summary line has no sha (wanted a prefix of $short)"; fails=$((fails+1)); }
eq "two reverted events" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted"')"
eq "one per item" "$ITEM_REL_A $ITEM_REL_B" "$(events '.event == "reverted"' | jq -r '.item' | sort -n | tr '\n' ' ' | sed 's/ $//')"
eq "each event's commit is the release commit" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .commit == \"$REL\"")"
eq "each event's release is the release commit" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .release == \"$REL\"")"
eq "each event's revert_commit is the new commit" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .revert_commit == \"$after\"")"
eq "each event's project" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .project == \"$r7\"")"
eq "via names the command, not code_host.revert" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted" and (.via | test("kit-bin/outcomes/revert")) and (.via != "code_host.revert")')"
eq "event keys" '["commit","date","event","item","project","release","revert_commit","via"]' "$(events '.item == "'"$ITEM_REL_A"'"' | jq -c 'keys' | head -n 1)"

# --release with the same release again: no second pair of events
n="$(nevents '.event == "reverted"')"
run "$r7" "$revert" --release "$REL"
eq "the same release again writes no second pair" "$n" "$(nevents '.event == "reverted"')"
git -C "$r7" revert --abort >/dev/null 2>&1 || true
git -C "$r7" reset -q --hard "$after"

# --release with --items: only the named items are recorded; REF as a short sha and as a branch name
fresh; r8="$tmp/r8"; mkrepo "$r8"; land "$r8" "$ITEM_REL_A"; land "$r8" "$ITEM_REL_B"; release "$r8"; git -C "$r8" checkout -q main
run "$r8" "$revert" --release "$(git -C "$r8" rev-parse --short "$REL")" --items "$ITEM_REL_B"; eq "--release (short sha) --items $ITEM_REL_B" 0 "$rc"
eq "--items $ITEM_REL_B: one event" 1 "$(nevents '.event == "reverted"')"
eq "--items $ITEM_REL_B: it is item $ITEM_REL_B" "$ITEM_REL_B" "$(events '.event == "reverted"' | jq -r '.item' | head -n 1)"
eq "the event holds the full release sha, not the short one" "$REL" "$(events '.event == "reverted"' | jq -r '.release' | head -n 1)"
eq "--items $ITEM_REL_B: the trailer" "#$ITEM_REL_B" "$(trailer "$r8")"

# --release on a squash-merged release (one parent): --items is required
fresh; r9="$tmp/r9"; mkrepo "$r9"; land "$r9" "$ITEM_REL_A"; land "$r9" "$ITEM_REL_B"; release_squash "$r9"; git -C "$r9" checkout -q main
h9="$(head_of "$r9")"; n="$(nevents)"
run "$r9" "$revert" --release "$REL"; eq "--release with one parent, no --items" "$EXIT_USAGE" "$rc"
contains "it says how to name the items" "pass --items N,M to name them" "$out"
eq "no commit, no event" "$h9 $n" "$(head_of "$r9") $(nevents)"
run "$r9" "$revert" --release "$REL" --items "$ITEM_REL_A,$ITEM_REL_B"; eq "--release with one parent and --items" 0 "$rc"
eq "the squash release is reverted" no "$([ -e "$r9/file-$ITEM_REL_A" ] || [ -e "$r9/file-$ITEM_REL_B" ] && echo yes || echo no)"
eq "two events" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted"')"
eq "each carries the release sha" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .release == \"$REL\" and .commit == \"$REL\"")"
matches "the summary line for --items" "^release revert: [0-9a-f]{$SHA_MIN,$SHA_MAX} \\($WANT_ITEMS items: $ITEM_REL_A, $ITEM_REL_B\\)\$" "$out"
eq "the trailer for --items" "#$ITEM_REL_A, #$ITEM_REL_B" "$(trailer "$r9")"

# --release refusals (git path): not on the production branch, a dirty tree
fresh; r10="$tmp/r10"; mkrepo "$r10"; land "$r10" "$ITEM_REL_A"; land "$r10" "$ITEM_REL_B"; release "$r10"
h10="$(head_of "$r10")"; n="$(nevents)"
run "$r10" "$revert" --release "$REL"; refused "--release from develop (not the production branch)"
eq "wrong branch: no event" "$n" "$(nevents)"; eq "wrong branch: no commit" "$h10" "$(head_of "$r10")"
git -C "$r10" checkout -q main; echo dirty >>"$r10/base.txt"
run "$r10" "$revert" --release "$REL"; refused "--release with a dirty tree"
eq "dirty tree: no event" "$n" "$(nevents)"; eq "dirty tree: no commit" "$REL" "$(head_of "$r10")"
git -C "$r10" checkout -q -- base.txt

# --release --dry-run
run "$r10" "$revert" --release "$REL" --dry-run; eq "--release --dry-run" 0 "$rc"
matches "dry run names item $ITEM_REL_A" '(^|[^0-9A-Za-z])'"$ITEM_REL_A"'([^0-9A-Za-z]|$)' "$out"
matches "dry run names item $ITEM_REL_B" '(^|[^0-9A-Za-z])'"$ITEM_REL_B"'([^0-9A-Za-z]|$)' "$out"
eq "release dry run: no commit" "$REL" "$(head_of "$r10")"
eq "release dry run: no event" "$n" "$(nevents)"
eq "release dry run: the work is still there" yes "$([ -e "$r10/file-$ITEM_REL_A" ] && [ -e "$r10/file-$ITEM_REL_B" ] && echo yes || echo no)"

# ======================================================== --release through code_host.revert ====================================================
fresh; r11="$tmp/r11"; mkrepo "$r11" "sh $stub <sha>"
land "$r11" "$ITEM_REL_A"; land "$r11" "$ITEM_REL_B"; release "$r11"            # develop is checked out: this path does not need the production branch
rm -f "$STUB_CALLS" "$STUB_PWD"; h11="$(head_of "$r11")"
run "$r11" "$revert" --release "$REL"; eq "--release with code_host.revert" 0 "$rc"
eq "the stub was run once with the release's full sha" "$REL" "$(cat "$STUB_CALLS" 2>/dev/null)"
eq "the stub ran in the repo root" "$r11" "$(cat "$STUB_PWD" 2>/dev/null)"
contains "the link the stub printed reaches the caller" "https://example.invalid/change-requests/7" "$out"
matches "the summary line" "^release revert: [0-9a-f]{$SHA_MIN,$SHA_MAX} \\($WANT_ITEMS items: $ITEM_REL_A, $ITEM_REL_B\\)\$" "$out"
eq "no commit, no checkout change" "$h11 develop" "$(head_of "$r11") $(git -C "$r11" rev-parse --abbrev-ref HEAD)"
eq "two events" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted"')"
eq "via is code_host.revert" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted" and .via == "code_host.revert"')"
eq "no revert_commit" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted" and (has("revert_commit") | not)')"
eq "commit and release are the release commit" "$WANT_TWO_EVENTS" "$(nevents ".event == \"reverted\" and .commit == \"$REL\" and .release == \"$REL\"")"
eq "event keys" '["commit","date","event","item","project","release","via"]' "$(events '.item == "'"$ITEM_REL_A"'"' | jq -c 'keys' | head -n 1)"
# asking again does not duplicate the events
run "$r11" "$revert" --release "$REL"
eq "the same release again: still two events" "$WANT_TWO_EVENTS" "$(nevents '.event == "reverted"')"
# --items overrides the list here too, and a short sha is passed on in full
rm -f "$STUB_CALLS"; : >"$log"
run "$r11" "$revert" --release "$(git -C "$r11" rev-parse --short "$REL")" --items "$ITEM_REL_B"; eq "code_host.revert with --items" 0 "$rc"
eq "the stub gets the full sha even when REF was short" "$REL" "$(cat "$STUB_CALLS" 2>/dev/null)"
eq "only item $ITEM_REL_B is recorded" "$ITEM_REL_B" "$(events '.event == "reverted"' | jq -r '.item' | tr '\n' ' ' | sed 's/ $//')"
# --dry-run runs nothing
rm -f "$STUB_CALLS"; : >"$log"
run "$r11" "$revert" --release "$REL" --dry-run; eq "code_host.revert --dry-run" 0 "$rc"
eq "dry run does not run the stub" no "$([ -e "$STUB_CALLS" ] && echo yes || echo no)"
eq "dry run writes no event" 0 "$(nevents)"
# a failing stub records nothing
rm -f "$STUB_CALLS"
out="$( cd "$r11" && STUB_FAIL=1 "$revert" --release "$REL" 2>&1 )"; rc=$?; refused "a failing code_host.revert"
eq "a failing code_host.revert writes no event" 0 "$(nevents)"
# a single-parent release with the stub: --items is still required, and the stub is not run
fresh; r12="$tmp/r12"; mkrepo "$r12" "sh $stub <sha>"; land "$r12" "$ITEM_REL_A"; release_squash "$r12"; rm -f "$STUB_CALLS"
run "$r12" "$revert" --release "$REL"; eq "code_host.revert, one-parent release, no --items" "$EXIT_USAGE" "$rc"
eq "the stub was not run" no "$([ -e "$STUB_CALLS" ] && echo yes || echo no)"

# ======================================================== usage and --help ==========================================================================
run "$r" "$revert" --help; eq "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/outcomes/revert" "$out"
run "$r" "$revert"; eq "no arguments" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --item; eq "--item without a value" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --release; eq "--release without a value" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --item "$ITEM_LOGGED" --release "$REL"; eq "--item and --release together" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --item 'a b'; eq "an id with a space" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --item ../x; eq "an id with a slash" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --item "$ITEM_LOGGED" --bogus; eq "an unknown option" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --release nosuchref; eq "--release with a ref that is not a commit" "$EXIT_USAGE" "$rc"
run "$r" "$revert" --release "$(sha40 "$SHA_UNKNOWN_SEED")" --items 1; eq "--release with a sha that is not in the repo" "$EXIT_USAGE" "$rc"
run "$tmp" "$revert" --item "$ITEM_LOGGED"; eq "outside a git worktree" "$EXIT_USAGE" "$rc"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$( cd "$r" && PATH="$nojq" "$revert" --item "$ITEM_LOGGED" 2>&1 )"; rc=$?; eq "jq missing" "$EXIT_USAGE" "$rc"; contains "jq missing says jq" "jq" "$out"

# ======================================================== --item brings the task files back and marks the folder reopened =======================
readonly ITEM_FILES=71 HELD_KEEP_DAYS=30 SHORT_STATE=12
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
fresh; r304="$tmp/r304"; mkrepo "$r304"; land "$r304" "$ITEM_FILES" squash
d="$r304/private/features/$ITEM_FILES-files"; mkdir -p "$d"; echo "Title: files" >"$d/item.md"; echo brief >"$d/brief.md"
"$src/kit/bin/stages/held" put --keep "$HELD_KEEP_DAYS" "$d" >/dev/null || { echo "  setup: held put failed"; fails=$((fails+1)); }
mkdir -p "$d"; echo "Title: files" >"$d/item.md"; printf 'State: landed %0*d 1\n' "$SHORT_STATE" 1 >"$d/cleanup.md"
run "$r304" "$revert" --item "$ITEM_FILES" --dry-run; eq "--dry-run" 0 "$rc"
eq "--dry-run restores nothing" no "$([ -e "$d/brief.md" ] && echo yes || echo no)"
run "$r304" "$revert" --item "$ITEM_FILES"; eq "--item with a cleaned folder" 0 "$rc"
eq "the task files are back" brief "$(cat "$d/brief.md" 2>/dev/null)"
matches "the folder says reopened" '^State: reopened [0-9]+$' "$(head -n 1 "$d/cleanup.md" 2>/dev/null)"

exit "$fails"
