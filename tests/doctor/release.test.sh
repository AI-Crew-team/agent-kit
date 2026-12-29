#!/usr/bin/env bash
# kit/bin/doctor on profiles installed from release copies: the release lines, the checkout
# warning, "kit is behind", a missing or changed copy, and running from a copy that has no git.
# Release copies are made by hand (git archive + RELEASE) and the manifest's release fields are set
# by hand, so these tests do not depend on update or on install's release fields.
# Never touches a real profile.
source "$(dirname "$0")/../lib/release-lib.sh"
readonly SHOW_LINES=5

d="$tmp/doc"; repo="$d/checkout"; export AGENT_KIT_RELEASES="$d/releases"; rel="$AGENT_KIT_RELEASES"
mkdir -p "$d"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" config commit.gpgsign false; git -C "$repo" config tag.gpgsign false; git -C "$repo" config core.hooksPath /dev/null
write_kit "$repo" 1
git -C "$repo" add -A; git -C "$repo" commit -q -m v1
doc()  { "$repo/kit/bin/doctor" "$@" 2>&1; }       # run from the checkout
rdoc() { local r="$1"; shift; "$rel/$r/kit/bin/doctor" "$@" 2>&1; }   # run from release copy $1
settags() {   # settags TAG...: exactly these tags exist in the checkout, all on HEAD
  local t
  for t in $(git -C "$repo" tag); do git -C "$repo" tag -d "$t" >/dev/null; done
  for t in "$@"; do git -C "$repo" tag "$t"; done
}
mkrel() {   # mkrel TAG: the release copy of a tag, read-only (rebuilds it if it exists)
  chmod -R u+w "$rel/$1" 2>/dev/null; rm -rf "${rel:?}/$1"
  mkdir -p "$rel/$1"; git -C "$repo" archive "$1" kit | tar -x -C "$rel/$1"
  write_release "$rel/$1" "$1" "$(git -C "$repo" rev-parse "$1^{commit}")"
  chmod -R a-w "$rel/$1"
}
profile_from() {   # profile_from NAME RELEASE-TAG PREVIOUS-TAG: installed from a copy, release fields set by hand
  new_profile "$1"; local m="$prof/.agent-kit/manifest.json"
  "$rel/$2/kit/bin/install" --profile "$prof" >/dev/null 2>&1 || fail "fixture: install from $2 failed"
  jq --arg r "$2" --arg p "$3" '.release = $r | .kit_rev = "abc1234" | if $p == "" then . else .previous_release = $p end' "$m" >"$m.new" && mv "$m.new" "$m"
}
line_with() {   # line_with REGEX TEXT: lines that match, minus lines that show a path
  grep -E -- "$1" <<<"$2" | grep -v '/' || true
}

settags v1.7.0 v1.8.0 v1.9.0 v1.10.0
for t in v1.7.0 v1.8.0 v1.9.0 v1.10.0; do mkrel "$t"; done
out="$(doc)"; check "fixture kit is healthy" 0 $?; [ -z "$out" ] && fail "fixture: doctor printed nothing"

# 1. Installed from the working checkout: a warning, not a failure.
new_profile d1
"$repo/kit/bin/install" --profile "$prof" >/dev/null 2>&1 || fail "fixture: install from the checkout failed"
out="$(doc --profile "$prof")"; rc=$?; check "installed from the checkout" 0 "$rc"
grep -qiE '^  warn installed from a working checkout' <<<"$out" || fail "checkout install: no warning about the working checkout: $(grep -E 'warn|FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
lacks "checkout install is not behind" "kit is behind" "$out"

# 2. Installed from release v1.9.0 (previous v1.8.0); the checkout has v1.10.0 (version sort: 10 > 9).
profile_from d2 v1.9.0 v1.8.0
out="$(doc --profile "$prof")"; rc=$?; check "release install, checkout has a newer tag" 0 "$rc"
[ -n "$(line_with 'v1\.9\.0' "$out" | grep -viE 'previous|behind' | grep -iE 'release|installed')" ] || fail "no line naming the installed release v1.9.0: $(grep -E 'v1\.' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
[ -n "$(line_with 'v1\.8\.0' "$out" | grep -iE 'previous')" ] || fail "no line naming the previous release v1.8.0: $(grep -E 'v1\.' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
[ -n "$(line_with 'v1\.7\.0' "$out")" ] || fail "release folder v1.7.0 is not listed: $(grep -E 'v1\.' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
grep -qiE '^  warn .*kit is behind' <<<"$out" || fail "no 'kit is behind' warning (installed v1.9.0, checkout has v1.10.0): $(grep -E 'warn|FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
behind="$(grep -iE '^  warn kit is behind' <<<"$out")"
grep -qi 'checkout' <<<"$behind" || fail "the behind line does not say the newer tag is in the kit checkout: $behind"
grep -qF 'v1.10.0' <<<"$behind" || fail "the behind line does not name the newest tag v1.10.0: $behind"
! grep -qE '^  warn installed from a working checkout' <<<"$out" || fail "release install: warned about a working checkout"

