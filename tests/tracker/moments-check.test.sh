#!/usr/bin/env bash
# kit/project-checks/tracker-moments.sh: a project in the delivery flow whose `tracker` block has no `moments` map (or a map
# that lacks one of the eight moments, or no `writes`) is flagged, and the message says to run /scaffold in the project.
# Exit codes as kit/project-checks/README.md: 0 done, 1 missing,
# 2 does not apply (no agent-kit.json). Folders and adapters are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOT_APPLICABLE=2
readonly SHA_BITS=256
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
chk="$src/kit/project-checks/tracker-moments.sh"
[ -f "$chk" ] || { echo "  kit/project-checks/tracker-moments.sh is missing"; fails=$((fails+1)); }

moments='{"planning-started": "scripts/tracker.sh move <N> planning", "spec-approved": null,
  "build-started": "scripts/tracker.sh move <N> in-progress", "build-finished": "scripts/tracker.sh move <N> review",
  "landed": "owner: move <N> to \"In QA\"", "release-checked": "agent: move <N> to ready", "released": null,
  "sent-back": "scripts/tracker.sh move <N> in-progress"}'
p="$tmp/p"
fresh() { rm -rf "$p"; mkdir -p "$p"; }
put() { printf '%s\n' "$1" >"$p/agent-kit.json"; }   # put JSON: the project's adapter, at the root
run() { out="$(bash "$chk" "$p" 2>/dev/null)"; rc=$?; }

# --- 17: a folder with no agent-kit.json does not apply -------------------------------------------------------------------------
fresh; run; check "no agent-kit.json" "$EXIT_NOT_APPLICABLE" "$rc"
# the adapter may live under private/, as for every other check
fresh; mkdir -p "$p/private"; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: $m}}' >"$p/private/agent-kit.json"
run; check "private/agent-kit.json, migrated" 0 "$rc"
fresh; mkdir -p "$p/private"; echo '{"tracker": {"set_status": "x <N>"}}' >"$p/private/agent-kit.json"
run; check "private/agent-kit.json, set_status only" 1 "$rc"; contains "names the file under private/" "private/agent-kit.json" "$out"

# --- 17: set_status and no moments fails, with the message ---------------------------------------------------------------------------
fresh; put '{"tracker": {"show": "s", "set_status": "scripts/tracker.sh set-status <N>", "release_items": "scripts/tracker.sh release-items"}}'
run; check "set_status and no moments" 1 "$rc"
first="$(head -n 1 <<<"$out")"
[ -n "$first" ] || { echo "  set_status and no moments: line 1 is empty"; fails=$((fails+1)); }
contains "line 1 names the moments map" "moments" "$first"
contains "the message says to run /scaffold" "/scaffold" "$out"
contains "the message names the file" "agent-kit.json" "$out"
lacks "the message describes no legacy mode (kit-bin/stages/tracker-moment refuses now)" "egacy" "$out"; lacks "the message does not say the old key still runs" "runs the old" "$out"
# a project with writes but no moments is still flagged
put '{"tracker": {"set_status": "x <N>", "writes": "auto"}}'; run; check "writes but no moments" 1 "$rc"
# a tracker block with neither set_status nor moments
put '{"tracker": {"show": "scripts/tracker.sh show <N>"}}'; run; check "a tracker block with no moments" 1 "$rc"; contains "names /scaffold" "/scaffold" "$out"
# a moments map that is not an object
put '{"tracker": {"writes": "auto", "moments": "scripts/tracker.sh move <N>"}}'; run; check "moments is a string" 1 "$rc"
put '{"tracker": {"writes": "auto", "moments": {}}}'; run; check "moments is empty" 1 "$rc"

# --- 17: a map that lacks one of the eight keys -----------------------------------------------------------------------------------------
for key in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  fresh; jq -n --argjson m "$moments" --arg k "$key" '{tracker: {writes: "auto", moments: ($m | del(.[$k]))}}' >"$p/agent-kit.json"
  run; check "map lacks $key" 1 "$rc"; contains "map lacks $key: names it" "$key" "$out"; contains "map lacks $key: says /scaffold" "/scaffold" "$out"
done

# --- 17: no writes -------------------------------------------------------------------------------------------------------------------------
fresh; jq -n --argjson m "$moments" '{tracker: {moments: $m}}' >"$p/agent-kit.json"
run; check "moments but no writes" 1 "$rc"; contains "no writes: names the key" "writes" "$out"; contains "no writes: says /scaffold" "/scaffold" "$out"

