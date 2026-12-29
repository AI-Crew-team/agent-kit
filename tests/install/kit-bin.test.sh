#!/usr/bin/env bash
# kit/bin/install links PROFILE/kit-bin to the kit's bin/ and PROFILE/kit-docs to the kit's docs/ (both targets),
# recorded in the manifest like the skill links: install, rerun, dry run, relink to another copy of the kit,
# uninstall, conflicts. kit-docs is there because the Read tool does not follow kit-bin/../docs.
# Never touches a real profile.
# shellcheck disable=SC2034  # out="$(inst ...)" keeps install output out of the log, read or not
source "$(dirname "$0")/../lib/release-lib.sh"
readonly SHA_REPEATS=20

A="$tmp/a"; B="$tmp/b"
sha_b="$(printf 'bb%.0s' $(seq "$SHA_REPEATS"))"
write_kit "$A" 1
write_kit "$B" 1; write_release "$B" v1 "$sha_b"
inst() { local root="$1"; shift; "$root/kit/bin/install" --profile "$prof" "$@" 2>&1; }
manifest() { echo "$prof/.agent-kit/manifest.json"; }
kb_link() { jq_ok "$1: manifest records kit-bin" '[.links[] | select(.dest == $d and .src == $s)] | length == 1' "$(manifest)" --arg d "$prof/kit-bin" --arg s "$2/kit/bin"; }
kd_link() { jq_ok "$1: manifest records kit-docs" '[.links[] | select(.dest == $d and .src == $s)] | length == 1' "$(manifest)" --arg d "$prof/kit-docs" --arg s "$2/kit/docs"; }

# --- install (claude) -------------------------------------------------------------
new_profile k1
out="$(inst "$A" --dry-run)"; rc=$?; check "dry run" 0 "$rc"
matches "dry run lists the kit-bin link" '\+ link kit-bin' "$out"
[ ! -e "$prof/kit-bin" ] && [ ! -L "$prof/kit-bin" ] || fail "dry run made kit-bin"
matches "dry run lists the kit-docs link" '\+ link kit-docs' "$out"
[ ! -e "$prof/kit-docs" ] && [ ! -L "$prof/kit-docs" ] || fail "dry run made kit-docs"

out="$(inst "$A")"; rc=$?; check "install" 0 "$rc"
[ -L "$prof/kit-bin" ] || fail "kit-bin is not a link"
[ "$(readlink "$prof/kit-bin")" = "$A/kit/bin" ] || fail "kit-bin points to $(readlink "$prof/kit-bin"), not $A/kit/bin"
[ -x "$prof/kit-bin/install" ] || fail "kit-bin/install not reachable through the link"
kb_link "install" "$A"
[ -L "$prof/kit-docs" ] || fail "kit-docs is not a link"
[ "$(readlink "$prof/kit-docs")" = "$A/kit/docs" ] || fail "kit-docs points to $(readlink "$prof/kit-docs"), not $A/kit/docs"
[ "$(cat "$prof/kit-docs/note.txt" 2>/dev/null)" = "note v1" ] || fail "kit-docs/note.txt not readable through the link"
kd_link "install" "$A"
[ -L "$prof/skills/alpha" ] || fail "skill link missing next to kit-bin"

out="$(inst "$A")"; rc=$?; check "rerun" 0 "$rc"; contains "rerun changes nothing" "nothing to change" "$out"
kb_link "rerun" "$A"; kd_link "rerun" "$A"

# --- relink to another copy of the kit ------------------------------------------------------
out="$(inst "$B")"; rc=$?; check "install from B over A" 0 "$rc"
matches "relink shown for kit-bin" '~ relink kit-bin' "$out"
lacks "no conflict" "conflict" "$out"
[ "$(readlink "$prof/kit-bin")" = "$B/kit/bin" ] || fail "kit-bin not moved to B: $(readlink "$prof/kit-bin")"
kb_link "relink" "$B"
matches "relink shown for kit-docs" '~ relink kit-docs' "$out"
[ "$(readlink "$prof/kit-docs")" = "$B/kit/docs" ] || fail "kit-docs not moved to B: $(readlink "$prof/kit-docs")"
kd_link "relink" "$B"
jq_ok "no stale kit-docs entry for A" '[.links[] | select(.dest == $d)] | length == 1' "$(manifest)" --arg d "$prof/kit-docs"
jq_ok "no stale kit-bin entry for A" '[.links[] | select(.dest == $d)] | length == 1' "$(manifest)" --arg d "$prof/kit-bin"

