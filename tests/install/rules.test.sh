#!/usr/bin/env bash
# The rendered profile AGENTS.md: CLAUDE.md is one line, "@AGENTS.md";
# AGENTS.md holds the kit rules, then (with --brain) the private rules and the brain pointer.
# Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/rules" "$prof" "$brain"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
printf '# Global rules\n\n- kit rule one\n' >"$kit/rules/AGENTS.global.md"
printf '## Mine\n\n- private rule\n' >"$brain/rules.local.md"
printf "| Rule | Why |\n|---|---|\n| one | it broke |\n" >"$kit/rules/AGENTS.global.why.md"
echo '# index' >"$brain/index.md"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
doc()  { "$kit/bin/doctor" --profile "$prof" 2>&1; }
m="$prof/.agent-kit/manifest.json"
has()  { grep -qF -- "$2" "$1" || { echo "  $3: $(basename "$1") lacks '$2'"; fails=$((fails+1)); }; }
hasnt(){ ! grep -qF -- "$2" "$1" || { echo "  $3: $(basename "$1") has '$2'"; fails=$((fails+1)); }; }

# A profile installed the old way: CLAUDE.md is a link to the kit rules.
ln -s "$kit/rules/AGENTS.global.md" "$prof/CLAUDE.md"
jq -n --arg s "$kit/rules/AGENTS.global.md" --arg d "$prof/CLAUDE.md" --arg k "$kit" \
  '{target: "claude", kit: $k, links: [{src: $s, dest: $d, hash: "old"}], settings: []}' >"$tmp/m.json"
mkdir -p "$prof/.agent-kit"; cp "$tmp/m.json" "$m"

out="$(inst)"; rc=$?; check "install over the old link" 0 "$rc"
[ -f "$prof/CLAUDE.md" ] && [ ! -L "$prof/CLAUDE.md" ] || { echo "  CLAUDE.md is not a plain file"; fails=$((fails+1)); }
[ "$(cat "$prof/CLAUDE.md")" = "@AGENTS.md" ] || { echo "  CLAUDE.md is not '@AGENTS.md': $(cat "$prof/CLAUDE.md")"; fails=$((fails+1)); }
[ -f "$prof/AGENTS.md" ] && [ ! -L "$prof/AGENTS.md" ] || { echo "  AGENTS.md not rendered"; fails=$((fails+1)); }
has "$prof/AGENTS.md" "- kit rule one" "kit rules"
hasnt "$prof/AGENTS.md" "index.md" "no brain pointer without --brain"
hasnt "$prof/AGENTS.md" "@" "no imports inside AGENTS.md"
jq -e '[.links[] | select(.dest | endswith("CLAUDE.md"))] | length == 0' "$m" >/dev/null || { echo "  old link still in the manifest"; fails=$((fails+1)); }
jq -e '[.rendered[].kind] | sort == ["claude-md", "rules"]' "$m" >/dev/null || { echo "  rendered kinds wrong: $(jq -c '[.rendered[].kind]' "$m")"; fails=$((fails+1)); }
out="$(doc)"; check "doctor after install" 0 $?

# Rerun is a no-op.
out="$(inst)"; rc=$?; check "rerun" 0 "$rc"; contains "rerun no-op" "nothing to change" "$out"

# --brain adds the private rules and the pointer; a rerun without the flag keeps it.
out="$(inst --brain "$brain")"; rc=$?; check "install --brain" 0 "$rc"
has "$prof/AGENTS.md" "- kit rule one" "brain: kit rules kept"
has "$prof/AGENTS.md" "- private rule" "brain: private rules"
has "$prof/AGENTS.md" "Read \`$brain/index.md\` at the start of every session." "brain: pointer line"
[ "$(jq -r '.brain' "$m")" = "$brain" ] || { echo "  brain not recorded"; fails=$((fails+1)); }
[ "$(jq -r '.env.BRAIN_DIR // "none"' "$prof/settings.json")" = "$brain" ] || { echo "  BRAIN_DIR not set in settings env"; fails=$((fails+1)); }
out="$(inst)"; rc=$?; check "rerun keeps the brain" 0 "$rc"; contains "brain kept" "nothing to change" "$out"
out="$(doc)"; check "doctor with brain" 0 $?
rm "$brain/index.md"; out="$(doc)"; contains "doctor: missing index" "index.md is missing" "$out"; echo '# index' >"$brain/index.md"

# A kit change re-renders; doctor sees the drift first.
printf -- '- kit rule two\n' >>"$kit/rules/AGENTS.global.md"
out="$(doc)"; check "doctor sees a stale render" 1 $?; contains "stale named" "AGENTS.md: differs from a fresh render" "$out"
out="$(inst)"; rc=$?; check "re-render" 0 "$rc"; contains "re-render shown" "~ rules AGENTS.md" "$out"
has "$prof/AGENTS.md" "- kit rule two" "re-render content"

