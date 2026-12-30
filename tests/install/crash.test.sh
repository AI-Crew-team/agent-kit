#!/usr/bin/env bash
# kit/bin/install dying halfway: nothing the run wrote may end up unowned.
# An ln or an rm that fails in skills/ stops the run after settings.json was written.
# A message that cannot be written ends no run: it is written once more, then left out.
# Never touches a real profile.
# shellcheck disable=SC2034  # out="$(inst)" keeps install output out of the test log, read or not
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/dead-run.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
dead_run_tools "$tmp/tools"; lost_messages_tools "$tmp/lost"
readonly INSTALL_SAYS="install: |  "   # how each message of install starts

setup() {   # fresh kit and profile under $tmp/$1
  kit="$tmp/$1/kit"; prof="$tmp/$1/profile"
  mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/alpha" "$kit/settings/claude" "$prof/skills"
  cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$kit/"
  echo '# rules' >"$kit/rules/AGENTS.global.md"
  echo a >"$kit/skills/alpha/SKILL.md"
  echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
  printf '{"model": "sonnet", "permissions": {"deny": ["Existing"]}}\n' >"$prof/settings.json"
  original="$(jq -S . "$prof/settings.json")"
}
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
dying_inst() { dying "$tmp/tools" "$prof/skills" "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
same_as_original() {   # label
  [ "$(jq -S . "$prof/settings.json")" = "$original" ] || {
    echo "  $1: settings.json not restored: $(jq -c . "$prof/settings.json")"; fails=$((fails+1)); }
}

# 1. A link fails after the settings merge.
setup link
out="$(dying_inst)"; rc=$?
[ "$rc" -ne 0 ] || { echo "  link failure: install reported success"; fails=$((fails+1)); }
jq -e '.permissions.deny | index("NotebookEdit")' "$prof/settings.json" >/dev/null \
  || { echo "  link failure: settings were not written first (test no longer covers the case)"; fails=$((fails+1)); }
[ -f "$prof/.agent-kit/manifest.pending" ] || { echo "  link failure: no pending manifest left"; fails=$((fails+1)); }
out="$(inst)"; rc=$?; check "rerun after link failure" 0 "$rc"
[ ! -e "$prof/.agent-kit/manifest.pending" ] || { echo "  pending manifest kept after success"; fails=$((fails+1)); }
jq -e '[.settings[] | select(.item == "NotebookEdit")] | length == 1' "$prof/.agent-kit/manifest.json" >/dev/null \
  || { echo "  rerun did not own the entry the failed run wrote"; fails=$((fails+1)); }
out="$(inst --uninstall)"; rc=$?; check "uninstall after link failure" 0 "$rc"
same_as_original "link failure"
[ ! -e "$prof/skills/alpha" ] && [ ! -e "$prof/CLAUDE.md" ] || { echo "  link failure: links left after uninstall"; fails=$((fails+1)); }

# 2. An rm fails in the drop loop, after the settings merge.
setup drop
mkdir -p "$kit/skills/beta"; echo b >"$kit/skills/beta/SKILL.md"
out="$(inst)"; rc=$?; check "first install" 0 "$rc"
rm -r "$kit/skills/beta"
echo '{"permissions": {"deny": ["DesignSync"]}}' >"$kit/settings/claude/extra.json"
out="$(dying_inst)"; rc=$?
[ "$rc" -ne 0 ] || { echo "  rm failure: install reported success"; fails=$((fails+1)); }
jq -e '.permissions.deny | index("DesignSync")' "$prof/settings.json" >/dev/null \
  || { echo "  rm failure: settings were not written first (test no longer covers the case)"; fails=$((fails+1)); }
out="$(inst)"; rc=$?; check "rerun after rm failure" 0 "$rc"
[ ! -e "$prof/skills/beta" ] || { echo "  rm failure: dropped skill still linked"; fails=$((fails+1)); }
jq -e '[.settings[] | select(.item == "DesignSync")] | length == 1' "$prof/.agent-kit/manifest.json" >/dev/null \
  || { echo "  rerun did not own the entry the failed run wrote"; fails=$((fails+1)); }
out="$(inst --uninstall)"; rc=$?; check "uninstall after rm failure" 0 "$rc"
same_as_original "rm failure"

# 3. An uninstall that dies halfway can be finished by running it again.
setup un
out="$(inst)"; rc=$?; check "install before uninstall" 0 "$rc"
dying_inst --uninstall >/dev/null; rc=$?
[ "$rc" -ne 0 ] || { echo "  failed uninstall reported success"; fails=$((fails+1)); }
inst --uninstall >/dev/null; rc=$?; check "uninstall rerun" 0 "$rc"
same_as_original "uninstall rerun"
[ ! -e "$prof/skills/alpha" ] || { echo "  uninstall rerun left the skill link"; fails=$((fails+1)); }
[ ! -e "$prof/.agent-kit/manifest.json" ] && [ ! -e "$prof/.agent-kit/manifest.pending" ] \
  || { echo "  uninstall rerun left a manifest"; fails=$((fails+1)); }

# 4. A message whose write fails: the install and the uninstall finish, and a second try shows every line.
plain() { sed "s#$tmp/[a-z]*/#/#g" <<<"$1"; }   # the output with the case's folder left out
setup said; want_in="$(plain "$(inst)")"; want_out="$(plain "$(inst --uninstall)")"
for how in first every; do
  setup "$how"
  out="$(losing "$how" "$tmp/lost" "$INSTALL_SAYS" inst)"; rc=$?; check "install, $how write fails" 0 "$rc"
  [ "$how" = every ] || [ "$(plain "$out")" = "$want_in" ] || { echo "  install, first write fails: lines are missing: $out"; fails=$((fails+1)); }
  [ -f "$prof/.agent-kit/manifest.json" ] && [ ! -e "$prof/.agent-kit/manifest.pending" ] && [ -e "$prof/skills/alpha" ] \
    || { echo "  install, $how write fails: the install is not finished"; fails=$((fails+1)); }
  inst >/dev/null
  out="$(losing "$how" "$tmp/lost" "$INSTALL_SAYS" inst --uninstall)"; rc=$?; check "uninstall, $how write fails" 0 "$rc"
  [ "$how" = every ] || [ "$(plain "$out")" = "$want_out" ] || { echo "  uninstall, first write fails: lines are missing: $out"; fails=$((fails+1)); }
  same_as_original "uninstall, $how write fails"
done

exit "$fails"
