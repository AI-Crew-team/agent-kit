#!/usr/bin/env bash
# install --project NAME: a private per-project fragment from
# BRAIN/projects/NAME/ merges into the profile's settings, owned like the kit's own.
# Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; brain="$tmp/brain"; pdir="$brain/projects/demo"
mkdir -p "$kit/bin" "$kit/rules" "$kit/settings/claude" "$prof" "$pdir/settings/claude" "$pdir/hooks/guard"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
echo '# index' >"$brain/index.md"
echo 'exit 0' >"$pdir/hooks/guard/run.sh"
cat >"$pdir/settings/claude/guard.json" <<'J'
{"permissions": {"deny": ["Read(@PROJECT@/secret)"]},
 "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "@PROJECT@/hooks/guard/run.sh"}]}]}}
J
printf '{"model": "sonnet", "permissions": {"deny": ["Existing"]}}\n' >"$prof/settings.json"
original="$(jq -S . "$prof/settings.json")"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
doc()  { "$kit/bin/doctor" --profile "$prof" 2>&1; }
s="$prof/settings.json"; m="$prof/.agent-kit/manifest.json"

# Bad input.
out="$(inst --project demo)"; check "project without a brain" "$EXIT_USAGE" $?; contains "needs brain named" "needs --brain" "$out"
out="$(inst --brain "$brain" --project nope)"; check "unknown project" "$EXIT_USAGE" $?
out="$(inst --target codex --brain "$brain" --project demo)"; check "project on codex" "$EXIT_USAGE" $?
[ "$(jq -S . "$s")" = "$original" ] || { echo "  bad input changed settings"; fails=$((fails+1)); }

# Install with the project.
out="$(inst --brain "$brain" --project demo)"; rc=$?; check "install --project" 0 "$rc"
jq -e --arg c "$pdir/hooks/guard/run.sh" '.hooks.PreToolUse[0].hooks[0].command == $c' "$s" >/dev/null \
  || { echo "  @PROJECT@ not replaced in the hook: $(jq -c .hooks "$s")"; fails=$((fails+1)); }
jq -e --arg d "Read($pdir/secret)" '.permissions.deny | index($d) != null' "$s" >/dev/null \
  || { echo "  project deny missing: $(jq -c .permissions.deny "$s")"; fails=$((fails+1)); }
jq -e '.permissions.deny | index("NotebookEdit") != null' "$s" >/dev/null || { echo "  kit deny lost"; fails=$((fails+1)); }
[ "$(jq -c '.projects' "$m")" = '["demo"]' ] || { echo "  projects not recorded: $(jq -c .projects "$m")"; fails=$((fails+1)); }
jq -e --arg p "$pdir/hooks/guard" '[.hooks[].path] | index($p) != null' "$m" >/dev/null || { echo "  project hook not hashed"; fails=$((fails+1)); }
out="$(doc)"; check "doctor with a project" 0 $?

# A rerun without flags keeps the project.
out="$(inst)"; rc=$?; check "rerun" 0 "$rc"; contains "rerun no-op" "nothing to change" "$out"

# Doctor sees a changed project hook.
echo 'exit 1' >"$pdir/hooks/guard/run.sh"
out="$(doc)"; check "doctor: changed project hook" 1 $?; contains "hook drift named" "changed since install" "$out"
out="$(inst)"; out="$(doc)"; check "reinstall clears hook drift" 0 $?

# --no-projects takes the project's entries out and keeps the kit's.
out="$(inst --no-projects)"; rc=$?; check "install --no-projects" 0 "$rc"
jq -e '.hooks == null' "$s" >/dev/null || { echo "  project hook left: $(jq -c .hooks "$s")"; fails=$((fails+1)); }
[ "$(jq -c '.permissions.deny' "$s")" = '["Existing","NotebookEdit"]' ] || { echo "  denies wrong: $(jq -c .permissions.deny "$s")"; fails=$((fails+1)); }
[ "$(jq -c '.projects // []' "$m")" = '[]' ] || { echo "  projects still recorded"; fails=$((fails+1)); }

# Uninstall restores the original settings.
out="$(inst --project demo)"; rc=$?; check "install again" 0 "$rc"
out="$(inst --uninstall)"; rc=$?; check "uninstall" 0 "$rc"
[ "$(jq -S . "$s")" = "$original" ] || { echo "  uninstall left: $(jq -c . "$s")"; fails=$((fails+1)); }

exit "$fails"
