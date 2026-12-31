#!/usr/bin/env bash
# code-checks.mjs literals and literals-baseline.json: new, moved, renamed, fewer and stale cases; --update-baseline
# adopts, only lowers and re-paths, and refuses anything new; nothing else writes. A bad baseline ends it with exit 2.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly TWO=2 THREE=3 FOUR=4 SEVEN=7 EIGHT=8

# refuses LABEL: --update-baseline exits 1 and leaves the file
refuses() {
  cp "$R/$LITERALS_BASELINE" "$tmp/before"
  run --update-baseline
  exits "$1: update refuses" "$EXIT_FINDINGS"
  cmp -s "$tmp/before" "$R/$LITERALS_BASELINE" || fail "$1: a refused update changed the file"
}

new_repo new
calls a.py open "$TWO"
stage
run
exits "a new case" "$EXIT_FINDINGS"
finds "first occurrence" "a.py:1"
finds "second occurrence" "a.py:$TWO"
total "one line per occurrence" "$TWO"
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "a plain run wrote a baseline"
run --list
exits "--list exits clean" "$EXIT_CLEAN"
contains "--list shows the case" "a.py:$TWO" "$out"
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "--list wrote a baseline"

# adoption
calls z.py last 1
calls sub/b.py open 1
stage
run --update-baseline
exits "adoption" "$EXIT_CLEAN"
is "count per path" "a.py:$TWO sub/b.py:1" "$(entries open)"
is "the other value" "z.py:1" "$(entries last)"
is "version and rule" "1 literal" "$(node -e 'const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
  process.stdout.write(`${d.version} ${[...new Set(d.violations.map((v) => v.rule))].join(",")}`);' "$R/$LITERALS_BASELINE")"
is "one entry per line" "$THREE" "$(grep -c '"rule"' "$R/$LITERALS_BASELINE")"
paths="$(grep '"rule"' "$R/$LITERALS_BASELINE" | grep -oE '(a|z|sub/b)\.py')"
is "entries are sorted by path" $'a.py\nsub/b.py\nz.py' "$paths"
run
clean "everything baselined"
run --list
is "--list marks baselined cases" "$FOUR" "$(grep -cF '(baseline)' <<<"$out")"
cp "$R/$LITERALS_BASELINE" "$tmp/first"
run --update-baseline
exits "writing twice" "$EXIT_CLEAN"
cmp -s "$tmp/first" "$R/$LITERALS_BASELINE" || fail "writing twice changes the file"

# line shifts, moves and renames pass a plain run and write nothing
{ printf '# first\n# second\n\n'; cat "$R/a.py"; } >"$tmp/shifted"; cp "$tmp/shifted" "$R/a.py"
run; clean "lines moved within a file"
git -C "$R" mv -f sub/b.py sub/c.py
run; clean "a renamed file"
printf 'send("open")\n' >>"$R/z.py"
: >"$R/sub/c.py"
stage
run; clean "a case moved to another file"
cmp -s "$tmp/first" "$R/$LITERALS_BASELINE" || fail "a plain run changed the baseline"
run --update-baseline
exits "update re-paths" "$EXIT_CLEAN"
is "re-pathed" "a.py:$TWO z.py:1" "$(entries open)"
run; clean "after re-pathing"

# more than the total: only the paths that grew are reported
new_repo grown
calls a.py open "$SEVEN"
calls b.py other 1
stage
run --update-baseline
printf 'send("open")\n' >>"$R/b.py"
run
exits "one more case" "$EXIT_FINDINGS"
finds "the occurrence in the path that grew" "b.py:$TWO"
no_path "a path that did not grow" a.py
says "with the counts" literal "b.py:$TWO" "$EIGHT" "$SEVEN"
no_path "another key in the grown file" "b.py:1"
refuses "one more case"
printf 'send("brand")\n' >>"$R/a.py"
git -C "$R" checkout -q -- b.py
run; finds "a new key" "a.py:$EIGHT"
refuses "a new key"

# fewer is stale until the baseline is lowered
new_repo stale
calls a.py open "$THREE"
calls gone.py bye 1
stage
run --update-baseline
calls a.py open 1
git -C "$R" rm -qf gone.py
cp "$R/$LITERALS_BASELINE" "$tmp/before"
run
exits "fewer cases" "$EXIT_FINDINGS"
says "a lower count is stale" stale-baseline open --update-baseline
says "a fixed case is stale" stale-baseline bye --update-baseline
no_rule "fewer: nothing is new" literal
run --list
cmp -s "$tmp/before" "$R/$LITERALS_BASELINE" || fail "a plain run or --list changed a stale baseline"

# stale and new together: still refused, the file stays
calls b.py fresh 1
stage
refuses "lower and new at once"
git -C "$R" rm -qf b.py
run --update-baseline
exits "update after fixing" "$EXIT_CLEAN"
is "the count goes down" "a.py:1" "$(entries open)"
is "what is gone is dropped" none "$(entries bye)"
run; clean "after the update"

# a baseline the command cannot use
new_repo bad
calls a.py open 1
stage
for content in 'not json' '{"version":"old","violations":[]}' '{"version":1}' '{"version":1,"violations":[{"rule":"literal"}]}' \
  '{"version":1,"violations":[{"rule":"literal","path":"a.py","key":"open","count":"many"}]}' ''; do
  printf '%s\n' "$content" >"$R/$LITERALS_BASELINE"
  run; broken "bad baseline '$content'" "$LITERALS_BASELINE"
  run --update-baseline; broken "bad baseline '$content', update" "$LITERALS_BASELINE"
  is "bad baseline '$content' is not rewritten" "$content" "$(<"$R/$LITERALS_BASELINE")"
done
exit $((fails > 0))