# 3. Not behind: same version, a lower version sorting after it as text, release candidates.
settags v1.9.0 v1.10.0 v1.11.0-rc1
profile_from d3 v1.10.0 ""
out="$(doc --profile "$prof")"; rc=$?; check "installed v1.10.0, checkout has v1.9.0 and an rc" 0 "$rc"
lacks "v1.10.0 is not behind v1.9.0 or an rc" "kit is behind" "$out"
[ -n "$(line_with 'v1\.10\.0' "$out" | grep -iE 'release|installed')" ] || fail "no line naming the installed release v1.10.0"
settags v1.9.0 v1.10.0-rc1
profile_from d3b v1.9.0 ""
out="$(doc --profile "$prof")"; rc=$?; check "installed v1.9.0, checkout has only a newer rc" 0 "$rc"
lacks "a newer rc does not make the kit behind" "kit is behind" "$out"
settags v1.7.0 v1.8.0 v1.9.0 v1.10.0

# 4. The manifest's kit folder is missing.
profile_from d4 v1.9.0 ""
m="$prof/.agent-kit/manifest.json"; jq --arg k "$d/nowhere/kit" '.kit = $k' "$m" >"$m.new" && mv "$m.new" "$m"
out="$(doc --profile "$prof")"; rc=$?; check "manifest kit folder missing" 1 "$rc"
grep -qE '^  FAIL .*nowhere' <<<"$out" || fail "missing kit folder: no FAIL line naming it: $(grep -E 'FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"

# 5. The release copy was changed after it was built (a file no link or hook covers).
profile_from d5 v1.9.0 ""
chmod u+w "$rel/v1.9.0/kit/docs/note.txt"; echo tampered >>"$rel/v1.9.0/kit/docs/note.txt"; chmod a-w "$rel/v1.9.0/kit/docs/note.txt"
out="$(doc --profile "$prof")"; rc=$?; check "release copy changed (run from the checkout)" 1 "$rc"
grep -qiE '^  FAIL .*(hash|changed|differs|modified|mismatch)' <<<"$out" || fail "changed copy: no FAIL line about it: $(grep -E 'FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
out="$(rdoc v1.9.0 --profile "$prof")"; rc=$?; check "release copy changed (run from the copy)" 1 "$rc"
grep -qiE '^  FAIL .*(hash|changed|differs|modified|mismatch)' <<<"$out" || fail "changed copy, run from it: no FAIL line about it: $(grep -E 'FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
mkrel v1.9.0

# 6. Run from a release copy (no git): checkout-only checks are skipped with a printed line, not failed.
profile_from d6 v1.9.0 v1.8.0
out="$(rdoc v1.9.0 --profile "$prof")"; rc=$?; check "doctor run from a release copy" 0 "$rc"
[ -n "$(grep -iE 'skipped' <<<"$out" | grep -viE 'skill lint')" ] || fail "no 'skipped' line for the checkout-only checks: $(grep -E 'skip|warn|FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
lacks "no 'behind' check without a checkout" "kit is behind" "$out"
! grep -qE '^  FAIL' <<<"$out" || fail "doctor from a release copy failed: $(grep -E 'FAIL' <<<"$out" | head -n "$SHOW_LINES" | tr '\n' '|')"
! grep -qiE '^  warn installed from a working checkout' <<<"$out" || fail "release install: warned about a working checkout"
[ -n "$(line_with 'v1\.8\.0' "$out" | grep -iE 'previous')" ] || fail "run from a copy: no line naming the previous release v1.8.0"

