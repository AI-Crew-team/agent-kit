#!/usr/bin/env bash
# kit/bin/update: moves a profile onto a release copy of the kit taken from a git tag.
# Fixture checkout with a bare origin and tags v1 and v2 (v2 adds a skill, removes one, changes a
# @KIT@ settings value and the rules text), all under mktemp. Never touches a real profile or the
# real ~/.local/share/agent-kit (HOME and AGENT_KIT_RELEASES point into the temp dir).
# shellcheck disable=SC2034  # out="$(upd ...)" keeps output out of the log, read or not
source "$(dirname "$0")/../lib/release-lib.sh"
source "$(dirname "$0")/../lib/dead-run.sh"
dead_run_tools "$tmp/tools"
readonly EXIT_USAGE=2
readonly SHA_BITS=256
readonly RC_REFUSED="1 2"
readonly KIT_V2=2
readonly SHIFT_REFUSE_ARGS=3
readonly KIT_REV_MIN_LENGTH=7
readonly KIT_REV_MAX_LENGTH=12
readonly LISTED_ENTRIES=3
readonly PERM_OWNER_WRITE="-200"
readonly PERM_GROUP_WRITE="-020"
readonly PERM_OTHER_WRITE="-002"

fx() {   # fx NAME: checkout + origin + tags, and a profile installed from the checkout at v1
  d="$tmp/$1"; mkdir -p "$d"
  repo="$d/checkout"; origin="$d/origin.git"; brain="$d/brain"
  export AGENT_KIT_RELEASES="$d/releases"; rel="$AGENT_KIT_RELEASES"
  git init -q --bare -b main "$origin"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
  git -C "$repo" config commit.gpgsign false; git -C "$repo" config tag.gpgsign false
  git -C "$repo" config core.hooksPath /dev/null
  git -C "$repo" remote add origin "$origin"
  write_kit "$repo" 1
  mkdir -p "$repo/brain"; echo private >"$repo/brain/private.md"; echo '# fixture' >"$repo/README.md"
  git -C "$repo" add -A; git -C "$repo" commit -q -m v1; git -C "$repo" tag v1
  git -C "$repo" push -q origin main v1 >/dev/null 2>&1
  mkdir -p "$brain/settings/claude"; echo '# index' >"$brain/index.md"; echo '- local rule' >"$brain/rules.local.md"
  echo '{"env": {"BRAIN_NOTE": "@BRAIN@/note"}}' >"$brain/settings/claude/mine.json"
  new_profile "$1/profile"
  "$repo/kit/bin/install" --profile "$prof" --brain "$brain" >/dev/null 2>&1 || fail "fixture: first install from the checkout failed"
  write_kit "$repo" "$KIT_V2"
  git -C "$repo" add -A; git -C "$repo" commit -q -m v2; git -C "$repo" tag -a v2 -m v2
  git -C "$repo" push -q origin main v2 >/dev/null 2>&1
}
# Run from outside the checkout: the script must find its checkout from its own path.
upd() { local o r; o="$(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" "$@" 2>&1)"; r=$?; { echo "\$ update $*  ($(basename "$d"), exit $r)"; echo "$o"; } >>"$tmp/upd.log"; echo "$o"; return "$r"; }
man() { echo "$prof/.agent-kit/manifest.json"; }
writable_entries() { find "$1" \( -perm "$PERM_OWNER_WRITE" -o -perm "$PERM_GROUP_WRITE" -o -perm "$PERM_OTHER_WRITE" \); }
state() {   # the kit's footprint in the profile, as the owner sees it
  local l
  for l in "$prof"/skills/*; do if [ -L "$l" ]; then echo "link $(basename "$l") -> $(readlink "$l")"; fi; done
  echo "settings: $(jq -S -c . "$prof/settings.json")"
  echo "AGENTS.md: $(cat "$prof/AGENTS.md" 2>&1)"; echo "CLAUDE.md: $(cat "$prof/CLAUDE.md" 2>&1)"
  echo "finder: $(cat "$prof/agents/finder.md" 2>&1)"
}
sha_of() { git -C "$repo" rev-parse "$1^{commit}"; }
refuse() {   # refuse LABEL REGEX1 REGEX2 ARGS...: exit 1 or 2, a message, and nothing changed
  local label="$1" r1="$2" r2="$3" out rc bp br; shift "$SHIFT_REFUSE_ARGS"
  bp="$(snap "$prof")"; br="$(snap "$rel")"
  out="$(upd "$@")"; rc=$?
  rc_in "$label" "$RC_REFUSED" "$rc"; matches "$label (message)" "$r1" "$out"; matches "$label (message)" "$r2" "$out"
  same_snap "$label: profile" "$bp" "$(snap "$prof")"; same_snap "$label: releases" "$br" "$(snap "$rel")"
}
tamper() {   # tamper TAG FILE-IN-COPY: change one file of a release copy and keep it read-only
  chmod -R u+w "$rel/$1"; echo tampered >>"$rel/$1/kit/$2"; chmod -R a-w "$rel/$1"
}

# --- 1. update --tag v2 -------------------------------------------------------------
fx t1
brain_env="$(jq -S -c '{BRAIN_DIR: .env.BRAIN_DIR, BRAIN_NOTE: .env.BRAIN_NOTE}' "$prof/settings.json")"
[ "$brain_env" = "{\"BRAIN_DIR\":\"$brain\",\"BRAIN_NOTE\":\"$brain/note\"}" ] || fail "fixture: brain settings not installed: $brain_env"
out="$(upd --tag v2)"; rc=$?; check "update --tag v2" 0 "$rc"
[ "$(ls "$prof/skills")" = "$(printf 'alpha\nfresh')" ] || fail "v2 skills: want alpha and fresh, got: $(ls "$prof/skills" | tr '\n' ' ')"
for l in "$prof"/skills/*; do
  case "$(readlink "$l")" in "$rel/v2/kit/skills/"*) ;; *) fail "link $(basename "$l") points to $(readlink "$l"), not into $rel/v2/kit" ;; esac
done
[ -L "$prof/kit-docs" ] && [ "$(readlink "$prof/kit-docs")" = "$rel/v2/kit/docs" ] || fail "kit-docs does not point at the v2 copy: $(readlink "$prof/kit-docs" 2>&1)"
[ "$(cat "$prof/kit-docs/note.txt" 2>/dev/null)" = "note v2" ] || fail "kit-docs/note.txt is not the v2 text, read through the link"
jq_ok "manifest records kit-docs from the v2 copy" '[.links[] | select(.dest == $d and .src == $s)] | length == 1' "$(man)" --arg d "$prof/kit-docs" --arg s "$rel/v2/kit/docs"
jq_ok "settings name the release copy" '.env.KIT_DIR == $k and .env.KIT_MARK == ($k + "/mark-v2")' "$prof/settings.json" --arg k "$rel/v2/kit"
! grep -qF -e "$repo" -e "$rel/v1" "$prof/settings.json" || fail "settings.json still names the checkout or v1"
jq_ok "brain settings unchanged" '{BRAIN_DIR: .env.BRAIN_DIR, BRAIN_NOTE: .env.BRAIN_NOTE} == {BRAIN_DIR: $b, BRAIN_NOTE: ($b + "/note")}' "$prof/settings.json" --arg b "$brain"
jq_ok "other settings kept" '.model == "sonnet" and (.permissions.deny | index("Existing")) and (.permissions.deny | index("NotebookEdit"))' "$prof/settings.json"
grep -qx '# rules v2' "$prof/AGENTS.md" && ! grep -q 'rules v1' "$prof/AGENTS.md" || fail "AGENTS.md not rendered from v2"
grep -qxF -e '- local rule' "$prof/AGENTS.md" || fail "AGENTS.md lost the brain rules"
grep -qx 'Find v2.' "$prof/agents/finder.md" || fail "finder agent not rendered from v2"
tag_sha="$(sha_of v2)"
jq_ok "manifest" '.release == "v2" and .kit == $k and .brain == $b and (.kit_rev | length >= $min and length <= $max) and (.kit_rev as $r | $s | startswith($r))
  and ([.links[].src | startswith($k + "/")] | all) and ([.rendered[].src | startswith($k + "/")] | all)' "$(man)" \
  --arg k "$rel/v2/kit" --arg b "$brain" --arg s "$tag_sha" --argjson min "$KIT_REV_MIN_LENGTH" --argjson max "$KIT_REV_MAX_LENGTH"
jq_ok "manifest records the checkout as source" '.source == $r' "$(man)" --arg r "$(cd "$repo" && pwd -P)"
[ "$(ls -A "$rel")" = v2 ] || fail "releases holds more than v2 (a leftover temp folder?): $(ls -A "$rel" | tr '\n' ' ')"

# --- 2. v1, v2, rollback ------------------------------------------------------------
fx t2
out="$(upd --tag v1)"; rc=$?; check "update --tag v1" 0 "$rc"
state1="$(state)"
[ -L "$prof/skills/gone" ] && [ ! -e "$prof/skills/fresh" ] || fail "after v1: gone should be linked and fresh absent"
jq_ok "manifest after v1" '.release == "v1" and ((.previous_release // "") == "")' "$(man)"
out="$(upd --tag v2)"; rc=$?; check "update --tag v2 after v1" 0 "$rc"
[ -L "$prof/skills/fresh" ] && [ ! -e "$prof/skills/gone" ] && [ ! -L "$prof/skills/gone" ] || fail "after v2: fresh should be linked and gone removed"
jq_ok "manifest after v2" '.release == "v2" and .previous_release == "v1"' "$(man)"
out="$(upd --tag v2)"; rc=$?; check "update --tag v2 again" 0 "$rc"
jq_ok "same release again keeps previous_release" '.release == "v2" and .previous_release == "v1"' "$(man)"
out="$(upd --rollback)"; rc=$?; check "update --rollback" 0 "$rc"
state3="$(state)"
[ "$state1" = "$state3" ] || fail "rollback: state differs from the state after v1: $(diff <(echo "$state1") <(echo "$state3") | head -"$TESTLIB_DIFF_LINES" | tr '\n' '|')"
[ -L "$prof/skills/gone" ] && [ ! -e "$prof/skills/fresh" ] && [ ! -L "$prof/skills/fresh" ] || fail "rollback: fresh should be gone and gone back"
jq_ok "manifest after rollback" '.release == "v1" and .previous_release == "v2" and .kit == $k and (.source | length > 0)' "$(man)" --arg k "$rel/v1/kit"
out="$(upd --rollback)"; rc=$?; check "second rollback" 0 "$rc"
jq_ok "second rollback toggles back" '.release == "v2" and .previous_release == "v1"' "$(man)"
grep -qx '# rules v2' "$prof/AGENTS.md" || fail "second rollback: rules not from v2"

# --- 3. links and files the manifest never recorded stay conflicts ------------------
fx t3
rm "$prof/skills/alpha"; ln -s /elsewhere "$prof/skills/alpha"
bp="$(snap "$prof")"; out="$(upd --tag v2)"; rc=$?
check "link elsewhere" 1 "$rc"; matches "link elsewhere (message)" "alpha" "$out"; matches "link elsewhere (message)" "conflict" "$out"
same_snap "link elsewhere: profile" "$bp" "$(snap "$prof")"
rm "$prof/skills/alpha"; ln -s "$repo/kit/skills/fresh" "$prof/skills/alpha"   # a kit source, but not recorded for this destination
bp="$(snap "$prof")"; out="$(upd --tag v2)"; rc=$?
check "link to another kit skill" 1 "$rc"; same_snap "link to another kit skill: profile" "$bp" "$(snap "$prof")"
rm "$prof/skills/alpha"; echo mine >"$prof/skills/alpha"
bp="$(snap "$prof")"; out="$(upd --tag v2)"; rc=$?
check "real file" 1 "$rc"; matches "real file (message)" "conflict" "$out"; same_snap "real file: profile" "$bp" "$(snap "$prof")"
rm "$prof/skills/alpha"; mkdir "$prof/skills/alpha"; echo mine >"$prof/skills/alpha/own.md"
bp="$(snap "$prof")"; out="$(upd --tag v2)"; rc=$?
check "real folder" 1 "$rc"; same_snap "real folder: profile" "$bp" "$(snap "$prof")"

# --- 4. dies mid-relink, then finishes ----------------------------------------------
fx t4
out="$(dying "$tmp/tools" "$prof/skills" upd --tag v2)"; rc=$?
[ "$rc" -ne 0 ] || fail "a dying run: update reported success"
out="$(upd --tag v2)"; rc=$?; check "update after the dead run" 0 "$rc"
[ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "pending manifest kept after success"
for n in alpha fresh; do
  [ "$(readlink "$prof/skills/$n")" = "$rel/v2/kit/skills/$n" ] || fail "skills/$n does not point at the v2 copy: $(readlink "$prof/skills/$n")"
  jq_ok "skills/$n owned" '[.links[] | select(.dest == $d and .src == $s)] | length == 1' "$(man)" --arg d "$prof/skills/$n" --arg s "$rel/v2/kit/skills/$n"
done
[ ! -e "$prof/skills/gone" ] && [ ! -L "$prof/skills/gone" ] || fail "dropped skill still linked"
jq_ok "manifest after recovery" '.release == "v2" and ([.links[].src | startswith($k + "/")] | all)' "$(man)" --arg k "$rel/v2/kit"

# --- 11. a checkout install between: rollback goes back to the release the profile left ---
fx t11
out="$(upd --tag v1)"; check "t11: v1" 0 $?
out="$("$repo/kit/bin/install" --profile "$prof" 2>&1)"; check "t11: checkout install" 0 $?
jq_ok "checkout install keeps v1 as previous_release" '(.release // "") == "" and .previous_release == "v1"' "$(man)"
out="$(upd --rollback)"; rc=$?; check "rollback after a checkout install" 0 "$rc"
jq_ok "after the rollback: release v1, no previous_release" '.release == "v1" and ((.previous_release // "") == "") and .kit == $k' "$(man)" --arg k "$rel/v1/kit"
for l in "$prof"/skills/*; do
  case "$(readlink "$l")" in "$rel/v1/kit/skills/"*) ;; *) fail "t11: link $(basename "$l") points to $(readlink "$l"), not into the v1 copy" ;; esac
done
refuse "second rollback after the checkout round trip" 'no previous release; reinstall from the checkout with kit/bin/install' '.' --rollback

# --- 13. rollback after an update that died halfway ----------------------------------
fx t13
out="$(upd --tag v1)"; check "t13: v1" 0 $?; out="$(upd --tag v2)"; check "t13: v2" 0 $?
git -C "$repo" commit -q --allow-empty -m v3; git -C "$repo" tag v3; git -C "$repo" push -q origin main v3 >/dev/null 2>&1
out="$(dying "$tmp/tools" "$prof/skills" upd --tag v3)"; rc=$?
[ "$rc" -ne 0 ] || fail "t13: a dying run: update --tag v3 reported success"
[ -f "$prof/.agent-kit/manifest.pending" ] || fail "t13: fixture: the dead run left no pending manifest"
out="$(upd --rollback)"; rc=$?; check "rollback after the dead update to v3" 0 "$rc"
jq_ok "previous_release is not v3" '(.previous_release // "") != "v3"' "$(man)"
jq_ok "rollback went to v1; v2 is the last finished release" '.release == "v1" and .previous_release == "v2" and .kit == $k' "$(man)" --arg k "$rel/v1/kit"
[ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "t13: pending manifest kept after the rollback"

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

# --- 6. --dry-run writes nothing, not even under <releases> -------------------------------
fx t6
bp="$(snap "$prof")"; [ "$(snap "$rel")" = absent ] || fail "fixture: releases dir should not exist yet"
out="$(upd --tag v2 --dry-run)"; rc=$?; check "dry run, no releases folder" 0 "$rc"
same_snap "dry run: profile" "$bp" "$(snap "$prof")"
[ "$(snap "$rel")" = absent ] || fail "dry run created $rel: $(snap "$rel" | head -"$LISTED_ENTRIES" | tr '\n' '|')"
matches "dry run shows the plan" 'relink' "$out"; matches "dry run says so" 'dry run' "$out"
out="$(upd --tag v1)"; check "t6: v1" 0 $?
bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(upd --tag v2 --dry-run)"; rc=$?; check "dry run, copy not built yet" 0 "$rc"
same_snap "dry run: profile" "$bp" "$(snap "$prof")"; same_snap "dry run: releases" "$br" "$(snap "$rel")"
out="$(upd --tag v2)"; check "t6: v2" 0 $?
bp="$(snap "$prof")"; br="$(snap "$rel")"
out="$(upd --tag v2 --dry-run)"; rc=$?; check "dry run, copy exists" 0 "$rc"
out2="$(upd --rollback --dry-run)"; rc=$?; check "dry run rollback" 0 "$rc"
same_snap "dry run: profile" "$bp" "$(snap "$prof")"; same_snap "dry run: releases" "$br" "$(snap "$rel")"

# --- 7. uninstall from a release copy -------------------------------------------------------
fx t7
out="$(upd --tag v1)"; check "t7: v1" 0 $?; out="$(upd --tag v2)"; check "t7: v2" 0 $?
br="$(snap "$rel")"
out="$("$rel/v2/kit/bin/install" --profile "$prof" --uninstall 2>&1)"; rc=$?; check "uninstall from the release copy" 0 "$rc"
[ "$(jq -S . "$prof/settings.json")" = "$orig" ] || fail "uninstall: settings.json differs from before the first install: $(jq -S -c . "$prof/settings.json")"
[ -z "$(find "$prof" -type l)" ] || fail "uninstall left links: $(find "$prof" -type l | tr '\n' ' ')"
[ ! -e "$prof/AGENTS.md" ] && [ ! -e "$prof/CLAUDE.md" ] && [ ! -e "$prof/agents/finder.md" ] || fail "uninstall left rendered files"
[ ! -e "$prof/.agent-kit/manifest.json" ] || fail "uninstall left the manifest"
same_snap "uninstall: release copies" "$br" "$(snap "$rel")"
[ -d "$rel/v2/kit" ] && [ -f "$rel/v2/RELEASE" ] || fail "uninstall removed the release folder"

# --- 8. what a release copy holds -------------------------------------------------------------
fx t8
echo 'dirty edit' >>"$repo/kit/skills/alpha/SKILL.md"; echo junk >"$repo/kit/untracked.txt"   # never part of a tag
status_before="$(git -C "$repo" status --porcelain)"; head_before="$(git -C "$repo" rev-parse HEAD)"
out="$(upd --tag v2)"; rc=$?; check "update --tag v2 from a dirty checkout" 0 "$rc"
[ "$(ls -A "$rel/v2" | LC_ALL=C sort | tr '\n' ' ')" = "RELEASE kit " ] || fail "release folder holds: $(ls -A "$rel/v2" | LC_ALL=C sort | tr '\n' ' ')"
[ -z "$(find "$rel" -name .git -o -name brain)" ] || fail "release copy has .git or brain: $(find "$rel" -name .git -o -name brain | tr '\n' ' ')"
[ ! -e "$rel/v2/kit/untracked.txt" ] && ! grep -q 'dirty edit' "$rel/v2/kit/skills/alpha/SKILL.md" || fail "release copy took the working tree, not the tag"
[ "$(git -C "$repo" archive v2 kit | tar -t | sed 's#/$##' | LC_ALL=C sort)" = "$(cd "$rel/v2" && find kit | LC_ALL=C sort)" ] || fail "release kit/ is not git archive v2 kit"
[ -z "$(writable_entries "$rel/v2")" ] || fail "release copy has writable entries: $(writable_entries "$rel/v2" | head -"$LISTED_ENTRIES" | tr '\n' ' ')"
[ -x "$rel/v2/kit/bin/install" ] || fail "release copy lost the executable bit on kit/bin/install"
( echo x >>"$rel/v2/kit/skills/alpha/SKILL.md" ) 2>/dev/null && fail "a release file can be written"
( touch "$rel/v2/kit/new-file" ) 2>/dev/null && fail "a file can be created in the release copy"
( touch "$rel/v2/new-file" ) 2>/dev/null && fail "a file can be created in the release folder"
jq_ok "RELEASE" '. == {tag: "v2", sha: $s, hash: $h}' "$rel/v2/RELEASE" --arg s "$(sha_of v2)" --arg h "$(tree_hash "$rel/v2/kit")"
[ "$(git -C "$repo" status --porcelain)" = "$status_before" ] && [ "$(git -C "$repo" rev-parse HEAD)" = "$head_before" ] || fail "update changed the checkout"

# --- 9. --build-only builds the release copy and touches no profile (K4) --------------------------------------
fx t9
bp="$(snap "$prof")"
out="$(cd "$tmp" && "$repo/kit/bin/update" --tag v2 --build-only 2>&1)"; rc=$?; check "build-only without a profile" 0 "$rc"
[ -f "$rel/v2/RELEASE" ] && [ -x "$rel/v2/kit/bin/install" ] || fail "build-only: no release copy"
same_snap "build-only: profile" "$bp" "$(snap "$prof")"
br="$(snap "$rel")"
out="$(cd "$tmp" && "$repo/kit/bin/update" --tag v2 --build-only 2>&1)"; check "build-only again" 0 $?
same_snap "build-only again: releases" "$br" "$(snap "$rel")"
out="$(cd "$tmp" && "$repo/kit/bin/update" --tag v1 --build-only --dry-run 2>&1)"; check "build-only dry run" 0 $?
[ ! -e "$rel/v1" ] || fail "build-only --dry-run built a copy"
refuse "build-only with a profile" 'build-only' 'profile' --tag v2 --build-only
out="$(cd "$tmp" && "$repo/kit/bin/update" --build-only --rollback 2>&1)"; rc_in "build-only with rollback" "$RC_REFUSED" $?
out="$(cd "$tmp" && "$repo/kit/bin/update" --build-only 2>&1)"; rc_in "build-only without a tag" "$RC_REFUSED" $?

# --- 10. Unknown targets are refused without touching profiles or releases ------------------------
fx t10
refuse "unknown target" 'target' 'codex' --tag v2 --target emacs
refuse "removed mode flag" 'shared-only' 'usage' --tag v2 --shared-only
jq '.previous_release = "../../x"' "$(man)" >"$tmp/pm" && cp "$tmp/pm" "$(man)"
refuse "a previous release that is not a tag" 'previous' 'tag' --rollback

# --- 11. update --tag drops the leftover private layer of an older install -----------------------
fx t11
priv="$d/private"; mkdir -p "$priv/skills/pnotes"; echo p >"$priv/skills/pnotes/SKILL.md"
ln -s "$priv/skills/pnotes" "$prof/skills/pnotes"
jq --arg v "$priv" '.env.BRAIN_PRIVATE_DIR = $v' "$prof/settings.json" >"$tmp/ps" && cp "$tmp/ps" "$prof/settings.json"
jq --arg v "$priv" --arg d "$prof/skills/pnotes" --arg sh "$(shasum -a "$SHA_BITS" <"$prof/settings.json" | cut -d' ' -f1)" \
  '.private = $v | .links += [{src: ($v + "/skills/pnotes"), dest: $d, hash: "0"}]
   | .settings += [{path: ["env", "BRAIN_PRIVATE_DIR"], value: $v, file: "settings.json"}] | .file_hashes["settings.json"] = $sh' \
  "$(man)" >"$tmp/pm" && cp "$tmp/pm" "$(man)"
out="$(upd --tag v2)"; rc=$?; check "update --tag v2 over a private layer key" 0 "$rc"
contains "update prints the notice" "install: the private layer is gone; dropping $priv from this profile" "$out"
jq_ok "manifest drops the private layer, keeps the brain" '.release == "v2" and (has("private") | not) and .brain == $b' "$(man)" --arg b "$brain"
{ [ ! -e "$prof/skills/pnotes" ] && [ ! -L "$prof/skills/pnotes" ]; } || fail "update kept the link into the old private layer"
jq_ok "settings drop BRAIN_PRIVATE_DIR" '.env | has("BRAIN_PRIVATE_DIR") | not' "$prof/settings.json"
jq_ok "settings keep BRAIN_DIR" '.env.BRAIN_DIR == $b' "$prof/settings.json" --arg b "$brain"
grep -qxF "Read \`$brain/index.md\` at the start of every session." "$prof/AGENTS.md" || fail "AGENTS.md lost the brain pointer line"
[ ! -e "$priv/.agent-kit-private" ] || fail "update wrote a private-layer marker"
out="$(upd --tag v2)"; rc=$?; check "second update" 0 "$rc"
lacks "no second notice" "the private layer is gone" "$out"

# --- 12. --target codex on a first install ---------------------------------------------------------
fx t12
mkdir -p "$d/cprof/skills/mine"; echo own >"$d/cprof/skills/mine/SKILL.md"; prof="$d/cprof"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n  tools: [claude, codex]\n---\nBody v2\n' >"$repo/kit/skills/alpha/SKILL.md"
printf '{"permissions": {"deny": ["Bash(git reset --hard*)"]}}\n' >"$repo/kit/settings/claude/deny.json"
git -C "$repo" add -A; git -C "$repo" commit -q -m v3; git -C "$repo" tag -a v3 -m v3
git -C "$repo" push -q origin main v3 >/dev/null 2>&1
refuse "unknown target still refused" 'target' 'codex' --tag v3 --target emacs
out="$(upd --tag v3 --target codex)"; rc=$?; check "first Codex install" 0 "$rc"
jq_ok "manifest" '.target == "codex" and .release == "v3" and .kit == $k and (.settings | length == 0)' "$(man)" --arg k "$rel/v3/kit"
[ "$(readlink "$prof/skills/alpha")" = "$rel/v3/kit/skills/alpha" ] || fail "tagged skill not linked into the release copy: $(readlink "$prof/skills/alpha" 2>&1)"
[ ! -e "$prof/skills/fresh" ] || fail "an untagged skill was linked"
[ "$(readlink "$prof/kit-docs")" = "$rel/v3/kit/docs" ] || fail "kit-docs does not point at the release copy"
grep -qF 'git", "reset", "--hard"' "$prof/rules/kit.rules" 2>/dev/null || fail "rules/kit.rules missing or lacks the deny rule"
[ ! -e "$prof/settings.json" ] && [ ! -e "$prof/CLAUDE.md" ] && [ ! -e "$prof/agents" ] || fail "Claude files written into a Codex home"
[ -d "$prof/skills/mine" ] && [ ! -L "$prof/skills/mine" ] || fail "own skill touched"

[ "$fails" -eq 0 ] || { echo "--- update calls ---"; cat "$tmp/upd.log"; }
exit "$fails"
