#!/usr/bin/env bash
# kit/bin/update: moves a profile onto a release copy of the kit taken from a git tag.
# Fixture checkout with a bare origin and tags v1 and v2 (v2 adds a skill, removes one, changes a
# @KIT@ settings value and the rules text), all under mktemp. Never touches a real profile or the
# real ~/.local/share/agent-kit (HOME and AGENT_KIT_RELEASES point into the temp dir).
# shellcheck disable=SC2034  # out="$(upd ...)" keeps output out of the log, read or not
# What is refused, and the bad calls, are in tests/update/update-refusals.test.sh.
# reads: kit/tiers.json kit/budgets.json kit/models.json
# shellcheck source=../setup/update.sh
source "$(dirname "$0")/../setup/update.sh"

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
