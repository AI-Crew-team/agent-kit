#!/usr/bin/env bash
# kit/project-checks/tracker-mcp.sh: with the autoloop on and a tracker that /build reaches through agent: lines, tracker.mcp_server has to
# be set. The adapters are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
chk="$src/kit/project-checks/tracker-mcp.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
base='{"autoloop": true, "tracker": {"writes": "auto", "show": "agent: read <N>", "moments": {"build-started": "agent: move <N>", "landed": "agent: move <N>"}}}'
run() { rm -rf "$tmp/p"; mkdir -p "$tmp/p/${2:-.}"; jq "$1" <<<"$base" >"$tmp/p/${2:-.}/agent-kit.json"; out="$(bash "$chk" "$tmp/p" 2>&1)"; rc=$?; }

run .; check "no server named" 1 "$rc"
contains "the keys /build needs are named" "(show, moments.build-started)" "$out"; contains "the way out is named" '"none"' "$out"; lacks "a moment of another stage is not named" landed "$out"
run . private; check "private/agent-kit.json" 1 "$rc"; contains "the file is named" "private/agent-kit.json" "$out"
run '.autoloop = "on"'; check 'autoloop "on"' 1 "$rc"
run '.tracker.mcp_server = ""'; check "an empty name" 1 "$rc"
for name in linear none; do run ".tracker.mcp_server = \"$name\""; check "mcp_server $name" 0 "$rc"; [ -z "$out" ] || { echo "  a passing check printed: $out"; fails=$((fails+1)); }; done
for f in 'del(.autoloop)' '.autoloop = false' '.autoloop = "off"' 'del(.tracker)' \
  '.tracker |= (.show = "cat <N>" | .moments["build-started"] = null)' '.tracker |= (.show = "cat <N>" | .writes = "ask")'; do
  run "$f"; check "does not apply: $f" "$EXIT_NOT_APPLICABLE" "$rc"
done
rm -f "$tmp/p/agent-kit.json"; bash "$chk" "$tmp/p" >/dev/null 2>&1; check "no adapter" "$EXIT_NOT_APPLICABLE" "$?"
echo '{' >"$tmp/p/agent-kit.json"; bash "$chk" "$tmp/p" >/dev/null 2>&1; check "broken JSON" "$EXIT_CANNOT_CHECK" "$?"
exit "$fails"
