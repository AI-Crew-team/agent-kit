#!/usr/bin/env bash
# Go exceptions: one exact package with a reason and a ceiling for production and tests. Only a person writes one.
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly PKG=server/internal/tasks/domain OTHER=server/internal/billing/domain
readonly PRODUCTION=30 TEST_COUNT=23 LESS=25 MORE=31 AT_BASE=20 MOVED=5 FEW=5 SMALL=10
readonly PARTS='{"parts":{"server":{"path":"server","profile":"go-server"}}}'
readonly REASON='one aggregate, split by the compiler'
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
exit "$fails"