# --- 17: a migrated project passes (null is a decision, so are owner: and agent: values) ------------------------------------------------------
for mode in auto ask never; do
  fresh; jq -n --argjson m "$moments" --arg w "$mode" '{tracker: {writes: $w, moments: $m}}' >"$p/agent-kit.json"
  run; check "migrated, writes $mode" 0 "$rc"; [ -z "$out" ] || { echo "  migrated: a passing check printed: $out"; fails=$((fails+1)); }
done
fresh; jq -n '{tracker: {writes: "never", moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
  "landed": null, "release-checked": null, "released": null, "sent-back": null}}}' >"$p/agent-kit.json"
run; check "migrated, every moment null" 0 "$rc"
# the other tracker keys do not matter to this check
fresh; jq -n --argjson m "$moments" '{check: "true", tracker: {name: "x", writes: "auto", show: "s", new: "n", create_slice: "c", file_bug: "b", moments: $m}}' >"$p/agent-kit.json"
run; check "migrated, with the other tracker keys" 0 "$rc"
# both old keys left next to a complete map still pass: the check looks at the map only
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", set_status: "x <N>", release_items: "y", moments: $m}}' >"$p/agent-kit.json"
run; check "complete map next to set_status" 0 "$rc"

# --- the two autoloop moments are optional. An adapter with the eight old keys only stays valid; with the new keys present it is valid too;
# a missing old key is still flagged whatever the new ones say.
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: $m}}' >"$p/agent-kit.json"
run; check "the eight old keys only (no autoloop moment)" 0 "$rc"; [ -z "$out" ] || { echo "  eight old keys: a passing check printed: $out"; fails=$((fails+1)); }
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: ($m + {"autoloop-stopped": null, "autoloop-resumed": null})}}' >"$p/agent-kit.json"
run; check "both autoloop moments null" 0 "$rc"; [ -z "$out" ] || { echo "  both autoloop moments null: a passing check printed: $out"; fails=$((fails+1)); }
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "ask", moments: ($m + {"autoloop-stopped": "scripts/tracker.sh comment <N> stopped", "autoloop-resumed": "owner: note <N> resumed"})}}' >"$p/agent-kit.json"
run; check "both autoloop moments set" 0 "$rc"
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: ($m + {"autoloop-stopped": null})}}' >"$p/agent-kit.json"
run; check "only one of the two autoloop moments" 0 "$rc"
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: (($m | del(.landed)) + {"autoloop-stopped": null, "autoloop-resumed": null})}}' >"$p/agent-kit.json"
run; check "the new keys do not stand in for a missing old key" 1 "$rc"; contains "names the missing old key" "landed" "$out"
lacks "does not ask for the autoloop keys" "autoloop" "$out"
fresh; jq -n --argjson m "$moments" '{tracker: {writes: "auto", moments: ($m | del(.landed))}}' >"$p/agent-kit.json"
run; check "a missing old key, no new keys" 1 "$rc"; lacks "the message does not ask for the autoloop keys" "autoloop" "$out"

# --- a project with no tracker block is not asked for a moments map -----------------------------------------------------------------------
fresh; put '{"check": "true", "mutation": false}'; run; check "no tracker block" "$EXIT_NOT_APPLICABLE" "$rc"

# --- the check reads and never writes; line 2 is the changelog comment (kit/project-checks/README.md) -------------------------------------
fresh; put '{"tracker": {"set_status": "x <N>"}}'; before="$(shasum -a "$SHA_BITS" "$p/agent-kit.json")"; run
[ "$before" = "$(shasum -a "$SHA_BITS" "$p/agent-kit.json")" ] || { echo "  the check changed agent-kit.json"; fails=$((fails+1)); }
[ -z "$(find "$p" -type f ! -name agent-kit.json)" ] || { echo "  the check wrote a file"; fails=$((fails+1)); }
line2="$(sed -n 2p "$chk")"
case "$line2" in "# changelog: "?*) ;; *) echo "  line 2 of tracker-moments.sh is not a '# changelog: <first words>' comment: '$line2'"; fails=$((fails+1)) ;; esac

# the check's own comment lines describe no legacy mode
[ "$(/usr/bin/grep -ci 'legacy' "$chk")" = 0 ] || { echo "  kit/project-checks/tracker-moments.sh still mentions legacy"; fails=$((fails+1)); }

exit "$fails"
