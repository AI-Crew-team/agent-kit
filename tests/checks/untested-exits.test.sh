#!/usr/bin/env bash
# kit/bin/gates/untested-exits (bash wrapper) and untested-exits.mjs (node): lines a change adds that raise an error
# and that no test ran, from `git diff -U0 BASE...HEAD` and an lcov file. Report only: exit 0 unless the input is bad.
# Fixture repo, lcov files and adapters are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly LINE_NEVER=9
readonly LIMIT_NEVER=9
readonly LINE_NOT_MEASURED=10
readonly VALUE_NOT_MEASURED=5
readonly LINE_OTHER_FILE=2
readonly LINE_COVERED_ADDED=3
readonly LINE_COVERED_LAST=8
readonly LINE_OLD_RAISE=2
readonly LINE_NO_RAISE=11
readonly WANT_NOT_MEASURED=2
readonly WANT_COVERED=2
readonly SHOW_BYTES=400
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ue="$src/kit/bin/gates/untested-exits"; mjs="$src/kit/bin/gates/untested-exits.mjs"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
git -C "$repo" remote add origin "$tmp/origin.git"   # a remote named origin, so the default base stays origin/<branch> (the refs below fake its fetches)
mkdir -p "$repo/src"
cat >"$repo/src/app.ts" <<'T'
export function a(x) {
  if (x === undefined) throw new Error("undef");
  return x + 1;
}
T
git -C "$repo" add src; git -C "$repo" commit -q -m base
git -C "$repo" checkout -q -b feature
cat >"$repo/src/app.ts" <<'T'
export function a(x) {
  if (x === undefined) throw new Error("undef");
  if (x === null) throw new Error("null");
  return x + 1;
}

export function b(x) {
  if (x < 0) throw new Error("negative");
  if (x > 9) throw new Error("too big");
  if (x === 5) throw new Error("five");
  return x * 2;
}
T
printf 'export const z = 1;\nthrow new Error("other");\n' >"$repo/src/other.ts"
git -C "$repo" add src; git -C "$repo" commit -q -m change
# main moves on after the branch point: its added raise line is not part of the change (BASE...HEAD)
git -C "$repo" checkout -q main
echo 'throw new Error("main only");' >"$repo/src/mainonly.ts"
git -C "$repo" add src; git -C "$repo" commit -q -m "main moves"
git -C "$repo" checkout -q feature

# app.ts: line 2 (old) never ran; line 3 covered; 8 covered (with an lcov checksum); 9 never ran; 10 has no DA; 11 never ran but is no raise.
mk_lcov() {   # mk_lcov FILE SF-PREFIX
  cat >"$1" <<L
TN:
SF:$2src/app.ts
DA:1,1
DA:2,0
DA:3,5
DA:4,5
DA:5,5
DA:7,1
DA:8,2,abcd
DA:9,0
DA:11,0
end_of_record
TN:
SF:$2src/unrelated.ts
DA:1,0
end_of_record
L
}
mk_lcov "$tmp/abs.lcov" "$repo/"
mk_lcov "$tmp/prefixed.lcov" "/ci/build/"
mk_lcov "$tmp/rel.lcov" ""
pat='throw new Error'
want_never="src/app.ts:$LINE_NEVER  never-ran  if (x > $LIMIT_NEVER) throw new Error(\"too big\");"
want_nm1="src/app.ts:$LINE_NOT_MEASURED  not-measured  if (x === $VALUE_NOT_MEASURED) throw new Error(\"five\");"
want_nm2="src/other.ts:$LINE_OTHER_FILE  not-measured  throw new Error(\"other\");"
want_sum="untested-exits: 1 never ran, $WANT_NOT_MEASURED not measured, $WANT_COVERED covered"

