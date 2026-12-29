#!/usr/bin/env bash
# install --brain merges BRAIN/settings/claude/*.json (the owner's layer) into the profile's settings,
# owned like the kit's own: --no-brain and --uninstall take it out again. Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/rules" "$kit/settings/claude" "$prof" "$brain/settings/claude"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
echo '{"permissions": {"deny": ["KitDeny"]}}' >"$kit/settings/claude/base.json"
echo '# index' >"$brain/index.md"
echo '{"permissions": {"deny": ["mcp__demo__upload", "Read(@BRAIN@/private)"]}}' >"$brain/settings/claude/deny.json"
printf '{"model": "sonnet", "permissions": {"deny": ["Existing"]}}\n' >"$prof/settings.json"
original="$(jq -S . "$prof/settings.json")"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
s="$prof/settings.json"
deny() { jq -r '.permissions.deny | join(",")' "$s"; }

out="$(inst)"; check "kit only" 0 $?
lacks "no brain, no owner layer" "mcp__demo__upload" "$(deny)"
out="$(inst --brain "$brain")"; check "with brain" 0 $?
contains "owner deny merged" "mcp__demo__upload" "$(deny)"
contains "@BRAIN@ filled in" "Read($brain/private)" "$(deny)"
contains "kit deny kept" "KitDeny" "$(deny)"
contains "own entry kept" "Existing" "$(deny)"
out="$("$kit/bin/doctor" --profile "$prof" 2>&1)"; check "doctor clean" 0 $?
out="$(inst --brain "$brain")"; check "rerun" 0 $?; contains "rerun changes nothing" "nothing to change" "$out"

echo '{bad' >"$brain/settings/claude/broken.json"
out="$(inst --brain "$brain")"; check "broken owner fragment" "$EXIT_USAGE" $?; contains "broken named" "not a JSON object" "$out"
rm "$brain/settings/claude/broken.json"

out="$(inst --no-brain)"; check "forget brain" 0 $?
lacks "owner deny removed" "mcp__demo__upload" "$(deny)"
out="$(inst --brain "$brain")"; check "brain again" 0 $?
out="$(inst --uninstall)"; check "uninstall" 0 $?
[ "$(jq -S . "$s")" = "$original" ] || { echo "  uninstall left settings changed"; fails=$((fails+1)); }

exit "$fails"
