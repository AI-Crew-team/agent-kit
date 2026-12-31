#!/usr/bin/env bash
# Go exceptions: one exact package with a reason and a ceiling for production and tests. Only a person writes one.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly PKG=server/internal/tasks/domain OTHER=server/internal/billing/domain
readonly PRODUCTION=30 TEST_COUNT=23 LESS=25 MORE=31 AT_BASE=20 MOVED=5 FEW=5 SMALL=10
readonly HALF=15 GROWN=14 PILE=15 BIG_PILE=20 SHIFTED=10 ADDED=10 RAISED=40
readonly RENAMED=server/internal/work/domain THIRD=server/internal/reports/domain FOURTH=server/internal/users/domain
readonly PARTS='{"parts":{"server":{"path":"server","profile":"go-server"}}}'
readonly REASON='one aggregate, split by the compiler'
readonly GATHERED=27 PART=server NEW_PART=backend NOTES=notes
readonly NEW_PKG=backend/internal/tasks/domain
readonly NEW_PARTS='{"parts":{"server":{"path":"backend","profile":"go-server"}}}'
readonly GQLGEN_LINE='// This file will be automatically regenerated based on the schema, any resolver implementations'
readonly TOTAL_ROSE='total above the limit rose' RAISES='raises production'
# granted PRODUCTION TESTS [PATH]
granted() { printf '{"path":"%s","reason":"%s","production":%s,"tests":%s}' "${3:-$PKG}" "$REASON" "$1" "$2"; }
# package PRODUCTION TESTS: the package holds exactly these
package() { rm -rf "${R:?}/${PKG:?}"; files "$PKG" "$1" .go; files "$PKG" "$2" _test.go; stage; }

new_repo state; settings "$PARTS"
package "$PRODUCTION" "$TEST_COUNT"
run
counts "without an exception: production" folder-size "$PKG" "$PRODUCTION"
counts "without an exception: tests" folder-size-tests "$PKG" "$TEST_COUNT"
write_baseline "" "$(granted "$PRODUCTION" "$TEST_COUNT")"
run; clean "the ceilings equal the counts"
package "$MORE" "$TEST_COUNT"
run; counts "above the ceiling" folder-size "$PKG" "$MORE"
package "$LESS" "$TEST_COUNT"
run
rule_says "below the ceiling" stale-exception "$PKG"
package "$PRODUCTION" "$FEW"
write_baseline "" "$(granted "$PRODUCTION" "$LIMIT")"
run; clean "a side within the limit has the ceiling 12"
write_baseline "" "$(granted "$PRODUCTION" "$LIMIT" server/internal/tasks)"
run; finds "an exception covers one exact folder" folder-size "$PKG"
write_baseline "$(violation folder-size "$PKG" "$PRODUCTION")" "$(granted "$PRODUCTION" "$LIMIT")"
run
[ "$rc" != "$EXIT_CLEAN" ] || fail "a folder both as exception and as violation passes"

# unusable exceptions
# bad LABEL EXCEPTION [TEXT]
bad() { write_baseline "" "$2"; run; broken "$1" "${3:-}"; }
bad "no reason" "{\"path\":\"$PKG\",\"production\":$PRODUCTION,\"tests\":$LIMIT}" reason
bad "a blank reason" "{\"path\":\"$PKG\",\"reason\":\"  \",\"production\":$PRODUCTION,\"tests\":$LIMIT}" reason
bad "no production ceiling" "{\"path\":\"$PKG\",\"reason\":\"$REASON\",\"tests\":$LIMIT}" production
bad "no tests ceiling" "{\"path\":\"$PKG\",\"reason\":\"$REASON\",\"production\":$PRODUCTION}" tests
new_repo not-go; flat scripts; files tools "$PRODUCTION" .sh; stage
bad "an exception outside a Go profile" "$(granted "$PRODUCTION" "$LIMIT" tools)" tools

