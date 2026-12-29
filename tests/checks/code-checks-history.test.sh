#!/usr/bin/env bash
# code-checks.mjs baseline-growth: literals-baseline.json against the same file at merge-base(base, HEAD), so a hand edit
# cannot grow it. Which base, adoption, and missing history (a note, or exit 2 in CI).
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly TWO=2
readonly HOW_TO_FETCH='GIT_DEPTH|fetch-depth|--unshallow'
# adopted NAME: two cases of "open" on main, baselined there, work on a branch
adopted() {
  new_repo "$1"
  calls a.py open "$TWO"
  stage
  run --update-baseline
  base_commit
}
# grow: one more case and its hand-written entry
grow() { printf 'send("open")\n' >>"$R/a.py"; bump open 1; stage; }

adopted grown
run; clean "an untouched branch"
grow
run
exits "a hand-raised count" "$EXIT_FINDINGS"
says "a hand-raised count is growth" baseline-growth open
no_rule "the case itself matches the baseline" literal
commit grown
run
says "committed on the branch, still growth" baseline-growth open

# a hand edit that only moves an entry is no growth
adopted moved
git -C "$R" mv a.py b.py
bump open 0 b.py
run; clean "a re-pathed entry"

# a new key written by hand
adopted newkey
calls b.py brand 1
stage
run --update-baseline
exits "update itself refuses" "$EXIT_FINDINGS"
node -e 'const fs = require("fs"); const file = process.argv[1]; const data = JSON.parse(fs.readFileSync(file, "utf8"));
  data.violations.push({ ...data.violations[0], path: "b.py", key: data.violations[0].key.replace("open", "brand"), count: 1 });
  fs.writeFileSync(file, JSON.stringify(data));' "$R/$LITERALS_BASELINE"
run
says "a hand-written entry is growth" baseline-growth brand

# adoption: no baseline at the base
new_repo adoption
calls a.py open "$TWO"
base_commit
run --update-baseline
run; clean "no baseline at the base"

# which base: --base, then agent-kit.json base, then the dev branch, then origin/main, then main
adopted bases
grow
commit grown
git -C "$R" branch later
run; says "no origin: the local main" baseline-growth open
run --base later; clean "--base wins"
git -C "$R" remote add origin "$tmp/nowhere"
git -C "$R" update-ref refs/remotes/origin/main later
git -C "$R" update-ref refs/remotes/origin/dev main
run; clean "with an origin: origin/main"
settings '{"environments":{"dev":{"branch":"dev"}}}'
run; says "the dev branch of origin" baseline-growth open
settings '{"base":"later","environments":{"dev":{"branch":"dev"}}}'
run; clean "agent-kit.json base comes before the dev branch"

# the merge base, not the tip of the base branch
adopted fork
git -C "$R" checkout -q main
printf 'send("open")\n' >>"$R/a.py"; bump open 1
commit "main grows"
git -C "$R" checkout -q work
grow
run
says "what the base branch added later does not count" baseline-growth open

# no history: the other checks still run, with a note; CI must have the history
adopted nobase
grow
for value in "" false 0; do
  CI="$value" run --base no-such-ref
  clean "no base, CI='$value'"
  contains "no base, CI='$value': a note" "$NOTE_PREFIX" "$all"
done
CI=true run --base no-such-ref
broken "no base in CI"
grep -qE -- "$HOW_TO_FETCH" <<<"$err" || fail "no base in CI: does not say how to fetch the history: $err"
printf 'send("open")\n' >>"$R/a.py"
run --base no-such-ref
exits "no base: a new case still fails" "$EXIT_FINDINGS"

commit settled
git -C "$R" clone -q --depth 1 --no-single-branch --branch work "file://$R" "$tmp/shallow" 2>/dev/null
R="$tmp/shallow"
CI=true run
broken "shallow clone in CI"
exit $((fails > 0))
