#!/usr/bin/env bash
# kit/bin/update: what it refuses, with the profile and the release copies left as they were, and its bad calls.
# The fixture (kit/bin/install at v1, then the tags) is in tests/setup/update.sh; nothing real is touched.
# reads: kit/settings/claude/deny.json kit/tiers.json kit/budgets.json kit/models.json
# shellcheck disable=SC2034  # out="$(upd ...)" keeps output out of the log, read or not
# shellcheck source=../setup/update.sh
source "$(dirname "$0")/../setup/update.sh"

# --- 5. refusals leave the profile and <releases> as they were ----------------------
fx t5a
refuse "unknown tag" 'v9' 'unknown|not found|no such|not exist|no tag|missing|unpushed' --tag v9
# an unknown tag: one `git fetch --tags` in the source repo, then go on or say the tag does not exist
real_git="$(command -v git)"; mkdir -p "$tmp/gitspy"
printf '#!/bin/bash\nfor a in "$@"; do [ "$a" = fetch ] && echo "$*" >>"$GIT_SPY_LOG"; done\nexec "%s" "$@"\n' "$real_git" >"$tmp/gitspy/git"; chmod +x "$tmp/gitspy/git"
export GIT_SPY_LOG="$tmp/git-fetches"
spy_fetches() { [ -f "$GIT_SPY_LOG" ] && wc -l <"$GIT_SPY_LOG" | tr -d ' ' || echo 0; }
fx t5u1   # a tag that another clone pushed to origin and this checkout has not fetched
other="$d/other"; git clone -q "$origin" "$other" >/dev/null 2>&1; git -C "$other" tag v5 v2; git -C "$other" push -q origin v5 >/dev/null 2>&1
rm -f "$GIT_SPY_LOG"; out="$(PATH="$tmp/gitspy:$PATH" upd --tag v5)"; rc=$?; check "unknown tag that origin has: fetched, then installed" 0 "$rc"
check "unknown tag that origin has: one fetch" 1 "$(spy_fetches)"
contains "unknown tag that origin has: fetched the tags" "--tags" "$(cat "$GIT_SPY_LOG")"
jq_ok "unknown tag that origin has: the profile is on it" '.release == "v5"' "$(man)"
rm -f "$GIT_SPY_LOG"; out="$(PATH="$tmp/gitspy:$PATH" upd --tag v2)"; check "known tag: no fetch" 0 $?
check "known tag: no fetch ran" 0 "$(spy_fetches)"
fx t5moved   # another tag moved on origin: git's fetch fails, but the wanted tag came along
git -C "$repo" tag old v1; git -C "$repo" push -q origin old >/dev/null 2>&1
other="$d/other"; git clone -q "$origin" "$other" >/dev/null 2>&1; git -C "$other" tag -f old v2 >/dev/null; git -C "$other" tag v5 v2; git -C "$other" push -q -f origin old v5 >/dev/null 2>&1
! git -C "$repo" fetch -q --tags --dry-run origin >/dev/null 2>&1 || { echo "  fixture: the fetch does not fail"; fails=$((fails+1)); }
out="$(upd --tag v5)"; check "another tag moved: installed" 0 $?
jq_ok "another tag moved: the profile is on it" '.release == "v5"' "$(man)"
# git 2.51 and 2.52 bring no tag at all when one of them moved; this stand-in does the same for `fetch --tags`
mkdir -p "$tmp/git252"
printf '#!/bin/bash\nfor a in "$@"; do [ "$a" != --tags ] || { echo "would clobber existing tag" >&2; exit 1; }; done\nexec "%s" "$@"\n' "$real_git" >"$tmp/git252/git"; chmod +x "$tmp/git252/git"
fx t5moved252
other="$d/other"; git clone -q "$origin" "$other" >/dev/null 2>&1; git -C "$other" tag v5 v2; git -C "$other" push -q origin v5 >/dev/null 2>&1
out="$(PATH="$tmp/git252:$PATH" upd --tag v5)"; check "another tag moved, git 2.52: installed" 0 $?
jq_ok "another tag moved, git 2.52: the profile is on it" '.release == "v5"' "$(man)"
fx t5u2   # a tag nobody has
rm -f "$GIT_SPY_LOG"; bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(PATH="$tmp/gitspy:$PATH" upd --tag v9)"; rc=$?; check "tag nobody has: exit" "$EXIT_USAGE" "$rc"
matches "tag nobody has: says it does not exist" 'v9.*does not exist' "$out"
check "tag nobody has: one fetch" 1 "$(spy_fetches)"
same_snap "tag nobody has: profile" "$bp" "$(snap "$prof")"; same_snap "tag nobody has: releases" "$br" "$(snap "$rel")"
fx t5u3   # origin cannot be reached
git -C "$repo" remote set-url origin "$d/gone.git"
rm -f "$GIT_SPY_LOG"; bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(PATH="$tmp/gitspy:$PATH" upd --tag v9)"; rc=$?; check "offline: exit" "$EXIT_USAGE" "$rc"
matches "offline: a clear message" 'cannot reach origin|offline|could not fetch' "$out"
matches "offline: nothing changed, said so" 'nothing changed' "$out"
check "offline: one fetch" 1 "$(spy_fetches)"
same_snap "offline: profile" "$bp" "$(snap "$prof")"; same_snap "offline: releases" "$br" "$(snap "$rel")"
fx t5b
git -C "$repo" tag v3
refuse "unpushed tag" 'v3' 'origin|remote|push' --tag v3
fx t5c   # same name, different commit on origin
git -C "$repo" tag v4 "$(git -C "$repo" rev-parse v1)"
git -C "$repo" push -q origin "$(sha_of v2):refs/tags/v4" >/dev/null 2>&1
refuse "tag on another commit than origin's" 'v4' 'origin|remote|differ|mismatch|commit|same' --tag v4
fx t5d   # an existing copy with a changed file
out="$(upd --tag v2)"; check "t5d: first build" 0 $?
tamper v2 skills/alpha/SKILL.md
refuse "copy with a changed file" 'changed|hash|differs|modified|mismatch|tamper' 'v2' --tag v2
fx t5e   # an existing copy whose RELEASE names another commit
out="$(upd --tag v2)"; check "t5e: first build" 0 $?
chmod -R u+w "$rel/v2"; jq '.sha = "0000000000000000000000000000000000000000"' "$rel/v2/RELEASE" >"$rel/v2/RELEASE.new"; mv "$rel/v2/RELEASE.new" "$rel/v2/RELEASE"; chmod -R a-w "$rel/v2"
refuse "copy whose RELEASE sha is not the tag's" 'sha|commit|differs|mismatch|changed|tag' 'v2' --tag v2
fx t5f   # an existing copy whose RELEASE hash is wrong
out="$(upd --tag v2)"; check "t5f: first build" 0 $?
chmod -R u+w "$rel/v2"; jq '.hash = "deadbeef"' "$rel/v2/RELEASE" >"$rel/v2/RELEASE.new"; mv "$rel/v2/RELEASE.new" "$rel/v2/RELEASE"; chmod -R a-w "$rel/v2"
refuse "copy whose RELEASE hash is wrong" 'changed|hash|differs|modified|mismatch|tamper' 'v2' --tag v2
fx t5g   # rollback from a checkout install: nothing before
refuse "rollback, installed from the checkout" 'no previous release; reinstall from the checkout with kit/bin/install' '.' --rollback
fx t5h   # rollback after one release: still nothing before
out="$(upd --tag v1)"; check "t5h: v1" 0 $?
refuse "rollback, only one release" 'no previous release; reinstall from the checkout with kit/bin/install' '.' --rollback
fx t5i   # rollback to a copy that is gone
out="$(upd --tag v1)"; check "t5i: v1" 0 $?; out="$(upd --tag v2)"; check "t5i: v2" 0 $?
chmod -R u+w "$rel/v1"; rm -rf "$rel/v1"
refuse "rollback, previous copy missing" 'missing|not found|no such|gone|not exist' 'v1' --rollback
fx t5j   # rollback to a copy that fails its hash
out="$(upd --tag v1)"; check "t5j: v1" 0 $?; out="$(upd --tag v2)"; check "t5j: v2" 0 $?
tamper v1 skills/alpha/SKILL.md
refuse "rollback, previous copy changed" 'changed|hash|differs|modified|mismatch|tamper' 'v1' --rollback