# --update-baseline never creates an exception and never turns a violation entry into one
new_repo never; settings "$PARTS"
package "$PRODUCTION" "$FEW"
base_commit
run --update-baseline
is "a new case is written as a violation" "$PRODUCTION" "$(entry folder-size "$PKG")"
is "no exception is created" none "$(exception "$PKG" production)"
run --update-baseline
is "the violation stays one" "$PRODUCTION" "$(entry folder-size "$PKG")"
is "still no exception" none "$(exception "$PKG" production)"

# --update-baseline lowers the ceilings, keeps the reason and drops an exception no longer needed
new_repo lower; settings "$PARTS"
package "$PRODUCTION" "$TEST_COUNT"
write_baseline "" "$(granted "$PRODUCTION" "$TEST_COUNT")"
base_commit
package "$LESS" "$FEW"
run --update-baseline
exits "lowering: exit" "$EXIT_CLEAN"
is "production ceiling lowered" "$LESS" "$(exception "$PKG" production)"
is "tests ceiling lowered to the limit" "$LIMIT" "$(exception "$PKG" tests)"
is "the reason stays" "$REASON" "$(exception "$PKG" reason)"
run; clean "after lowering"
package "$SMALL" "$FEW"
run --update-baseline
is "an exception no longer needed is dropped" none "$(exception "$PKG" production)"
run; clean "after dropping"

# history: a package already over at the base cannot raise its ceiling, with new files or with moved ones
new_repo raised; settings "$PARTS"
package "$AT_BASE" "$FEW"
files "$OTHER" "$AT_BASE" .go other
base_commit
package "$PRODUCTION" "$FEW"
write_baseline "$(violation folder-size "$OTHER" "$AT_BASE")" "$(granted "$PRODUCTION" "$LIMIT")"
run
rule_says "a ceiling above the base count is growth" baseline-growth "$PKG"
package "$AT_BASE" "$FEW"
for ((i = 1; i <= MOVED; i++)); do git -C "$R" mv "$OTHER/other$i.go" "$PKG/other$i.go"; done
write_baseline "$(violation folder-size "$OTHER" "$(( AT_BASE - MOVED ))")" "$(granted "$(( AT_BASE + MOVED ))" "$LIMIT")"
run
rule_says "moved files do not raise a ceiling" baseline-growth "$PKG"
new_repo fresh; settings "$PARTS"
package "$LIMIT" "$FEW"
base_commit
package "$PRODUCTION" "$FEW"
write_baseline "" "$(granted "$PRODUCTION" "$LIMIT")"
run
clean "a package within the limit at the base may get an exception"
# move_go FROM TO FIRST LAST: the files f<FIRST>.go..f<LAST>.go move, as FROM-<n>.go so that no name collides
move_go() {
  local i; mkdir -p "$R/$2"
  for ((i = $3; i <= $4; i++)); do git -C "$R" mv "$1/f$i.go" "$2/$(basename "$(dirname "$1")")$i.go"; done
}
# excepted NAME: a repository with a package over the limit and its exception, not yet committed
excepted() {
  new_repo "$1"; settings "$PARTS"
  files "$PKG" "$PRODUCTION" .go
  write_baseline "" "$(granted "$PRODUCTION" "$LIMIT")"
}
# refused LABEL: --update-baseline exits 1 and leaves the file
refused() {
  cp "$R/$BASELINE_NAME" "$tmp/before"
  run --update-baseline
  exits "$1: update refuses" "$EXIT_FINDINGS"
  cmp -s "$tmp/before" "$R/$BASELINE_NAME" || fail "$1: a refused update changed the file"
}