# 7. The command doctor names for an update is one that works on this copy of the kit. This copy has no remote named
# origin, so update --tag would refuse every tag: doctor names install, and says what is missing.
new_profile d7
"$repo/kit/bin/install" --profile "$prof" >/dev/null 2>&1 || fail "fixture: install from the checkout failed"
out="$(doc --profile "$prof")"
contains "checkout without origin: the command" "$repo/kit/bin/install --profile $prof" "$out"
contains "checkout without origin: what is missing" "no remote named origin" "$out"
lacks "checkout without origin: no update command" "update --tag" "$out"
profile_from d7b v1.9.0 ""
out="$(doc --profile "$prof")"; behind="$(grep -E 'kit is behind' <<<"$out")"
contains "behind without origin: the command" "$repo/kit/bin/install --profile $prof" "$behind"
contains "behind without origin: what is missing" "no remote named origin" "$behind"
"$repo/kit/bin/install" --profile "$prof" >/dev/null 2>&1; check "the named command works" 0 $?

# With an origin that has the tag, the full update command, and it works.
git clone -q --bare "$repo" "$d/origin.git"; git -C "$repo" remote add origin "$d/origin.git"
profile_from d7c v1.9.0 ""
out="$(doc --profile "$prof")"; behind="$(grep -E 'kit is behind' <<<"$out")"
contains "behind: the whole command" "$repo/kit/bin/update --tag v1.10.0 --profile $prof" "$behind"
"$repo/kit/bin/update" --tag v1.10.0 --profile "$prof" >/dev/null 2>&1; check "the named update works" 0 $?
# A newest tag that origin does not have: update would refuse it.
git -C "$repo" tag v9.0.0; profile_from d7f v1.9.0 ""
out="$(doc --profile "$prof")"; behind="$(grep -E 'kit is behind' <<<"$out")"
contains "tag only here: the command" "$repo/kit/bin/install --profile $prof" "$behind"; contains "tag only here: why" "v9.0.0 is not on origin" "$behind"
git -C "$repo" tag -d v9.0.0 >/dev/null
# An origin that does not answer: the command, and that it could not be checked.
git -C "$repo" remote set-url origin "$d/gone.git"
out="$(doc --profile "$prof")"; contains "origin silent" "origin did not answer" "$(grep -E 'kit is behind' <<<"$out")"
git -C "$repo" remote set-url origin "$d/origin.git"
# A path with a space: the printed command runs as it is.
profile_from "d7 g" v1.9.0 ""
out="$(doc --profile "$prof")"; cmd="$(sed -n 's/.*kit is behind.*; to install release [^ ]* run //p' <<<"$out")"
bash -c "$cmd" >/dev/null 2>&1; check "the named command with a space in the path" 0 $?
# The copy the profile came from is gone: the command names this one.
new_profile d7h; "$repo/kit/bin/install" --profile "$prof" >/dev/null 2>&1
m="$prof/.agent-kit/manifest.json"; jq --arg k "$d/nowhere/kit" '.kit = $k' "$m" >"$m.new" && mv "$m.new" "$m"
out="$(doc --profile "$prof")"; contains "copy gone: a command that is there" "run $repo/kit/bin/update --tag" "$out"; lacks "copy gone: not from there" "run $d/nowhere" "$out"
new_profile d7d
"$repo/kit/bin/install" --profile "$prof" >/dev/null 2>&1
out="$(doc --profile "$prof")"; contains "checkout: the whole command" "$repo/kit/bin/update --tag v1.10.0 --profile $prof" "$out"
# No release tag yet: there is nothing to update to.
settags
out="$(doc --profile "$prof")"; lacks "no tag: no update command" "update --tag" "$out"
contains "no tag: the command" "$repo/kit/bin/install --profile $prof" "$out"; contains "no tag: what is missing" "no release tag" "$out"
# A folder that is no git checkout (a downloaded copy): update cannot run from it.
mkdir "$d/plain"; cp -R "$repo/kit" "$d/plain/kit"
new_profile d7e
"$d/plain/kit/bin/install" --profile "$prof" >/dev/null 2>&1 || fail "fixture: install from a plain folder failed"
out="$("$d/plain/kit/bin/doctor" --profile "$prof" 2>&1)"
contains "plain folder: the command" "$d/plain/kit/bin/install --profile $prof" "$out"; contains "plain folder: what is missing" "not a git checkout" "$out"
lacks "plain folder: no update command" "update --tag" "$out"

exit "$fails"
