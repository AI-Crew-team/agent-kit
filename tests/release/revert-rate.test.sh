#!/usr/bin/env bash
# kit/bin/outcomes/revert-rate [--project DIR] [--since YYYY-MM]: one row per calendar month, `month landed reverted rate unattributed
# releases`, read from the outcome log (landed, reverted, releases) and from `revert-audit --list` (unattributed).
# Proven end to end with the four real scripts in temp repos
# (landing two items and reverting one prints 50%; a raw git revert is 1 unattributed; a release revert holding two items is
# two reverted items). Fixture repos, ids, dates and the code_host stub are made up; nothing leaves the temp dir.
source "$(dirname "$0")/../lib/revert-lib.sh"
readonly EXIT_USAGE=2 WANT_TABLE_LINES=2 FIRST_YEAR=2026 MONTHS_PER_YEAR=12 DAY_OFFSET=4 SHA_BASE=10
readonly ITEM_B=2 ITEM_C=3 ITEM_D=4 ITEM_E=5 ITEM_F=6 ITEM_G=7 ITEM_H=8 ITEM_REL_A=11 ITEM_REL_B=12 ITEM_RAW_A=91 ITEM_RAW_B=92
readonly ITEM_OTHER_A=50 ITEM_OTHER_B=51
readonly SHA_A=101 SHA_B=102 SHA_C=103 SHA_D=104 SHA_D_AGAIN=204 SHA_G=107 SHA_H=108 SHA_OTHER_A=150 SHA_OTHER_B=151
readonly SHA_RELEASE_JULY=900 SHA_RELEASE_AUGUST=901 SHA_P5=301 SHA_P7_REVERTED=703 SHA_P7_LANDED=704
need "$rate"; need "$outcome"; need "$revert"; need "$audit"

fresh() { mkdir -p "$(dirname "$log")"; : >"$log"; }
M="$(thismonth)"
HEADER="month landed reverted rate unattributed releases"
readonly ROW_HALF="$M 2 1 50% 0 0" ROW_HALF_RAW="$M 2 1 50% 1 0" ROW_RELEASE="$M 2 2 100% 0 1"
readonly ROW_MARCH="2026-03 3 1 33% 1 0" ROW_MAY="2026-05 1 1 100% 1 0" ROW_JULY="2026-07 4 3 75% 0 1"
stub="$tmp/stub-revert.sh"
printf '#!/bin/sh\necho "$1" >>"$STUB_CALLS"\necho "https://example.invalid/change-requests/7"\n' >"$stub"
export STUB_CALLS="$tmp/stub.calls"
nlines() { wc -l <<<"$1" | tr -d ' '; }

# ======================================================== two items landed, one reverted through kit-bin/outcomes/revert: 50% ==========
fresh; p1="$tmp/p1"; mkrepo "$p1"
land "$p1" 1; m1="$LANDED"; land "$p1" "$ITEM_B"; m2="$LANDED"
run "$p1" "$outcome" landed 1 --date "$M-02"; eq "outcome landed 1 (default commit)" 0 "$rc"
run "$p1" "$outcome" landed "$ITEM_B" --commit "$m2" --date "$M-03"; eq "outcome landed 2" 0 "$rc"
run "$p1" "$revert" --item "$ITEM_B"; eq "revert --item $ITEM_B" 0 "$rc"
run "$p1" "$rate"; eq "revert-rate" 0 "$rc"
eq "the header" "$HEADER" "$(head -n 1 <<<"$out" | norm)"
eq "this month: 2 landed, 1 reverted, 50%, nothing unattributed, no release" "$ROW_HALF" "$(row "$M")"
eq "the table is the header and one month (the first landed event is this month)" "$WANT_TABLE_LINES" "$(nlines "$out")"

# ======================================================== a raw git revert in the same repo is 1 unattributed ====================
run "$p1" "$audit"; eq "revert-audit after the kit's own revert" 0 "$rc"
eq "the kit's own revert is attributed: 0 unattributed" "revert-audit: 0 unattributed" "$out"
git -C "$p1" revert --no-edit -m 1 "$m1" >/dev/null 2>&1; raw="$(head_of "$p1")"   # a plain revert of item 1, by hand
run "$p1" "$audit"; eq "revert-audit after the raw revert" 0 "$rc"
eq "the audit: 1 unattributed, the kit's own revert is attributed" "revert-audit: 1 unattributed" "$(tail -n 1 <<<"$out")"
contains "the unattributed one is the raw revert" "$(git -C "$p1" rev-parse --short "$raw")" "$out"
run "$p1" "$rate"; eq "revert-rate after the raw revert" 0 "$rc"
eq "this month: still 1 reverted (the raw revert is not counted), 1 unattributed" "$ROW_HALF_RAW" "$(row "$M")"

