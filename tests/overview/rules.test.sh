#!/usr/bin/env bash
# The rules of the overview scripts: classes of files, facts, reading order, intent, the import map, diagrams and the check of
# notes (fixtures/overview/rules/check.mjs, one "ok" or "FAIL" line per check), then the errors a person sees on the command line.
source "$(dirname "$0")/../lib/lib.sh"
readonly WANT_CHECKS=93 TWO_DOTS_NUMBER=2
cd "$src" || exit 1
scripts="$src/kit/skills/playtest/scripts"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

res="$(node "$src/tests/fixtures/overview/rules/check.mjs" "$scripts" 2>&1)"; rc=$?
grep -v '^ok ' <<<"$res" | sed 's/^/  /'
check "rule checks" 0 "$rc"
n="$(grep -c '^ok ' <<<"$res")"
[ "$n" = "$WANT_CHECKS" ] || { echo "  rule checks: $n checks passed, want $WANT_CHECKS"; fails=$((fails+1)); }

r="$tmp/repo"; mkdir -p "$r/docs/deep"
git -C "$r" init -q -b main; git -C "$r" config user.email t@example.com; git -C "$r" config user.name t
git -C "$r" config diff.noprefix true   # the owner's own diff settings must not change a path
printf 'one\n' >"$r/a.js"; git -C "$r" add -A; git -C "$r" commit -q -m "Start"
git -C "$r" checkout -q -b feat/greeting
printf 'two\n' >"$r/a.js"; printf '# Why\nGreet people.\n' >"$r/docs/deep/2026-greeting.md"; git -C "$r" add -A; git -C "$r" commit -q -m "Greet people by name"
git -C "$r" checkout -q main; printf 'x\n' >"$r/b.js"; git -C "$r" add -A; git -C "$r" commit -q -m "Base moved on"; git -C "$r" checkout -q feat/greeting
get() { node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));console.log(JSON.stringify((new Function("r","return "+process.argv.at(-1)))(r)))' "$1" "$2"; }
overview() { (cd "$r" && node "$scripts/overview.mjs" "$@" --out "$tmp/out" 2>&1); }

overview --git main...feat/greeting >/dev/null; check "result name from the branch" 0 $?
j="$tmp/out/overview-greeting.json"
contains "diff.noprefix: real paths" '["a.js","docs/deep/2026-greeting.md"]' "$(get "$j" 'r.files.map((f) => f.path)')"
contains "spec found by the branch name" '["spec","docs/deep/2026-greeting.md"]' "$(get "$j" '[r.intent.status, r.intent.sources[0].source]')"
contains "title from the only commit" '"Greet people by name"' "$(get "$j" 'r.pr.title')"
overview --git main..feat/greeting --number "$TWO_DOTS_NUMBER" >/dev/null
contains "two dots compare with the base itself" '"b.js"' "$(get "$tmp/out/overview-2.json" 'r.files.map((f) => f.path)')"

# Branch names in another script keep their own result file, and the title is the newest commit's.
for name in feat/Фіча fix/оплата; do
  git -C "$r" checkout -q -b "$name" main; printf '%s\n' "$name" >"$r/c.js"; git -C "$r" add -A; git -C "$r" commit -q -m "First on $name"
  printf 'more\n' >>"$r/c.js"; git -C "$r" commit -q -am "Last on $name"
  overview --git "main...$name" >/dev/null; check "result for $name" 0 $?
done
contains "Cyrillic branch: own file" '"Last on feat/Фіча"' "$(get "$tmp/out/overview-фіча.json" 'r.pr.title')"
contains "second Cyrillic branch: own file" '"Last on fix/оплата"' "$(get "$tmp/out/overview-оплата.json" 'r.pr.title')"
git -C "$r" checkout -q feat/greeting

# One line that says what is wrong, no stack trace, exit 1, nothing written.
rm -r "$tmp/out"
refuse() {   # refuse LABEL WANTED_TEXT ARGS...
  local label="$1" want="$2" out rc; shift; shift
  out="$(overview "$@")"; rc=$?
  check "$label" 1 "$rc"; contains "$label" "$want" "$out"; lacks "$label: no stack trace" "    at " "$out"
}
: >"$tmp/empty.diff"; echo "hello" >"$tmp/text.diff"; echo '{ "version": 0 }' >"$tmp/config.jsonc"
refuse "no source" "usage:"
refuse "an option without its value" "--spec needs a value" --git main...feat/greeting --spec
refuse "a range without dots" "A...B" --git main
refuse "a range that is an option" "--git needs a value" --git --output=x...y
refuse "a range that starts with one dash" "A...B" --git "-x...main"
refuse "an unknown commit" "not a commit" --git main...nope
refuse "a name with a path" "--number" --git main...feat/greeting --number ../x
refuse "an empty diff" "empty" --diff-file "$tmp/empty.diff"
refuse "a file that is no diff" "not a git diff" --diff-file "$tmp/text.diff"
refuse "a missing file" "cannot read" --diff-file "$tmp/none.diff"
refuse "another config version" "version" --git main...feat/greeting --config "$tmp/config.jsonc"
[ ! -e "$tmp/out" ] || { echo "  a refused run left files behind: $(ls "$tmp/out")"; fails=$((fails+1)); }

exit "$fails"