# gqlgen's resolver files left the count: an exception written when they still counted is stale, and only its ceiling falls.
# The base is counted without them too, so the old ceiling may not read as a raised one
# laid_out HAND_WRITTEN: a package of that many files and MOVED of gqlgen's, with an exception or a violation for all of them
laid_out() {
  local i
  files "$PKG" "$1" .go
  for ((i = 1; i <= MOVED; i++)); do put "$PKG/schema$i.resolvers.go" 'package domain' '' "$GQLGEN_LINE" "// $i"; done
}
new_repo gqlgen-over; settings "$PARTS"
laid_out "$HALF"
write_baseline "" "$(granted "$(( HALF + MOVED ))" "$LIMIT")"
base_commit
run
rule_says "gqlgen: the old ceiling" stale-exception "$PKG"
no_rule "gqlgen: the old ceiling is not a raised one" baseline-growth
run --update-baseline
exits "gqlgen: update" "$EXIT_CLEAN"
is "gqlgen: the ceiling is the count without its files" "$HALF" "$(exception "$PKG" production)"
run; clean "gqlgen: after the update"
files "$PKG" "$(( HALF + 1 ))" .go
write_baseline "" "$(granted "$(( HALF + 1 ))" "$LIMIT")"
checked
rule_says "gqlgen: its files make no room for a higher ceiling" baseline-growth "$PKG"
refused "gqlgen: a raised ceiling"

new_repo gqlgen-within; settings "$PARTS"
laid_out "$LIMIT"
write_baseline "" "$(granted "$(( LIMIT + MOVED ))" "$LIMIT")"
base_commit
run
rule_says "gqlgen: an exception no longer needed" stale-exception "$PKG"
run --update-baseline
exits "gqlgen: update of an exception no longer needed" "$EXIT_CLEAN"
is "gqlgen: the exception is dropped" none "$(exception "$PKG" production)"
run; clean "gqlgen: after dropping"

new_repo gqlgen-violation; settings "$PARTS"
laid_out "$HALF"
write_baseline "$(violation folder-size "$PKG" "$(( HALF + MOVED ))")"
base_commit
run
rule_says "gqlgen: the old violation" stale-baseline "$PKG"
run --update-baseline
exits "gqlgen: update of a violation" "$EXIT_CLEAN"
is "gqlgen: the violation is the count without its files" "$HALF" "$(entry folder-size "$PKG")"

# history, totals: splitting an excepted package into two smaller piles lowers the total
excepted split-excepted
base_commit
move_go "$PKG" "$OTHER" "$(( HALF + 1 ))" "$PRODUCTION"
write_baseline
checked
no_rule "split of an excepted package is no growth" baseline-growth
run --update-baseline
exits "split of an excepted package: update" "$EXIT_CLEAN"
is "split of an excepted package: one half" "$HALF" "$(entry folder-size "$PKG")"
is "split of an excepted package: other half" "$HALF" "$(entry folder-size "$OTHER")"
run; clean "split of an excepted package after the update"

# the same split with the exception still on the half that stays: its ceiling comes down, the other half is a violation
excepted split-kept
base_commit
move_go "$PKG" "$OTHER" "$(( HALF + 1 ))" "$PRODUCTION"
write_baseline "" "$(granted "$HALF" "$LIMIT")"
checked
no_rule "split with the exception kept is no growth" baseline-growth
run --update-baseline
exits "split with the exception kept: update" "$EXIT_CLEAN"
is "split with the exception kept: the ceiling" "$HALF" "$(exception "$PKG" production)"
is "split with the exception kept: other half" "$HALF" "$(entry folder-size "$OTHER")"
run; clean "split with the exception kept after the update"

# history, totals: an untouched excepted package gives no room for other piles to grow
excepted no-room
files "$THIRD" "$PILE" .go
files "$FOURTH" "$BIG_PILE" .go
write_baseline "$(violation folder-size "$THIRD" "$PILE"),$(violation folder-size "$FOURTH" "$BIG_PILE")" \
  "$(granted "$PRODUCTION" "$LIMIT")"
base_commit
move_go "$THIRD" "$FOURTH" 1 "$SHIFTED"
checked
rule_says "an excepted package makes no room" baseline-growth "$FOURTH"
refused "moves beside an excepted package"