# ======================================================== a release revert holding two items counts two =====================
fresh; p2="$tmp/p2"; mkrepo "$p2"
land "$p2" "$ITEM_REL_A"; l11="$LANDED"; land "$p2" "$ITEM_REL_B"; l12="$LANDED"
( cd "$p2" && "$outcome" landed "$ITEM_REL_A" --commit "$l11" --date "$M-02" && "$outcome" landed "$ITEM_REL_B" --commit "$l12" --date "$M-02" ) >/dev/null 2>&1
release "$p2"; git -C "$p2" checkout -q main
run "$p2" "$revert" --release "$REL"; eq "revert --release (no code_host.revert)" 0 "$rc"
matches "the summary says two items" "^release revert: [0-9a-f]{7,40} \\(2 items: 11, 12\\)\$" "$out"
run "$p2" "$rate"; eq "revert-rate after a release revert" 0 "$rc"
eq "this month: 2 landed, 2 reverted, 100%, nothing unattributed, 1 release" "$ROW_RELEASE" "$(row "$M")"

# the same through code_host.revert: recorded when the change request is opened; the merged revert is attributed later by its sha
fresh; p3="$tmp/p3"; mkrepo "$p3" "sh $stub <sha>"
land "$p3" "$ITEM_REL_A"; l11="$LANDED"; land "$p3" "$ITEM_REL_B"; l12="$LANDED"
( cd "$p3" && "$outcome" landed "$ITEM_REL_A" --commit "$l11" --date "$M-02" && "$outcome" landed "$ITEM_REL_B" --commit "$l12" --date "$M-02" ) >/dev/null 2>&1
release "$p3"; rm -f "$STUB_CALLS"
run "$p3" "$revert" --release "$REL"; eq "revert --release with code_host.revert" 0 "$rc"
eq "the stub got the release sha" "$REL" "$(cat "$STUB_CALLS" 2>/dev/null)"
run "$p3" "$rate"; eq "revert-rate after a code_host.revert release revert" 0 "$rc"
eq "this month: two reverted items, one release, nothing for the audit yet" "$ROW_RELEASE" "$(row "$M")"
git -C "$p3" checkout -q main; git -C "$p3" revert --no-edit -m 1 "$REL" >/dev/null 2>&1   # the change request is merged: git's own revert
run "$p3" "$audit"; eq "revert-audit after the change request merged" 0 "$rc"
eq "rule (b): its This reverts line names the release commit the event holds" "revert-audit: 0 unattributed" "$out"
run "$p3" "$rate"; eq "revert-rate after the merge" 0 "$rc"
eq "still two reverted items, one release, no unattributed" "$ROW_RELEASE" "$(row "$M")"