# --- 5b. bad arguments: exit 2, nothing changed -----------------------------------------------------
fx t5k
bp="$(snap "$prof")"; br="$(snap "$rel")"
(cd "$tmp" && "$repo/kit/bin/update" --tag v2 >/dev/null 2>&1); check "no --profile" "$EXIT_USAGE" $?
(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" >/dev/null 2>&1); check "neither --tag nor --rollback" "$EXIT_USAGE" $?
(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" --tag v2 --rollback >/dev/null 2>&1); check "--tag and --rollback" "$EXIT_USAGE" $?
(cd "$tmp" && "$repo/kit/bin/update" --profile "$d/no-such-profile" --tag v2 >/dev/null 2>&1); check "profile folder missing" "$EXIT_USAGE" $?
(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" --tag v2 --frobnicate >/dev/null 2>&1); check "unknown flag" "$EXIT_USAGE" $?
(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" --tag >/dev/null 2>&1); check "--tag without a value" "$EXIT_USAGE" $?
same_snap "bad arguments: profile" "$bp" "$(snap "$prof")"; same_snap "bad arguments: releases" "$br" "$(snap "$rel")"

# --- 5c. runs only from a git working checkout ---------------------------------------------------------
fx t5l
mkdir -p "$d/nogit"; cp -R "$repo/kit" "$d/nogit/kit"
bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(cd "$tmp" && "$d/nogit/kit/bin/update" --profile "$prof" --tag v2 2>&1)"; rc=$?
rc_in "update from a copy without git" "$RC_REFUSED" "$rc"; matches "no checkout (message)" 'checkout|working|git' "$out"
same_snap "no checkout: profile" "$bp" "$(snap "$prof")"; same_snap "no checkout: releases" "$br" "$(snap "$rel")"
out="$(upd --tag v1)"; check "t5l: v1" 0 $?
bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(cd "$tmp" && "$rel/v1/kit/bin/update" --profile "$prof" --tag v2 2>&1)"; rc=$?
rc_in "update from a release copy" "$RC_REFUSED" "$rc"; matches "release copy (message)" 'checkout|working|git' "$out"
same_snap "from a release copy: profile" "$bp" "$(snap "$prof")"; same_snap "from a release copy: releases" "$br" "$(snap "$rel")"

[ "$fails" -eq 0 ] || { echo "--- update calls ---"; cat "$tmp/upd.log"; }
exit "$fails"
