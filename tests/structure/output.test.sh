#!/usr/bin/env bash
# What the command prints and reads: line format, order, summary, notes, warnings, --list, the staged snapshot, odd names,
# the default folder, settings and baseline; and check-structure.sh, which projects call.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly LINE_SHAPE="^${FINDING_PREFIX}[a-z-]+ .+: .+; .+\. .+"
readonly FAMILIES=3 PILES=2
readonly GO_PROFILES=(go-server go-command)

new_repo order; flat scripts
for d in zebra alpha mike bravo; do files "$d" "$OVER" .sh; done
checked
exits "findings: exit" "$EXIT_FINDINGS"
listed="$(findings)"
is "sorted" "$(LC_ALL=C sort <<<"$listed")" "$listed"
is "every finding has rule, path, observed, allowed and remedy" "" "$(grep -vE "$LINE_SHAPE" <<<"$listed")"
first="$out"; run
is "stable between runs" "$first" "$out"

# the summary after findings, --list and baselined cases
new_repo summary; flat vue
for ((i = 1; i <= PILES; i++)); do files "old-pile$i-x" "$OVER" .sh; done
files new-pile "$OVER" .sh
for d in one two three; do put "src/lib/$d/only.ts"; done
write_baseline "$(violation folder-size old-pile1-x "$OVER"),$(violation folder-size old-pile2-x "$OVER")"
checked
total "baselined cases are not printed" 1
summary="$(grep -v -e "^$NOTE_PREFIX" -e "^${FINDING_PREFIX}folder-size " <<<"$out")"
has_number "$summary" "$PILES" || fail "summary lacks the $PILES baselined cases: $summary"
has_number "$summary" "$FAMILIES" || fail "summary lacks the $FAMILIES one-file families: $summary"
run --list
exits "--list: exit 0 with findings" "$EXIT_CLEAN"
for p in old-pile1-x old-pile2-x new-pile; do contains "--list shows $p" "$p" "$out"; done
is "baselined cases are marked" "$PILES" "$(grep -cF '(baseline)' <<<"$out")"
lacks "a new case is not marked" "(baseline)" "$(grep -F new-pile <<<"$out")"

# one-file families warn, never fail; __tests__ never warns
new_repo families; flat vue
put src/lib/dates/format.ts
put src/lib/money/format.ts
put src/lib/money/parse.ts
put src/lib/money/__tests__/format.spec.ts
put src/lib/text/a.ts
put src/lib/text/b.ts
checked
clean "a one-file family is no finding and a clean run is silent about it"
run --list
contains "--list warns about a one-file family" src/lib/dates "$out"
lacks "no warning for a family of two" src/lib/text "$out"
lacks "no warning for __tests__" __tests__ "$out"

# in Go a folder is a package, so one file is normal
for profile in "${GO_PROFILES[@]}"; do
  new_repo "packages-$profile"; flat "$profile"
  put internal/platform/clock/clock.go
  put internal/tasks/domain/model/task.go
  checked
  clean "$profile: one-file packages"
  run --list
  lacks "$profile: no one-file-family warning" one-file-family "$all"
done

# notes: one line per used profile that is unproven
new_repo notes
settings '{"parts":{"web":{"path":"web","profile":"vue"},"a":{"path":"a","profile":"python"},"b":{"path":"b","profile":"python"}}}'
put web/src/main.ts
put a/x.py
put b/x.py
checked
clean "unproven profiles: a clean run"
is "one note for the unproven profile" 1 "$(grep "^$NOTE_PREFIX" <<<"$all" | grep -cF python)"
is "no note for a proven profile" "" "$(grep "^$NOTE_PREFIX" <<<"$all" | grep -wF vue)"

# only the staged snapshot
new_repo staged; flat scripts
files tools "$LIMIT" .sh
stage
put tools/untracked.sh
run; clean "an untracked file is not read"
stage
rm -f "${R:?}/tools/untracked.sh"
run; counts "a staged file that left the work tree is read" folder-size tools "$OVER"
printf '# @generated\n' >"$R/tools/f1.sh"
run; counts "contents come from the index, not the work tree" folder-size tools "$OVER"
git -C "$R" add tools/f1.sh
run; clean "once staged, the marker counts"

# odd names
new_repo odd; flat scripts
odd=("my tasks" "[slug]" "café" "a (draft)")
for d in "${odd[@]}"; do files "$d" "$OVER" " copy.sh" "né "; done
checked
for d in "${odd[@]}"; do counts "odd folder name '$d'" folder-size "$d" "$OVER"; done
total "odd names: one finding each" "${#odd[@]}"

# defaults: the git toplevel, DIR/agent-kit.json, the baseline next to the settings
new_repo defaults; flat scripts
files tools "$OVER" .sh
checked
out="$(cd "$R/tools" && node "$CHECK" 2>&1)"; rc=$?; all="$out"
exits "default DIR from a subfolder" "$EXIT_FINDINGS"
finds "default DIR: paths from the toplevel" folder-size tools

# check-structure.sh passes arguments and exit codes through, and never passes without Node
wrapped() { out="$(bash "$WRAPPER" "$R" "$@" 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"; }
wrapped
exits "wrapper: findings" "$EXIT_FINDINGS"
finds "wrapper: the findings" folder-size tools
wrapped --list
exits "wrapper: passes --list" "$EXIT_CLEAN"
wrapped --nope
broken "wrapper: an unknown option" --nope
nojq_bin "$tmp/no-node"; mkdir -p "$tmp/home"
out="$(HOME="$tmp/home" PATH="$tmp/no-node" "$BASH" "$WRAPPER" "$R" 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"
broken "wrapper without Node"
grep -qi 'node' <<<"$err" || fail "without Node: the message does not name Node: $err"
grep -qi 'not checked' <<<"$err" || fail "without Node: the message does not say the structure was not checked: $err"

rm -f "${R:?}/${CONFIG_NAME:?}"
mkdir -p "$R/conf"
echo '{"layout":{"profile":"scripts"}}' >"$R/conf/structure.json"
printf '{"version":1,"exceptions":[],"violations":[%s]}\n' "$(violation folder-size tools "$OVER")" >"$R/conf/$BASELINE_NAME"
run --config "$R/conf/structure.json"
clean "--config, with the baseline next to it"
printf '{"version":1,"exceptions":[],"violations":[]}\n' >"$R/conf/empty.json"
run --config "$R/conf/structure.json" --baseline "$R/conf/empty.json"
finds "--baseline" folder-size tools
exit "$fails"