# ======================================================== the table: months, distinct counts, rates, no data =====================================
fresh; p4="$tmp/p4"; mkrepo "$p4"
land "$p4" "$ITEM_RAW_A" squash; c91="$LANDED"; land "$p4" "$ITEM_RAW_B" squash; c92="$LANDED"
at 2026-03-10 git -C "$p4" revert --no-edit "$c91" >/dev/null 2>&1            # a raw revert in March
at 2026-05-02 git -C "$p4" revert --no-edit "$c92" >/dev/null 2>&1            # and one in May
# March: three landed, one reverted. April: nothing here, but another project has events. May: item 4 landed and reverted
# twice, which counts once. June: a reverted item with nothing landed. July: four landed; 5 and 6 reverted in one release, 7 alone.
seed "$p4" 1 landed 2026-03-02 "$(sha40 "$SHA_A")"; seed "$p4" "$ITEM_B" landed 2026-03-05 "$(sha40 "$SHA_B")"; seed "$p4" "$ITEM_C" landed 2026-03-20 "$(sha40 "$SHA_C")"
seed "$p4" 1 reverted 2026-03-25 "$(sha40 "$SHA_A")"
seed /some/other/project "$ITEM_OTHER_A" landed 2026-03-03 "$(sha40 "$SHA_OTHER_A")"; seed /some/other/project "$ITEM_OTHER_B" landed 2026-04-03 "$(sha40 "$SHA_OTHER_B")"
seed /some/other/project "$ITEM_OTHER_A" reverted 2026-04-05 "$(sha40 "$SHA_OTHER_A")"
seed "$p4" "$ITEM_D" landed 2026-05-02 "$(sha40 "$SHA_D")"; seed "$p4" "$ITEM_D" landed 2026-05-20 "$(sha40 "$SHA_D_AGAIN")"
seed "$p4" "$ITEM_D" reverted 2026-05-21 "$(sha40 "$SHA_D")"; seed "$p4" "$ITEM_D" reverted 2026-05-22 "$(sha40 "$SHA_D_AGAIN")"
seed "$p4" "$ITEM_B" reverted 2026-06-10 "$(sha40 "$SHA_B")"
for i in "$ITEM_E" "$ITEM_F" "$ITEM_G" "$ITEM_H"; do seed "$p4" "$i" landed "2026-07-0$((i - DAY_OFFSET))" "$(sha40 "$SHA_BASE$i")"; done
seed "$p4" "$ITEM_E" reverted 2026-07-10 "$(sha40 "$SHA_RELEASE_JULY")" "{\"release\": \"$(sha40 "$SHA_RELEASE_JULY")\"}"
seed "$p4" "$ITEM_F" reverted 2026-07-10 "$(sha40 "$SHA_RELEASE_JULY")" "{\"release\": \"$(sha40 "$SHA_RELEASE_JULY")\"}"
seed "$p4" "$ITEM_G" reverted 2026-07-11 "$(sha40 "$SHA_G")"
seed "$p4" "$ITEM_E" reverted 2026-08-01 "$(sha40 "$SHA_RELEASE_AUGUST")" "{\"release\": \"$(sha40 "$SHA_RELEASE_AUGUST")\"}"
run "$tmp" "$rate" --project "$p4" --since 2026-01; eq "--project from outside the repo, --since 2026-01" 0 "$rc"
eq "the header" "$HEADER" "$(head -n 1 <<<"$out" | norm)"
eq "a month before the first event: no data (Jan)" "2026-01 no data" "$(row 2026-01)"
eq "a month before the first event: no data (Feb)" "2026-02 no data" "$(row 2026-02)"
eq "March: 3 landed, 1 reverted, 33%, 1 raw revert, no release" "$ROW_MARCH" "$(row 2026-03)"
eq "April: another project's events are not counted" "2026-04 0 0 n/a 0 0" "$(row 2026-04)"
eq "May: distinct items, 1 of 1, 1 raw revert" "$ROW_MAY" "$(row 2026-05)"
eq "June: reverted with nothing landed is n/a" "2026-06 0 1 n/a 0 0" "$(row 2026-06)"
eq "July: 3 of 4 reverted, one release" "$ROW_JULY" "$(row 2026-07)"
eq "August: a second release" "2026-08 0 1 n/a 0 1" "$(row 2026-08)"
eq "September has nothing" "2026-09 0 0 n/a 0 0" "$(row 2026-09)"
eq "one row per month up to the current one" "$(( ( $(date +%Y) - FIRST_YEAR ) * MONTHS_PER_YEAR + $(date +%-m) + 1 ))" "$(nlines "$out")"
eq "the last row is the current month" "$M" "$(tail -n 1 <<<"$out" | awk '{print $1}')"
run "$p4" "$rate"; eq "no --since" 0 "$rc"
eq "the first row is the month of the first landed event" "2026-03" "$(sed -n 2p <<<"$out" | awk '{print $1}')"
lacks "no --since: no 'no data' row" "no data" "$out"
eq "no --since: March as before" "$ROW_MARCH" "$(row 2026-03)"
run "$p4" "$rate" --since 2026-05; eq "--since 2026-05" 0 "$rc"
eq "--since 2026-05: the first row" "$ROW_MAY" "$(sed -n 2p <<<"$out" | norm)"
lacks "--since 2026-05: no March" "2026-03" "$out"
run "$p4" "$rate" --since 2026-02; eq "--since 2026-02: one month before adoption" "2026-02 no data" "$(sed -n 2p <<<"$out" | norm)"
eq "--since 2026-02: March follows" "$ROW_MARCH" "$(sed -n 3p <<<"$out" | norm)"

