#!/usr/bin/env bash
# install --target codex: AGENTS.md, kit-bin, kit-docs, links for skills tagged codex, rules/kit.rules rendered
# from the deny list. No agents, settings or config.toml. Fake kit and fake home under mktemp; never a real ~/.codex.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly BODY_FROM_LINE="+2"
readonly TARGET_CODEX=codex
readonly RULES_HEADER_WORDS="deny.json"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; home="$tmp/codex-home"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/tagged" "$kit/skills/plain" "$kit/agents" "$kit/docs" "$kit/settings/claude" \
  "$brain/skills/btagged" "$brain/skills/bplain" "$brain/agents" \
  "$home/skills/.system/x" "$home/skills/mine"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"; echo doc >"$kit/docs/note.txt"
printf -- '---\nname: tagged\ndescription: Tagged.\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n  tools: [claude, codex]\n---\nBody.\n' >"$kit/skills/tagged/SKILL.md"
printf -- '---\nname: plain\ndescription: Plain.\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nBody.\n' >"$kit/skills/plain/SKILL.md"
mkdir -p "$kit/skills/typed/agents"
printf -- '---\nname: typed\ndescription: Typed.\ndisable-model-invocation: true\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n  tools: [claude, codex]\n---\nBody.\n' >"$kit/skills/typed/SKILL.md"
printf 'policy:\n  allow_implicit_invocation: false\n' >"$kit/skills/typed/agents/openai.yaml"
printf -- '---\nname: reviewer\ndescription: Reviews.\ntier: light\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nReview.\n' >"$kit/agents/reviewer.md"
cat >"$kit/settings/claude/deny.json" <<'J'
{"permissions": {"deny": ["Bash(git reset --hard*)", "Bash(rm -r*)", "Bash(security find-generic-password * -w*)", "Read(~/.ssh/**)"]}}
J
echo '# index' >"$brain/index.md"; echo '- brain rule' >"$brain/rules.local.md"
printf -- '---\nname: btagged\ndescription: B.\nmetadata:\n  tools: [codex]\n---\nB.\n' >"$brain/skills/btagged/SKILL.md"
printf -- '---\nname: bplain\ndescription: B.\n---\nB.\n' >"$brain/skills/bplain/SKILL.md"
printf -- '---\nname: reader\ndescription: Reads.\ntier: strong\n---\nRead.\n' >"$brain/agents/reader.md"
echo sys >"$home/skills/.system/x/SKILL.md"; echo 'model = "x"' >"$home/config.toml"; echo '{"k":1}' >"$home/auth.json"; echo mine >"$home/skills/mine/SKILL.md"
# The kit's own state folder (.agent-kit: manifest, backups, remembered.json) is not part of the home.
snap_home() { (cd "$home" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done); }
cx() { "$kit/bin/install" --target "$TARGET_CODEX" --profile "$home" "$@" 2>&1; }
original="$(snap_home)"

# Dry run writes nothing.
out="$(cx --brain "$brain" --dry-run)"; check "dry run" 0 $?
[ "$original" = "$(snap_home)" ] || { echo "  dry run changed the home"; fails=$((fails+1)); }
contains "dry run lists the tagged link" "skills/tagged" "$out"
contains "dry run lists the roles link" "kit-agents" "$out"