# history, totals: a new exception for a grown package adds nothing to the total, also beside a move that keeps it
new_repo granted-late; settings "$PARTS"
files "$PKG" "$LIMIT" .go
files "$THIRD" "$PILE" .go
files "$FOURTH" "$GROWN" .go
write_baseline "$(violation folder-size "$THIRD" "$PILE"),$(violation folder-size "$FOURTH" "$GROWN")"
base_commit
files "$PKG" "$GROWN" .go
move_go "$THIRD" "$FOURTH" 1 1
write_baseline "$(violation folder-size "$THIRD" "$GROWN"),$(violation folder-size "$FOURTH" "$PILE")" \
  "$(granted "$GROWN" "$LIMIT")"
checked
clean "a new exception for a package grown from the limit"
run --update-baseline
exits "a new exception: update" "$EXIT_CLEAN"
is "a new exception stays" "$GROWN" "$(exception "$PKG" production)"

# history, ceilings: a renamed excepted package keeps its old count as the most its ceiling may be
excepted renamed-excepted
base_commit
mkdir -p "$R/$(dirname "$RENAMED")"
git -C "$R" mv "$PKG" "$RENAMED"
write_baseline "" "$(granted "$PRODUCTION" "$LIMIT" "$RENAMED")"
checked
clean "a renamed excepted package with the same ceiling"
run --update-baseline
exits "renamed excepted package: update" "$EXIT_CLEAN"
is "renamed excepted package: the ceiling stays" "$PRODUCTION" "$(exception "$RENAMED" production)"
files "$RENAMED" "$ADDED" .go new
write_baseline "" "$(granted "$RAISED" "$LIMIT" "$RENAMED")"
checked
rule_says "a raised ceiling after a rename is growth" baseline-growth "$RENAMED"
refused "renamed excepted package with new files"

# history, ceilings in place: an old baselined pile may get an exception with the count it has
new_repo in-place; settings "$PARTS"
files "$PKG" "$PRODUCTION" .go
write_baseline "$(violation folder-size "$PKG" "$PRODUCTION")"
base_commit
write_baseline "" "$(granted "$PRODUCTION" "$LIMIT")"
checked
clean "an old pile gets an exception with its count"

# history, totals: an excepted package counts the files it took from piles, so gathering two piles in it raises the total
new_repo gathered; settings "$PARTS"
files "$THIRD" "$OVER" .go
files "$FOURTH" "$OVER" .go
files "$PKG" 1 .go
write_baseline "$(violation folder-size "$THIRD" "$OVER"),$(violation folder-size "$FOURTH" "$OVER")"
base_commit
move_go "$THIRD" "$PKG" 1 "$OVER"
move_go "$FOURTH" "$PKG" 1 "$OVER"
write_baseline "" "$(granted "$GATHERED" "$LIMIT")"
checked
rule_says "piles gathered in an excepted package raise the total" baseline-growth "$TOTAL_ROSE" "$PKG"
refused "piles gathered in an excepted package"

# history, ceilings: a renamed part keeps the ceiling of its excepted package, however many other files arrive with it
new_repo renamed-part; settings "$PARTS"
files "$PKG" "$OVER" .go
write_baseline "" "$(granted "$OVER" "$LIMIT")"
base_commit
git -C "$R" mv "$PART" "$NEW_PART"
settings "$NEW_PARTS"
files "$NEW_PKG" 1 .go new
write_baseline "" "$(granted "$GROWN" "$LIMIT" "$NEW_PKG")"
checked
rule_says "a raised ceiling in a renamed part is growth" baseline-growth "$NEW_PKG" "$RAISES"
files "$NEW_PART/$NOTES" "$GROWN" .md
checked
rule_says "new files beside a renamed part do not hide a raised ceiling" baseline-growth "$NEW_PKG" "$RAISES"
refused "renamed part with a raised ceiling"
# the same rename with more new files than the package held: the new path is still the old package
excepted renamed-outgrown
base_commit
mkdir -p "$R/$(dirname "$RENAMED")"
git -C "$R" mv "$PKG" "$RENAMED"
files "$RENAMED" "$MORE" .go new
write_baseline "" "$(granted "$(( PRODUCTION + MORE ))" "$LIMIT" "$RENAMED")"
checked
rule_says "a raised ceiling after a rename with more new files is growth" baseline-growth "$RENAMED"
exit "$fails"