# --no-brain takes the brain parts out.
out="$(inst --no-brain)"; rc=$?; check "install --no-brain" 0 "$rc"
hasnt "$prof/AGENTS.md" "private rule" "no-brain: private rules gone"
hasnt "$prof/AGENTS.md" "index.md" "no-brain: pointer gone"
[ "$(jq -r '.brain // "none"' "$m")" = none ] || { echo "  brain still recorded"; fails=$((fails+1)); }
[ "$(jq -r '.env.BRAIN_DIR // "none"' "$prof/settings.json" 2>/dev/null || echo none)" = none ] || { echo "  BRAIN_DIR left in settings env"; fails=$((fails+1)); }

# A hand edit is a conflict, with nothing written.
echo "- my edit" >>"$prof/AGENTS.md"
out="$(inst)"; rc=$?; check "hand edit conflict" 1 "$rc"; contains "edit named" "AGENTS.md is a file the kit didn't write" "$out"
grep -qF -- "- my edit" "$prof/AGENTS.md" || { echo "  hand edit overwritten"; fails=$((fails+1)); }
out="$(inst --uninstall)"; rc=$?; check "uninstall with an edited AGENTS.md" 0 "$rc"
[ -f "$prof/AGENTS.md" ] || { echo "  edited AGENTS.md removed by uninstall"; fails=$((fails+1)); }
[ ! -e "$prof/CLAUDE.md" ] || { echo "  CLAUDE.md left after uninstall"; fails=$((fails+1)); }
rm "$prof/AGENTS.md"

# A profile that already has its own AGENTS.md: conflict, nothing written.
echo "own" >"$prof/AGENTS.md"
out="$(inst)"; rc=$?; check "own AGENTS.md conflict" 1 "$rc"
[ ! -e "$prof/CLAUDE.md" ] || { echo "  CLAUDE.md written despite the conflict"; fails=$((fails+1)); }
rm "$prof/AGENTS.md"

# Uninstall remembers the brain and projects, so a plain reinstall brings the owner layer back.
p2="$tmp/profile2"; mkdir -p "$p2" "$brain/projects/demo"; r="$p2/.agent-kit/remembered.json"
i2() { "$kit/bin/install" --profile "$p2" "$@" 2>&1; }
out="$(i2 --brain "$brain" --project demo)"; check "install with brain" 0 $?
out="$(i2 --uninstall --dry-run)"; check "uninstall dry run" 0 $?
[ ! -e "$r" ] || { echo "  dry-run uninstall wrote remembered.json"; fails=$((fails+1)); }
out="$(i2 --uninstall)"; check "uninstall with brain" 0 $?
contains "uninstall says what it remembers" "remembered for the next install: --brain $brain --project demo" "$out"
[ "$(jq -r '.brain' "$r" 2>/dev/null)" = "$brain" ] && [ "$(jq -c '.projects' "$r" 2>/dev/null)" = '["demo"]' ] || { echo "  remembered.json wrong: $(cat "$r" 2>/dev/null)"; fails=$((fails+1)); }
out="$(i2 --dry-run)"; check "dry run after uninstall" 0 $?
[ -e "$r" ] || { echo "  dry run removed remembered.json"; fails=$((fails+1)); }
out="$(i2)"; check "plain reinstall" 0 $?
contains "reinstall says it used the remembered brain" "using what uninstall remembered: --brain $brain --project demo" "$out"
grep -qF -- "- private rule" "$p2/AGENTS.md" || { echo "  reinstall lost the brain rules"; fails=$((fails+1)); }
[ "$(jq -r '.brain' "$p2/.agent-kit/manifest.json")" = "$brain" ] && [ "$(jq -c '.projects' "$p2/.agent-kit/manifest.json")" = '["demo"]' ] || { echo "  reinstall manifest lacks brain or projects"; fails=$((fails+1)); }
[ ! -e "$r" ] || { echo "  remembered.json left after reinstall"; fails=$((fails+1)); }
# --no-brain after an uninstall wins over what was remembered.
out="$(i2 --uninstall)"; out="$(i2 --no-brain --no-projects)"; check "reinstall --no-brain" 0 $?
! grep -qF -- "private rule" "$p2/AGENTS.md" || { echo "  --no-brain ignored after uninstall"; fails=$((fails+1)); }
[ ! -e "$r" ] || { echo "  remembered.json left after --no-brain"; fails=$((fails+1)); }
# A remembered brain that is gone stops the install, with nothing written.
out="$(i2 --uninstall)"; out="$(i2 --brain "$brain" --project demo)"; out="$(i2 --uninstall)"
mv "$brain" "$tmp/brain-moved"
out="$(i2)"; check "remembered brain missing" "$EXIT_USAGE" $?
contains "missing brain named" "remembered brain not found: $brain" "$out"
[ ! -e "$p2/AGENTS.md" ] || { echo "  wrote despite a missing remembered brain"; fails=$((fails+1)); }
mv "$tmp/brain-moved" "$brain"
# With a manifest in place, the manifest wins over a stale remembered.json.
out="$(i2 --no-brain --no-projects)"; jq -n --arg b "$brain" '{brain: $b}' >"$r"
out="$(i2)"; check "the manifest wins over the remembered brain" 0 $?
! grep -qF -- "private rule" "$p2/AGENTS.md" || { echo "  stale remembered.json used despite a manifest"; fails=$((fails+1)); }

# Bad --brain.
out="$(inst --brain "$tmp/nope")"; check "missing brain folder" "$EXIT_USAGE" $?

exit "$fails"