# D1: install.
out="$(cx --brain "$brain")"; check "codex install" 0 $?
contains "by-hand line" "· by hand: run a Codex session once to confirm AGENTS.md and the skills load (README, Codex section)" "$out"
grep -qx '# global rules' "$home/AGENTS.md" || { echo "  AGENTS.md lacks the kit rules"; fails=$((fails+1)); }
grep -qx -e '- brain rule' "$home/AGENTS.md" || { echo "  AGENTS.md lacks the brain rules"; fails=$((fails+1)); }
grep -qxF "Read \`$brain/index.md\` at the start of every session." "$home/AGENTS.md" || { echo "  AGENTS.md lacks the brain pointer"; fails=$((fails+1)); }
[ ! -L "$home/AGENTS.md" ] || { echo "  AGENTS.md is a link"; fails=$((fails+1)); }
[ -L "$home/kit-bin" ] && [ -L "$home/kit-docs" ] || { echo "  kit-bin or kit-docs not linked"; fails=$((fails+1)); }
[ "$(readlink "$home/skills/tagged")" = "$kit/skills/tagged" ] || { echo "  tagged kit skill not linked"; fails=$((fails+1)); }
[ "$(readlink "$home/skills/btagged")" = "$brain/skills/btagged" ] || { echo "  tagged brain skill not linked"; fails=$((fails+1)); }
[ ! -e "$home/skills/plain" ] && [ ! -e "$home/skills/bplain" ] || { echo "  an untagged skill was linked"; fails=$((fails+1)); }
for f in agents CLAUDE.md settings.json; do [ ! -e "$home/$f" ] || { echo "  $f written for codex"; fails=$((fails+1)); }; done
# the roles are readable as kit-agents (Codex has no named subagents); the brain's agents are not exposed
[ -L "$home/kit-agents" ] && [ "$(readlink "$home/kit-agents")" = "$kit/agents" ] || { echo "  kit-agents is not a link to kit/agents"; fails=$((fails+1)); }
[ -s "$home/kit-agents/reviewer.md" ] || { echo "  kit-agents/reviewer.md not readable"; fails=$((fails+1)); }
[ ! -e "$home/kit-agents/reader.md" ] || { echo "  a brain agent reached kit-agents"; fails=$((fails+1)); }
[ "$(readlink "$home/skills/typed")" = "$kit/skills/typed" ] && grep -q 'allow_implicit_invocation: false' "$home/skills/typed/agents/openai.yaml" || { echo "  typed-only tagged skill or its openai.yaml not reachable"; fails=$((fails+1)); }
[ "$(cat "$home/config.toml")" = 'model = "x"' ] || { echo "  config.toml changed"; fails=$((fails+1)); }
rules="$home/rules/kit.rules"
[ -f "$rules" ] || { echo "  rules/kit.rules missing"; fails=$((fails+1)); }
head -1 "$rules" | grep -q "^#.*$RULES_HEADER_WORDS" || { echo "  kit.rules header comment wrong"; fails=$((fails+1)); }
want="$(cat <<'R'
prefix_rule(
    pattern = ["git", "reset", "--hard"],
    decision = "forbidden",
    justification = "agent-kit deny: Bash(git reset --hard*)",
)
prefix_rule(
    pattern = ["rm", "-r"],
    decision = "forbidden",
    justification = "agent-kit deny: Bash(rm -r*)",
)
# not expressible as a prefix: Bash(security find-generic-password * -w*)
R
)"
got="$(tail -n "$BODY_FROM_LINE" "$rules" | grep -v '^$' | grep -v '^# .*rendered' )"
[ "$got" = "$want" ] || { echo "  kit.rules body differs:"; diff <(echo "$want") <(echo "$got") | sed 's/^/    /'; fails=$((fails+1)); }
! grep -q 'ssh' "$rules" || { echo "  a Read entry reached kit.rules"; fails=$((fails+1)); }
m="$home/.agent-kit/manifest.json"
jq -e --arg t "$TARGET_CODEX" '.target == $t and (.settings | length == 0) and ([.rendered[].kind] | sort == ["codex-rules","rules"])' "$m" >/dev/null || { echo "  manifest wrong: $(jq -c '{target, settings, k: [.rendered[].kind]}' "$m")"; fails=$((fails+1)); }
jq -e '[.rendered[] | select(.kind == "codex-rules")] | length == 1 and (.[0].src | endswith("kit/settings/claude/deny.json"))' "$m" >/dev/null || { echo "  codex-rules entry wrong"; fails=$((fails+1)); }

# D2: rerun is a no-op; a target change is refused; --project is refused.
before="$(snap_home)"; out="$(cx --brain "$brain")"; check "rerun" 0 $?; contains "rerun no-op" "nothing to change" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  rerun changed the home"; fails=$((fails+1)); }
out="$("$kit/bin/install" --profile "$home" 2>&1)"; check "codex to claude refused" "$EXIT_USAGE" $?; contains "target change named" "installed as --target codex" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused change touched the home"; fails=$((fails+1)); }
other="$tmp/claude-home"; mkdir -p "$other"; "$kit/bin/install" --profile "$other" >/dev/null 2>&1
out="$("$kit/bin/install" --target "$TARGET_CODEX" --profile "$other" 2>&1)"; check "claude to codex refused" "$EXIT_USAGE" $?
out="$(cx --project "$tmp")"; rc=$?; [ "$rc" -ne 0 ] || { echo "  --project accepted for codex"; fails=$((fails+1)); }

# The real deny list, rendered the way install renders it, forbids the flag forms agents type for
# recursive deletes and forced cleans. A Codex prefix rule matches whole words, so each form needs its own rule.
readonly REAL_DENY="$src/kit/settings/claude/deny.json"
readonly DECISION_FORBIDDEN="forbidden"
real_rules="$tmp/real-kit.rules"
(source "$src/kit/bin/lib.sh" && render_codex_rules "$REAL_DENY") >"$real_rules"
while IFS='|' read -r cmd pattern; do
  grep -qF "pattern = [$pattern]" "$real_rules" || { echo "  real kit.rules has no prefix_rule for: $cmd"; fails=$((fails+1)); }
  if command -v codex >/dev/null 2>&1; then
    read -r -a words <<<"$cmd"
    got="$(codex execpolicy check --rules "$real_rules" "${words[@]}" 2>&1)"
    case "$got" in *"$DECISION_FORBIDDEN"*) ;; *) echo "  codex execpolicy does not forbid: $cmd -> $got"; fails=$((fails+1)) ;; esac
  fi