# --project picks the project; the other one's numbers do not leak in
fresh; p5="$tmp/p5"; mkrepo "$p5"
seed "$p5" 1 landed 2026-03-02 "$(sha40 "$SHA_P5")"; seed "$p4" "$ITEM_H" landed 2026-03-03 "$(sha40 "$SHA_H")"
run "$p4" "$rate" --project "$p5" --since 2026-03; eq "--project another repo" 0 "$rc"
eq "the other project's row" "2026-03 1 0 0% 0 0" "$(row 2026-03)"

# ======================================================== a reverted event before the first landed event ===========================================
# The table starts at the earliest event of any kind. A month with an event is data; only months before the earliest event are `no data`.
fresh; p7="$tmp/p7"; mkrepo "$p7"
seed "$p7" "$ITEM_C" reverted 2026-10-05 "$(sha40 "$SHA_P7_REVERTED")"
seed "$p7" "$ITEM_D" landed 2026-11-02 "$(sha40 "$SHA_P7_LANDED")"
run "$p7" "$rate"; eq "reverted first, landed later: exit" 0 "$rc"
eq "the first row is the month of the first event of any kind" "2026-10" "$(sed -n 2p <<<"$out" | awk '{print $1}')"
eq "October has a reverted event, so it is a row of numbers" "2026-10 0 1 n/a 0 0" "$(row 2026-10)"
eq "November: the first landed event" "2026-11 1 0 0% 0 0" "$(row 2026-11)"
lacks "no --since: no 'no data' row" "no data" "$out"
run "$p7" "$rate" --since 2026-09; eq "--since 2026-09: exit" 0 "$rc"
eq "September is before the earliest event: no data" "2026-09 no data" "$(row 2026-09)"
eq "October still prints its numbers with --since" "2026-10 0 1 n/a 0 0" "$(row 2026-10)"

# ======================================================== no events for the project =============================================================
fresh; p6="$tmp/p6"; mkrepo "$p6"; land "$p6" 1 squash; c1="$LANDED"
seed /some/other/project 1 landed 2026-03-02 "$(sha40 1)"
msg="revert-rate: no events recorded for $p6 yet; items landed through /playtest are recorded from now on"
run "$p6" "$rate"; eq "events of another project only: exit" 0 "$rc"
contains "the message" "$msg" "$out"
unattr="$(grep -i 'unattributed' <<<"$out" | grep -Ev '^revert-rate: no events' || true)"
matches "the audit's total is shown (0)" '(^|[^0-9A-Za-z])0 +unattributed|unattributed[: =]+0([^0-9]|$)' "$unattr"
git -C "$p6" revert --no-edit "$c1" >/dev/null 2>&1
run "$p6" "$rate"; eq "no events, one raw revert: exit" 0 "$rc"
contains "no events, one raw revert: the message" "$msg" "$out"
unattr="$(grep -i 'unattributed' <<<"$out" | grep -Ev '^revert-rate: no events' || true)"
matches "the audit's total is shown (1)" '(^|[^0-9A-Za-z])1 +unattributed|unattributed[: =]+1([^0-9]|$)' "$unattr"
rm -f "$log"
run "$p6" "$rate"; eq "no log file at all: exit" 0 "$rc"
contains "no log file at all: the message" "$msg" "$out"

# ======================================================== usage ======================================================================================
run "$p4" "$rate" --help; eq "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/outcomes/revert-rate" "$out"
run "$p4" "$rate" --bogus; eq "unknown option" "$EXIT_USAGE" "$rc"
run "$p4" "$rate" --since; eq "--since without a value" "$EXIT_USAGE" "$rc"
run "$p4" "$rate" --since abc; eq "--since that is not a month" "$EXIT_USAGE" "$rc"
run "$p4" "$rate" --since 2026/03; eq "--since in another format" "$EXIT_USAGE" "$rc"
run "$tmp" "$rate"; eq "outside a git worktree, no --project" "$EXIT_USAGE" "$rc"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$( cd "$p4" && PATH="$nojq" "$rate" 2>&1 )"; rc=$?; eq "jq missing" "$EXIT_USAGE" "$rc"; contains "jq missing says jq" "jq" "$out"

exit "$fails"
