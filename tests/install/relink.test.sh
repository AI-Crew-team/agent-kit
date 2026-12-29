#!/usr/bin/env bash
# kit/bin/install moving a profile from one copy of the kit to another:
# the relink rule, the release fields in the manifest, the pending-manifest union, uninstall from a copy.
# Three fixture kits: A is a plain checkout (no RELEASE file), B is release v1 (A's content), C is release v2.
# Never touches a real profile.
# shellcheck disable=SC2034  # out="$(inst ...)" keeps install output out of the log, read or not
source "$(dirname "$0")/../lib/release-lib.sh"
source "$(dirname "$0")/../lib/dead-run.sh"
dead_run_tools "$tmp/tools"
readonly SHA_REPEATS=20
readonly KIT_VARIANT_C=2
readonly KIT_REV_MIN=7
readonly KIT_REV_MAX=12

sha_b="$(printf 'bb%.0s' $(seq "$SHA_REPEATS"))"; sha_c="$(printf 'cc%.0s' $(seq "$SHA_REPEATS"))"
A="$tmp/a"; B="$tmp/b"; C="$tmp/c"
write_kit "$A" 1
write_kit "$B" 1; write_release "$B" v1 "$sha_b"
write_kit "$C" "$KIT_VARIANT_C"; write_release "$C" v2 "$sha_c"
inst() { local root="$1"; shift; "$root/kit/bin/install" --profile "$prof" "$@" 2>&1; }
dying_inst() { dying "$tmp/tools" "$prof/skills" "$1/kit/bin/install" --profile "$prof" 2>&1; }
manifest() { echo "$prof/.agent-kit/manifest.json"; }
all_into() {   # all_into LABEL ROOT: every link in the profile and the manifest points into ROOT/kit
  local label="$1" root="$2" l
  for l in "$prof"/skills/*; do
    if [ -L "$l" ] && jq -e --arg d "$l" '.links[] | select(.dest == $d)' "$(manifest)" >/dev/null 2>&1; then   # the owner's own links are not the kit's
      case "$(readlink "$l")" in "$root/kit/skills/"*) ;; *) fail "$label: $(basename "$l") points to $(readlink "$l")" ;; esac
    fi
  done
  jq_ok "$label: manifest sources" '.kit == $k and ([.links[].src | startswith($k + "/")] | all) and ([.rendered[].src | startswith($k + "/")] | all)' "$(manifest)" --arg k "$root/kit"
  jq_ok "$label: settings name the copy" '.env.KIT_DIR == $k and (.env.KIT_MARK | startswith($k + "/"))' "$prof/settings.json" --arg k "$root/kit"
}

# --- 1. A -> B: the kit's own links move; nothing else does -----------------------------------
new_profile r1
out="$(inst "$A")"; rc=$?; check "install from A" 0 "$rc"
ln -s /user/own/skill "$prof/skills/mine"
out="$(inst "$B")"; rc=$?; check "install from B over A" 0 "$rc"
matches "relink shown" '~ relink .*skills/alpha' "$out"; matches "relink shown" '~ relink .*skills/gone' "$out"
lacks "no conflict" "conflict" "$out"
all_into "after relink" "$B"
[ "$(readlink "$prof/kit-docs")" = "$B/kit/docs" ] || fail "kit-docs not moved to B: $(readlink "$prof/kit-docs" 2>&1)"
[ "$(readlink "$prof/skills/mine")" = /user/own/skill ] || fail "the owner's own link was touched"
! grep -qF "$A" "$prof/settings.json" || fail "settings.json still names A"
jq_ok "manifest release fields" '.release == "v1" and (.kit_rev | length >= $min and length <= $max) and (.kit_rev as $r | $s | startswith($r)) and ((.previous_release // "") == "")' "$(manifest)" --arg s "$sha_b" --argjson min "$KIT_REV_MIN" --argjson max "$KIT_REV_MAX"
[ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "pending manifest kept after success"
out="$(inst "$B")"; rc=$?; check "rerun from B" 0 "$rc"; contains "rerun changes nothing" "nothing to change" "$out"; lacks "rerun relinks nothing" "relink" "$out"
# A dry run shows the relink and writes nothing.
new_profile r1d
out="$(inst "$A")"; before="$(snap "$prof")"
out="$(inst "$B" --dry-run)"; rc=$?; check "dry run from B" 0 "$rc"
matches "dry run shows relink" '~ relink .*skills/alpha' "$out"; same_snap "dry run" "$before" "$(snap "$prof")"
# The old copy may be gone (the checkout moved): the recorded source still counts.
new_profile r1g
out="$(inst "$A")"; mv "$A" "$tmp/a-moved"
out="$(inst "$B")"; rc=$?; check "install from B after A is gone" 0 "$rc"; all_into "A gone" "$B"
mv "$tmp/a-moved" "$A"

# --- 2. release and previous_release --------------------
new_profile r2
out="$(inst "$A")"
jq_ok "checkout install has no release" '(.release // "") == "" and (.previous_release // "") == ""' "$(manifest)"
out="$(inst "$B")"; jq_ok "A -> B" '.release == "v1" and (.previous_release // "") == ""' "$(manifest)"
out="$(inst "$C")"; rc=$?; check "B -> C" 0 "$rc"
jq_ok "B -> C" '.release == "v2" and .previous_release == "v1" and (.kit_rev | length >= $min and length <= $max) and (.kit_rev as $r | $s | startswith($r))' "$(manifest)" --arg s "$sha_c" --argjson min "$KIT_REV_MIN" --argjson max "$KIT_REV_MAX"
all_into "C" "$C"
[ -L "$prof/skills/fresh" ] && [ ! -e "$prof/skills/gone" ] && [ ! -L "$prof/skills/gone" ] || fail "C: fresh should be linked and gone removed"
out="$(inst "$B")"; rc=$?; check "C -> B" 0 "$rc"
jq_ok "C -> B" '.release == "v1" and .previous_release == "v2"' "$(manifest)"
[ -L "$prof/skills/gone" ] && [ ! -e "$prof/skills/fresh" ] && [ ! -L "$prof/skills/fresh" ] || fail "B: gone should be back and fresh removed"
out="$(inst "$B")"
jq_ok "B again keeps previous_release" '.release == "v1" and .previous_release == "v2"' "$(manifest)"
out="$(inst "$C")"
jq_ok "B -> C toggles" '.release == "v2" and .previous_release == "v1"' "$(manifest)"
out="$(inst "$A")"; rc=$?; check "C -> checkout A" 0 "$rc"
jq_ok "back on a checkout: no release" '(.release // "") == ""' "$(manifest)"
all_into "A again" "$A"
new_profile r2b
out="$(inst "$B")"; rc=$?; check "first install from B" 0 "$rc"
jq_ok "first install from a release" '.release == "v1" and (.previous_release // "") == ""' "$(manifest)"; lacks "no relink on a fresh profile" "relink" "$out"

# --- 2b. previous_release is never the release itself ------------------------------
new_profile r2c
out="$(inst "$B")"; out="$(inst "$A")"
jq_ok "checkout install keeps the release it left as previous" '(.release // "") == "" and .previous_release == "v1"' "$(manifest)"
out="$(inst "$B")"; rc=$?; check "B again after a checkout install" 0 "$rc"
jq_ok "previous_release is dropped when it would equal release" '.release == "v1" and ((.previous_release // "") == "")' "$(manifest)"
out="$(inst "$B")"
jq_ok "still dropped on a rerun" '.release == "v1" and ((.previous_release // "") == "")' "$(manifest)"
# One step further: C, then a checkout install, then C again.
out="$(inst "$C")"; out="$(inst "$A")"; out="$(inst "$C")"
jq_ok "C, checkout, C" '.release == "v2" and (.previous_release // "") != "v2"' "$(manifest)"

# --- 2c. a release whose install never finished is not a previous_release ----------
new_profile r2d
out="$(inst "$B")"; out="$(inst "$C")"      # finished: v2, previous v1
D="$tmp/d"; write_kit "$D" 1; write_release "$D" v3 "$(printf 'dd%.0s' $(seq "$SHA_REPEATS"))"
out="$(dying_inst "$D")"; rc=$?
[ "$rc" -ne 0 ] || fail "a dying run: install of v3 reported success"
[ -f "$prof/.agent-kit/manifest.pending" ] || fail "fixture: the dead run left no pending manifest"
out="$(inst "$B")"; rc=$?; check "install v1 after a dead run to v3" 0 "$rc"
jq_ok "previous_release is the last finished release, not v3" '.release == "v1" and .previous_release == "v2"' "$(manifest)"

# --- 2d. kit_rev is the kit's own HEAD even when a hook's GIT_DIR points elsewhere --
G="$tmp/g"; write_kit "$G" 1; git init -q -b main "$G"
git -C "$G" add -A; git -C "$G" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m "kit head"
dec="$tmp/decoy"; git init -q -b main "$dec"; git -C "$dec" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m "decoy head"
kit_head="$(git -C "$G" rev-parse HEAD)"; decoy_head="$(git -C "$dec" rev-parse HEAD)"
dec_before="$(cd "$dec" && cat .git/config; git for-each-ref; git rev-parse HEAD)"
new_profile r12
out="$(GIT_DIR="$dec/.git" GIT_WORK_TREE="$dec" GIT_INDEX_FILE="$dec/.git/index" "$G/kit/bin/install" --profile "$prof" 2>&1)"; rc=$?
check "checkout install under a leaked GIT_DIR" 0 "$rc"
jq_ok "kit_rev is the kit's HEAD, not the decoy's" '.kit_rev as $r | ($r | length >= $min) and ($k | startswith($r)) and (($d | startswith($r)) | not)' "$(manifest)" --arg k "$kit_head" --arg d "$decoy_head" --argjson min "$KIT_REV_MIN"
[ "$dec_before" = "$(cd "$dec" && cat .git/config; git for-each-ref; git rev-parse HEAD)" ] || fail "the decoy repo changed"

# --- 3. what is not the kit's own stays a conflict, and nothing is written ---------
setup_conflict() { new_profile "$1"; out="$(inst "$A")"; }
conflict_case() {   # conflict_case LABEL: B must refuse; the profile is as before
  local label="$1" before out rc
  before="$(snap "$prof")"; out="$(inst "$B")"; rc=$?
  check "$label" 1 "$rc"; matches "$label (message)" 'conflict' "$out"; matches "$label (message)" 'alpha' "$out"
  same_snap "$label: profile" "$before" "$(snap "$prof")"
}
setup_conflict r3a; rm "$prof/skills/alpha"; ln -s /elsewhere "$prof/skills/alpha"; conflict_case "link elsewhere"
setup_conflict r3b; rm "$prof/skills/alpha"; ln -s "$A/kit/skills/gone" "$prof/skills/alpha"; conflict_case "link to another recorded source"
setup_conflict r3c; rm "$prof/skills/alpha"; echo mine >"$prof/skills/alpha"; conflict_case "real file"
setup_conflict r3d; rm "$prof/skills/alpha"; mkdir "$prof/skills/alpha"; echo mine >"$prof/skills/alpha/own.md"; conflict_case "real folder"
# A link into B that A's install never recorded is a conflict for C (the manifest only knows A).
setup_conflict r3f; rm "$prof/skills/alpha"; ln -s "$B/kit/skills/alpha" "$prof/skills/alpha"
before="$(snap "$prof")"; out="$(inst "$C")"; rc=$?; check "link to a copy the manifest never recorded" 1 "$rc"; same_snap "unrecorded copy: profile" "$before" "$(snap "$prof")"

# --- 4. dies mid-relink, finishes on the next run -----------------------------------
new_profile r4
out="$(inst "$A")"
out="$(dying_inst "$B")"; rc=$?
[ "$rc" -ne 0 ] || fail "a dying run: install reported success"
[ -f "$prof/.agent-kit/manifest.pending" ] || fail "no pending manifest left by the dead run"
out="$(inst "$B")"; rc=$?; check "rerun after the dead run" 0 "$rc"
all_into "after recovery" "$B"
for n in alpha gone; do
  jq_ok "skills/$n owned" '[.links[] | select(.dest == $d and .src == $s)] | length == 1' "$(manifest)" --arg d "$prof/skills/$n" --arg s "$B/kit/skills/$n"
done
[ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "pending manifest kept after success"
jq_ok "settings written by the dead run are owned" '.release == "v1" and ([.settings[] | select(.value == ($k + "/mark-v1"))] | length == 1)' "$(manifest)" --arg k "$B/kit"
out="$(inst "$B" --uninstall)"; rc=$?; check "uninstall after recovery" 0 "$rc"
[ "$(jq -S . "$prof/settings.json")" = "$orig" ] || fail "uninstall after recovery: settings.json not restored"

# --- 5. the pending manifest keeps every source per destination ----------------------------------
# A dead run from B left links relinked to B while manifest.json still names A. Only the pending manifest
# knows that B was ever the source. A third run (C, or A again) must still own those links.
dead_run_from_b() {   # dead_run_from_b NAME: profile installed from A; a run from B died after relinking both skills
  new_profile "$1"
  out="$(inst "$A")"
  out="$(dying_inst "$B")"
  [ -f "$prof/.agent-kit/manifest.pending" ] || fail "$1: fixture: no pending manifest"
  rm "$prof/skills/alpha" "$prof/skills/gone"; ln -s "$B/kit/skills/alpha" "$prof/skills/alpha"; ln -s "$B/kit/skills/gone" "$prof/skills/gone"
}
dead_run_from_b r5a
before_pending="$(jq -c --arg d "$prof/skills/alpha" '[.links[] | select(.dest == $d) | .src] | sort' "$prof/.agent-kit/manifest.pending" 2>/dev/null)"
[ "$before_pending" = "$(jq -n -c --arg a "$A/kit/skills/alpha" --arg b "$B/kit/skills/alpha" '[$a, $b] | sort')" ] \
  || fail "pending manifest lists $before_pending for skills/alpha; want both the old and the new source"
out="$(inst "$C")"; rc=$?; check "install from C after a dead run from B" 0 "$rc"
lacks "no conflict after a dead run" "conflict" "$out"
all_into "C after a dead run" "$C"
[ ! -e "$prof/skills/gone" ] && [ ! -L "$prof/skills/gone" ] || fail "C after a dead run: dropped skill (linked to B, recorded only in pending) still there"
[ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "pending manifest kept after success"
jq_ok "C after a dead run: manifest" '.release == "v2" and ([.links[].dest] | sort) == ([$a, $f, $k, $d] | sort)' "$(manifest)" --arg a "$prof/skills/alpha" --arg f "$prof/skills/fresh" --arg k "$prof/kit-bin" --arg d "$prof/kit-docs"
dead_run_from_b r5b
out="$(inst "$A")"; rc=$?; check "install from A after a dead run from B" 0 "$rc"
lacks "no conflict going back" "conflict" "$out"; all_into "A after a dead run" "$A"
[ -L "$prof/skills/gone" ] || fail "A after a dead run: gone not linked"

# --- 6. uninstall run from a release copy -------------------------------------------------
new_profile r6
out="$(inst "$A")"; out="$(inst "$B")"
before_b="$(snap "$B")"
out="$(inst "$B" --uninstall)"; rc=$?; check "uninstall from B" 0 "$rc"
[ "$(jq -S . "$prof/settings.json")" = "$orig" ] || fail "uninstall: settings.json differs from before the first install: $(jq -S -c . "$prof/settings.json")"
[ -z "$(find "$prof" -type l)" ] || fail "uninstall left links: $(find "$prof" -type l | tr '\n' ' ')"
[ ! -e "$prof/AGENTS.md" ] && [ ! -e "$prof/CLAUDE.md" ] && [ ! -e "$prof/agents/finder.md" ] || fail "uninstall left rendered files"
[ ! -e "$prof/.agent-kit/manifest.json" ] && [ ! -e "$prof/.agent-kit/manifest.pending" ] || fail "uninstall left a manifest"
same_snap "uninstall: the release folder" "$before_b" "$(snap "$B")"
[ -f "$B/RELEASE" ] && [ -d "$B/kit" ] || fail "uninstall removed the release folder"
# ... also when the profile was installed from a read-only copy in the first place.
chmod -R a-w "$B"
new_profile r6b
out="$(inst "$B")"; rc=$?; check "install from a read-only copy" 0 "$rc"
out="$(inst "$B" --uninstall)"; rc=$?; check "uninstall from a read-only copy" 0 "$rc"
[ "$(jq -S . "$prof/settings.json")" = "$orig" ] || fail "read-only copy: settings.json not restored"
[ -z "$(find "$prof" -type l)" ] || fail "read-only copy: links left"

exit "$fails"