done <<'CASES'
rm -rf x|"rm", "-rf"
rm -Rf x|"rm", "-Rf"
git clean -fd|"git", "clean", "-fd"
git clean -fdx|"git", "clean", "-fdx"
git clean -fx|"git", "clean", "-fx"
CASES

# a skill tagged codex that is typed-only must carry agents/openai.yaml with allow_implicit_invocation: false, else
# Codex would load it on its own. Install refuses (exit 1, nothing changed) and names the skill, for kit and brain skills.
before="$(snap_home)"
mkdir -p "$kit/skills/typedbad"
printf -- '---\nname: typedbad\ndescription: Bad.\ndisable-model-invocation: true\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n  tools: [claude, codex]\n---\nBody.\n' >"$kit/skills/typedbad/SKILL.md"
out="$(cx --brain "$brain")"; check "typed-only skill without openai.yaml" 1 $?
contains "names the skill" "typedbad" "$out"; contains "names the missing file" "openai.yaml" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused install touched the home"; fails=$((fails+1)); }
mkdir -p "$kit/skills/typedbad/agents"; printf 'policy:\n  allow_implicit_invocation: true\n' >"$kit/skills/typedbad/agents/openai.yaml"
out="$(cx --brain "$brain")"; check "typed-only skill with allow_implicit_invocation: true" 1 $?; contains "names the skill (implicit true)" "typedbad" "$out"
rm -rf "$kit/skills/typedbad"
mkdir -p "$brain/skills/btyped"
printf -- '---\nname: btyped\ndescription: B.\ndisable-model-invocation: true\nmetadata:\n  tools: [codex]\n---\nB.\n' >"$brain/skills/btyped/SKILL.md"
out="$(cx --brain "$brain")"; check "typed-only brain skill without openai.yaml" 1 $?; contains "names the brain skill" "btyped" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused brain install touched the home"; fails=$((fails+1)); }
rm -rf "$brain/skills/btyped"
out="$(cx --brain "$brain")"; check "rerun after the bad skills are gone" 0 $?
[ "$before" = "$(snap_home)" ] || { echo "  rerun after the guard changed the home"; fails=$((fails+1)); }

# The home's .env carries BRAIN_DIR for skill commands. The kit owns that line and no other.
env_file="$home/.env"
readonly OWNER_ENV_MODE=640 OWNER_ENV_PERMS=-rw-r-----
line="BRAIN_DIR='$brain'"
[ "$(cat "$env_file" 2>/dev/null)" = "$line" ] || { echo "  .env lacks the BRAIN_DIR line"; fails=$((fails+1)); }
contains "doctor checks .env" ".env sets BRAIN_DIR" "$("$kit/bin/doctor" --profile "$home" 2>&1)"
: >"$env_file"; out="$("$kit/bin/doctor" --profile "$home" 2>&1)"; contains "doctor names a lost line" ".env does not set BRAIN_DIR" "$out"
echo 'OWNER_KEY=owner-value' >"$env_file"; chmod "$OWNER_ENV_MODE" "$env_file"
out="$(cx --brain "$brain")"; check "line added beside the owner's" 0 $?; contains "env change shown" "+ .env BRAIN_DIR" "$out"
case "$out" in *owner-value*) echo "  install printed the owner's .env line"; fails=$((fails+1)) ;; esac
[ "$(cat "$env_file")" = "OWNER_KEY=owner-value
$line" ] || { echo "  owner's .env line lost"; fails=$((fails+1)); }
[ "$(ls -l "$env_file" | cut -c1-10)" = "$OWNER_ENV_PERMS" ] || { echo "  .env mode changed"; fails=$((fails+1)); }
out="$(cx --no-brain)"; check "no brain drops the line" 0 $?
[ "$(cat "$env_file")" = 'OWNER_KEY=owner-value' ] || { echo "  --no-brain: .env wrong"; fails=$((fails+1)); }
chmod a-w "$env_file"; before="$(snap_home)"
out="$(cx --brain "$brain")"; check "a read-only .env is a conflict" 1 $?; contains "read-only named" ".env is read-only" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused read-only .env touched the home"; fails=$((fails+1)); }
chmod u+w "$env_file"
echo "export BRAIN_DIR=/elsewhere" >>"$env_file"; before="$(snap_home)"
out="$(cx --brain "$brain")"; check "another BRAIN_DIR is a conflict" 1 $?; contains "conflict named" ".env already sets BRAIN_DIR" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused .env conflict touched the home"; fails=$((fails+1)); }
rm "$env_file"; out="$(cx --brain "$brain")"; check "brain again" 0 $?

# D3: uninstall leaves the home as it was.
out="$(cx --uninstall)"; check "uninstall" 0 $?
[ "$original" = "$(snap_home)" ] || { echo "  home differs after uninstall:"; diff <(echo "$original") <(snap_home) | sed 's/^/    /'; fails=$((fails+1)); }
[ ! -e "$home/rules" ] || { echo "  empty rules folder left"; fails=$((fails+1)); }
exit "$((fails > 0))"
