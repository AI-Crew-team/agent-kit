#!/usr/bin/env bash
# structure-baseline.json: new, grown and stale cases; --update-baseline writes, stays the same, drops and refuses; nothing
# else writes.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly FOURTEEN=14 FIFTEEN=15 TOO_HIGH=20

# the state check, which needs no history
new_repo state; flat scripts
files billing "$OVER" .sh
checked
counts "a case without an entry is new" folder-size billing "$OVER"
[ ! -e "$R/$BASELINE_NAME" ] || fail "a plain run wrote a baseline"
run --list
[ ! -e "$R/$BASELINE_NAME" ] || fail "--list wrote a baseline"
write_baseline "$(violation folder-size billing "$OVER")"
run
clean "a case with its entry"
files billing "$FOURTEEN" .sh
checked
exits "a case above its entry" "$EXIT_FINDINGS"
contains "grown: names the folder" billing "$out"
has_number "$out" "$FOURTEEN" || fail "grown: no count of $FOURTEEN in: $out"
write_baseline "$(violation folder-size billing "$TOO_HIGH")"
cp "$R/$BASELINE_NAME" "$tmp/high"
run
exits "an entry above the case" "$EXIT_FINDINGS"
rule_says "a count higher than the case is stale" stale-baseline billing --update-baseline
run --list
cmp -s "$tmp/high" "$R/$BASELINE_NAME" || fail "a plain run or --list changed the baseline"
write_baseline "$(violation folder-size billing "$FOURTEEN"),$(violation folder-size gone "$OVER")"
run
rule_says "an entry without a case is stale" stale-baseline gone --update-baseline
total "only the entry without a case" 1

# rules 1 to 6 go into the baseline
new_repo all-rules; flat vue
files src/big "$OVER" .ts
files src/also "$OVER" .ts
put src/misc/a.ts
put src/lib/a/b/c/deep.ts
put src/modules/tasks/index.ts
put src/modules/tasks/store/state.ts
put src/modules/billing/domain/invoice.ts
put src/lib/date.spec.ts
base_commit
run --update-baseline
exits "first adoption writes the file" "$EXIT_CLEAN"
is "folder-size entry" "$OVER" "$(entry folder-size src/big)"
is "family-name entry" 1 "$(entry family-name src/misc)"
is "family-depth entry" 1 "$(entry family-depth src/lib/a/b/c)"
is "test-place entry" 1 "$(entry test-place src/lib)"
for rule in module-entry module-layer; do grep -qF "$rule" "$R/$BASELINE_NAME" || fail "no $rule entry"; done
run
clean "everything baselined"
is "one entry per line" "$(grep -o '"rule"' "$R/$BASELINE_NAME" | grep -c .)" "$(grep -c '"rule"' "$R/$BASELINE_NAME")"
paths="$(grep -F '"folder-size"' "$R/$BASELINE_NAME" | grep -oE 'src/[a-z]+')"
is "entries are sorted" $'src/also\nsrc/big' "$paths"
cp "$R/$BASELINE_NAME" "$tmp/first"
run --update-baseline
exits "writing twice: exit" "$EXIT_CLEAN"
cmp -s "$tmp/first" "$R/$BASELINE_NAME" || fail "writing twice changes the file"

# shrinking and removing
new_repo shrink; flat scripts
files billing "$FIFTEEN" .sh
files reports "$OVER" .sh
base_commit
run --update-baseline
git -C "$R" rm -qf "billing/f$FIFTEEN.sh" reports/f1.sh
run
rule_says "a smaller pile is stale" stale-baseline billing
rule_says "a fixed pile is stale" stale-baseline reports
run --update-baseline
exits "update after shrinking" "$EXIT_CLEAN"
is "the count goes down" "$FOURTEEN" "$(entry folder-size billing)"
is "what is gone is dropped" none "$(entry folder-size reports)"
run
clean "after the update"

# growth is never written
files billing "$TOO_HIGH" .sh
stage
cp "$R/$BASELINE_NAME" "$tmp/before"
run --update-baseline
exits "update refuses growth" "$EXIT_FINDINGS"
contains "refusal names the case" billing "$all"
cmp -s "$tmp/before" "$R/$BASELINE_NAME" || fail "a refused update changed the file"

# rules 7 to 12 never go into the baseline
new_repo never; settings '{"parts":{"web":{"path":"web","profile":"vue"}}}'
put tools/run.sh
files web/src/big "$OVER" .ts
base_commit
run --update-baseline
is "the pile is written" "$OVER" "$(entry folder-size web/src/big)"
is "unowned is not written" none "$(entry unowned tools)"
run
finds "unowned still reported" unowned tools
write_baseline "$(violation folder-size web/src/big "$OVER"),$(violation unowned tools 1)"
run
finds "a hand-written entry does not silence unowned" unowned tools
exit "$fails"