in_repo() { ( cd "$repo" && "$@" 2>&1 ); }
line_in()  { grep -qxF -- "$2" <<<"$3" || { echo "  $1: no line '$2' in: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
not_in()   { ! grep -qF -- "$2" <<<"$3" || { echo "  $1: output has '$2'"; fails=$((fails+1)); }; }
expect_report() {   # expect_report LABEL OUTPUT
  line_in "$1: never-ran" "$want_never" "$2"
  line_in "$1: not-measured, no DA line" "$want_nm1" "$2"
  line_in "$1: not-measured, file not in lcov" "$want_nm2" "$2"
  line_in "$1: summary" "$want_sum" "$2"
  not_in "$1: covered added line (3) is not printed" "src/app.ts:$LINE_COVERED_ADDED " "$2"
  not_in "$1: covered added line (8) is not printed" "src/app.ts:$LINE_COVERED_LAST " "$2"
  not_in "$1: old raise line (2) is not printed" "src/app.ts:$LINE_OLD_RAISE " "$2"
  not_in "$1: added line without a raise (11) is not printed" "src/app.ts:$LINE_NO_RAISE " "$2"
  not_in "$1: lines of the base branch only" "mainonly" "$2"
  not_in "$1: file only in lcov" "unrelated" "$2"
}

# --- flags only ------------------------------------------------------------------------------------------
out="$(in_repo "$ue" --base main --lcov "$tmp/abs.lcov" --pattern "$pat")"; rc=$?; check "absolute SF paths" 0 "$rc"
expect_report "absolute SF" "$out"
out="$(in_repo "$ue" --base main --lcov "$tmp/prefixed.lcov" --pattern "$pat" --strip /ci/build/)"; rc=$?; check "strip prefix" 0 "$rc"
expect_report "strip" "$out"
out="$(in_repo "$ue" --base main --lcov "$tmp/rel.lcov" --pattern "$pat")"; rc=$?; check "repo-relative SF paths" 0 "$rc"
expect_report "relative SF" "$out"
out="$(in_repo "$ue" --base main --lcov "$tmp/abs.lcov" --pattern 'NOTHING_MATCHES_THIS')"; rc=$?; check "no added line matches" 0 "$rc"
line_in "nothing matched: summary" "untested-exits: 0 never ran, 0 not measured, 0 covered" "$out"

# --- the adapter fills missing flags ----------------------------------------------------------------------
adapter="$tmp/adapter.json"
export AGENT_KIT_PROJECT="$adapter"
jq -n --arg l "$tmp/prefixed.lcov" --arg p "$pat" '{base: "main", raise_pattern: $p, coverage: {lcov: $l, strip: "/ci/build/"}}' >"$adapter"
out="$(in_repo "$ue")"; rc=$?; check "all four from the adapter" 0 "$rc"
expect_report "adapter" "$out"
jq -n --arg l "$tmp/prefixed.lcov" '{base: "nowhere", raise_pattern: "NOMATCH_XYZ", coverage: {lcov: "/no/such.lcov", strip: "/wrong/"}}' >"$adapter"
out="$(in_repo "$ue" --base main --lcov "$tmp/prefixed.lcov" --pattern "$pat" --strip /ci/build/)"; rc=$?; check "flags beat the adapter" 0 "$rc"
expect_report "flags over adapter" "$out"

# --- --run produces the lcov first ---------------------------------------------------------------------------------
gen="$tmp/generated.lcov"; marker="$tmp/cmd-ran"
jq -n --arg c "cp $tmp/prefixed.lcov $gen; echo x >$marker" --arg l "$gen" --arg p "$pat" \
  '{base: "main", raise_pattern: $p, coverage: {command: $c, lcov: $l, strip: "/ci/build/"}}' >"$adapter"
out="$(in_repo "$ue")"; rc=$?; check "missing lcov without --run" "$EXIT_USAGE" "$rc"
[ ! -e "$marker" ] || { echo "  coverage.command ran without --run"; fails=$((fails+1)); }
out="$(in_repo "$ue" --run)"; rc=$?; check "--run" 0 "$rc"
[ -e "$marker" ] || { echo "  --run did not run coverage.command"; fails=$((fails+1)); }
expect_report "--run" "$out"

# --- the node script reads no adapter -------------------------------------------------------------------------------------
jq -n '{base: "nowhere", raise_pattern: "NOMATCH_XYZ", coverage: {lcov: "/no/such.lcov", strip: "/wrong/"}}' >"$adapter"
out="$(in_repo node "$mjs" --base main --lcov "$tmp/prefixed.lcov" --pattern "$pat" --strip /ci/build/)"; rc=$?; check "mjs with explicit flags" 0 "$rc"
expect_report "mjs" "$out"
jq -n --arg p "$pat" '{raise_pattern: $p}' >"$adapter"
out="$(in_repo node "$mjs" --base main --lcov "$tmp/abs.lcov")"; rc=$?; check "mjs ignores raise_pattern in the adapter" "$EXIT_USAGE" "$rc"
unset AGENT_KIT_PROJECT

# --- bad input: exit 2 ---------------------------------------------------------------------------------------------------------------
out="$(in_repo "$ue" --base main --lcov "$tmp/missing.lcov" --pattern "$pat")"; rc=$?; check "lcov file missing" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  missing lcov: no message"; fails=$((fails+1)); }
out="$(in_repo "$ue" --base no-such-ref --lcov "$tmp/abs.lcov" --pattern "$pat")"; rc=$?; check "unknown base" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  unknown base: no message"; fails=$((fails+1)); }
out="$(in_repo "$ue" --lcov "$tmp/abs.lcov" --pattern "$pat")"; rc=$?; check "no base flag, no adapter: origin/main does not exist here" "$EXIT_USAGE" "$rc"
out="$(in_repo "$ue" --base main --lcov "$tmp/abs.lcov")"; rc=$?; check "no pattern" "$EXIT_USAGE" "$rc"
contains "no pattern: names the key" "raise_pattern" "$out"; contains "no pattern: names the file" "agent-kit.json" "$out"
out="$(in_repo "$ue" --base main --pattern "$pat")"; rc=$?; check "no lcov" "$EXIT_USAGE" "$rc"
contains "no lcov: names the key" "coverage.lcov" "$out"; contains "no lcov: names the file" "agent-kit.json" "$out"
out="$(in_repo node "$mjs" --base main --lcov "$tmp/abs.lcov")"; rc=$?; check "mjs: no pattern" "$EXIT_USAGE" "$rc"
out="$(in_repo node "$mjs" --base no-such-ref --lcov "$tmp/abs.lcov" --pattern "$pat")"; rc=$?; check "mjs: unknown base" "$EXIT_USAGE" "$rc"
out="$(in_repo node "$mjs" --base main --lcov "$tmp/missing.lcov" --pattern "$pat")"; rc=$?; check "mjs: lcov missing" "$EXIT_USAGE" "$rc"

# --- the default base: origin/<environments.dev.branch> when the adapter sets it and nothing else names a base ---------
# origin/develop is the branch point (main~1), so the change is the same as against main. origin/main does not exist here.
git -C "$repo" update-ref refs/remotes/origin/develop main~1
jq -n --arg l "$tmp/prefixed.lcov" --arg p "$pat" \
  '{environments: {dev: {branch: "develop"}}, raise_pattern: $p, coverage: {lcov: $l, strip: "/ci/build/"}}' >"$adapter"
export AGENT_KIT_PROJECT="$adapter"
out="$(in_repo "$ue")"; rc=$?; check "dev branch default" 0 "$rc"
expect_report "dev branch default" "$out"
jq -n --arg l "$tmp/prefixed.lcov" --arg p "$pat" \
  '{base: "main", environments: {dev: {branch: "nodev"}}, raise_pattern: $p, coverage: {lcov: $l, strip: "/ci/build/"}}' >"$adapter"
out="$(in_repo "$ue")"; rc=$?; check "adapter base beats the dev branch" 0 "$rc"
expect_report "adapter base over dev branch" "$out"
jq -n --arg l "$tmp/prefixed.lcov" --arg p "$pat" \
  '{environments: {dev: {branch: "nodev"}}, raise_pattern: $p, coverage: {lcov: $l, strip: "/ci/build/"}}' >"$adapter"
out="$(in_repo "$ue" --base main)"; rc=$?; check "--base beats the dev branch" 0 "$rc"
expect_report "--base over dev branch" "$out"
out="$(in_repo "$ue")"; rc=$?; check "dev branch without a remote ref" "$EXIT_USAGE" "$rc"
contains "dev branch without a remote ref: names the ref" "origin/nodev" "$out"
unset AGENT_KIT_PROJECT

exit "$fails"