# --- uninstall ---------------------------------------------------------------------------------------
out="$(inst "$B" --uninstall)"; rc=$?; check "uninstall" 0 "$rc"
[ ! -e "$prof/kit-bin" ] && [ ! -L "$prof/kit-bin" ] || fail "uninstall left kit-bin"
[ ! -e "$prof/kit-docs" ] && [ ! -L "$prof/kit-docs" ] || fail "uninstall left kit-docs"
[ -z "$(find "$prof" -type l)" ] || fail "uninstall left links: $(find "$prof" -type l | tr '\n' ' ')"
[ -d "$B/kit/bin" ] || fail "uninstall removed the kit's own bin/"
[ -f "$B/kit/docs/note.txt" ] || fail "uninstall removed the kit's own docs/"

# --- conflicts stop the run with nothing written ---------------------------------------------------------
new_profile k2
mkdir "$prof/kit-bin"; echo mine >"$prof/kit-bin/own"
before="$(snap "$prof")"
out="$(inst "$A")"; rc=$?; check "real folder at kit-bin" 1 "$rc"
matches "folder conflict names kit-bin" 'kit-bin' "$out"
same_snap "folder conflict writes nothing" "$before" "$(snap "$prof")"
rm -r "$prof/kit-bin"; ln -s /elsewhere "$prof/kit-bin"
out="$(inst "$A")"; rc=$?; check "foreign link at kit-bin" 1 "$rc"
matches "link conflict names kit-bin" 'kit-bin' "$out"
[ "$(readlink "$prof/kit-bin")" = /elsewhere ] || fail "the owner's own link was touched"

new_profile k3
mkdir "$prof/kit-docs"; echo mine >"$prof/kit-docs/own"
before="$(snap "$prof")"
out="$(inst "$A")"; rc=$?; check "real folder at kit-docs" 1 "$rc"
matches "folder conflict names kit-docs" 'kit-docs' "$out"
same_snap "kit-docs folder conflict writes nothing" "$before" "$(snap "$prof")"
rm -r "$prof/kit-docs"; ln -s /elsewhere "$prof/kit-docs"
out="$(inst "$A")"; rc=$?; check "foreign link at kit-docs" 1 "$rc"
matches "link conflict names kit-docs" 'kit-docs' "$out"
[ "$(readlink "$prof/kit-docs")" = /elsewhere ] || fail "the owner's own kit-docs link was touched"

# A kit without a docs/ folder gets no kit-docs link (and still installs).
new_profile k4
nodocs="$tmp/nodocs"; write_kit "$nodocs" 1; rm -r "$nodocs/kit/docs"
out="$("$nodocs/kit/bin/install" --profile "$prof" 2>&1)"; rc=$?; check "kit without docs/" 0 "$rc"
[ ! -e "$prof/kit-docs" ] && [ ! -L "$prof/kit-docs" ] || fail "kit-docs linked although the kit has no docs/"

# Scripts run through the kit-bin link find the kit behind the link, not PROFILE/bin (/check-update runs
# kit-bin/doctor). A logical cd made kit PROFILE/ and doctor stopped on a missing PROFILE/bin/lib.sh.
new_profile k5
out="$(inst "$A")"; rc=$?; check "install for the link run" 0 "$rc"
for s in doctor update install checks/project-checks stages/stage-log; do
  out="$("$prof/kit-bin/$s" --help 2>&1)"
  case "$out" in *"No such file"*|*"$prof/bin"*) fail "kit-bin/$s looks for the kit in the profile: $out" ;; esac
done
out="$("$prof/kit-bin/doctor" --profile "$prof" 2>&1)"
matches "kit-bin/doctor runs to its last line" '^doctor: [0-9]+ failed' "$out"

exit "$fails"
