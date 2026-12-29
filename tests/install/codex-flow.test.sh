#!/usr/bin/env bash
# The delivery flow in a Codex home, without Claude Code (private v1). Real kit, fake Codex home under mktemp, never a real
# ~/.codex and no network. The contract:
#   - the five entry skills (scaffold, planning, build, playtest, release) and the flow skill they hand over to
#     (clarify) are tagged codex, still typed-only, and carry agents/openai.yaml with allow_implicit_invocation: false,
#     so Codex starts them only when the owner types `$name`;
#   - the roles (kit/agents/*.md) are readable in the home as DIR/kit-agents (a link, like kit-bin and kit-docs), because
#     Codex has no named subagent types: the skill text says "read kit-agents/<role>.md" and runs the role from it;
#   - the Claude-style rendered DIR/agents, CLAUDE.md and settings.json stay unwritten;
#   - Cursor, Grok Build and every other name stay unvalidated targets: install refuses them and writes nothing;
#   - kit/bin/stages/loop documents --provider and AGENT_KIT_LOOP_CODEX (the loop's own behaviour is tests/loop/loop-codex.test.sh).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly TARGET_CODEX=codex
readonly OPENAI_YAML=agents/openai.yaml
readonly ROLES_LINK=kit-agents
readonly ENTRY_SKILLS=(scaffold planning build playtest release)
readonly SUPPORT_SKILLS=(clarify)
readonly ROLE_NAMES=(test-author builder reviewer manual-tester critic brief-reader mutation-judge)
readonly ROLE_SKILLS=(planning build playtest release)   # these run roles, so their text says where the role files are
readonly CLAUDE_ONLY_ENV_VAR='CLAUDE_SKILL_DIR'
readonly SKILL_DIR_FALLBACK='folder that holds'
readonly UNSUPPORTED_TARGETS=(grok-build cursor-agent)
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
home="$tmp/codex-home"; mkdir -p "$home/skills/mine"; echo mine >"$home/skills/mine/SKILL.md"; echo 'model = "x"' >"$home/config.toml"
snap_home() { (cd "$home" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done); }
original="$(snap_home)"
install() { "$src/kit/bin/install" --target "$TARGET_CODEX" --profile "$home" "$@" 2>&1; }

# fm_has FILE REGEX: a frontmatter line matches.
fm_has() { awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm' "$1" | grep -Eq "$2"; }
readonly TAG_RE='^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?codex([, ][^]]*)?\]'
readonly TYPED_RE='^disable-model-invocation:[[:space:]]*true'

# --- install the real kit -------------------------------------------------------------------------------------------------
out="$(install)"; check "real kit installs into a codex home" 0 $?
for s in "${ENTRY_SKILLS[@]}" "${SUPPORT_SKILLS[@]}"; do
  f="$src/kit/skills/$s/SKILL.md"
  fm_has "$f" "$TAG_RE" || { echo "  $s: metadata.tools lacks codex"; fails=$((fails+1)); }
  fm_has "$f" "$TYPED_RE" || { echo "  $s: lost disable-model-invocation: it must stay typed-only"; fails=$((fails+1)); }
  yaml="$src/kit/skills/$s/$OPENAI_YAML"
  { [ -f "$yaml" ] && grep -q '^policy:' "$yaml" && grep -qE '^[[:space:]]+allow_implicit_invocation:[[:space:]]*false[[:space:]]*$' "$yaml"; } \
    || { echo "  $s: $OPENAI_YAML lacks policy.allow_implicit_invocation: false"; fails=$((fails+1)); }
  [ "$(readlink "$home/skills/$s")" = "$src/kit/skills/$s" ] || { echo "  $s: not linked into the codex home"; fails=$((fails+1)); }
  [ -f "$home/skills/$s/$OPENAI_YAML" ] || { echo "  $s: $OPENAI_YAML not reachable through the link"; fails=$((fails+1)); }
done
# the scaffold skill's script travels with the link: a Codex session runs it from the skill folder
[ -f "$home/skills/scaffold/scripts/scaffold.sh" ] || { echo "  scaffold: scripts/scaffold.sh not reachable in the codex home"; fails=$((fails+1)); }
[ "$(cat "$home/skills/mine/SKILL.md")" = mine ] || { echo "  the owner's own skill changed"; fails=$((fails+1)); }

# --- roles ----------------------------------------------------------------------------------------------------------------
[ -L "$home/$ROLES_LINK" ] && [ "$(readlink "$home/$ROLES_LINK")" = "$src/kit/agents" ] || { echo "  $ROLES_LINK is not a link to kit/agents"; fails=$((fails+1)); }
for r in "${ROLE_NAMES[@]}"; do
  [ -s "$home/$ROLES_LINK/$r.md" ] || { echo "  role $r.md not readable as $ROLES_LINK/$r.md"; fails=$((fails+1)); }
done
for f in agents CLAUDE.md settings.json; do [ ! -e "$home/$f" ] || { echo "  $f written for codex"; fails=$((fails+1)); }; done
[ "$(cat "$home/config.toml")" = 'model = "x"' ] || { echo "  config.toml changed"; fails=$((fails+1)); }
# each skill that runs roles says where the role files are
for s in "${ROLE_SKILLS[@]}"; do
  grep -qF "$ROLES_LINK/" "$src/kit/skills/$s/SKILL.md" || { echo "  $s: SKILL.md never says to read a role from $ROLES_LINK/<role>.md"; fails=$((fails+1)); }
done

# --- typed-only text: how the owner starts it in Codex, and no Claude-only variable without a fallback ---------------------
for s in "${ENTRY_SKILLS[@]}" "${SUPPORT_SKILLS[@]}"; do
  f="$src/kit/skills/$s/SKILL.md"
  grep -qF "\$$s" "$f" || { echo "  $s: SKILL.md never names the Codex way to start it (\$$s)"; fails=$((fails+1)); }
  if grep -rqF "$CLAUDE_ONLY_ENV_VAR" "$src/kit/skills/$s"; then
    grep -qF "$SKILL_DIR_FALLBACK" "$f" || { echo "  $s: uses $CLAUDE_ONLY_ENV_VAR without saying what to do when it is empty"; fails=$((fails+1)); }
  fi
done

# --- rerun, dry run, uninstall --------------------------------------------------------------------------------------------
before="$(snap_home)"; out="$(install)"; check "rerun" 0 $?; contains "rerun is a no-op" "nothing to change" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  rerun changed the home"; fails=$((fails+1)); }
out="$(install --uninstall)"; check "uninstall" 0 $?
[ "$original" = "$(snap_home)" ] || { echo "  home differs after uninstall:"; diff <(echo "$original") <(snap_home) | sed 's/^/    /'; fails=$((fails+1)); }
out="$(install --dry-run)"; check "dry run" 0 $?
[ "$original" = "$(snap_home)" ] || { echo "  dry run changed the home"; fails=$((fails+1)); }
contains "dry run lists the roles link" "$ROLES_LINK" "$out"
contains "dry run lists the build skill" "skills/build" "$out"

# --- no other target is validated -----------------------------------------------------------------------------------------
for t in "${UNSUPPORTED_TARGETS[@]}"; do
  out="$("$src/kit/bin/install" --target "$t" --profile "$home" 2>&1)"; check "--target $t refused" "$EXIT_USAGE" $?
  contains "--target $t says what is allowed" "--target must be" "$out"; contains "--target $t lists codex" "codex" "$out"
  [ "$original" = "$(snap_home)" ] || { echo "  --target $t touched the home"; fails=$((fails+1)); }
done

# --- the docs and the driver say how the flow runs on Codex ---------------------------------------------------------------
readme="$src/kit/README.md"
grep -qF "$ROLES_LINK" "$readme" || { echo "  README: the Codex section does not name $ROLES_LINK"; fails=$((fails+1)); }
! grep -qF 'the delivery flow skills (an untagged skill stays out)' "$readme" || { echo "  README still says the Codex home leaves the delivery flow skills out"; fails=$((fails+1)); }
out="$("$src/kit/bin/stages/loop" --help 2>&1)"; check "loop --help" 0 $?
contains "loop --help names --provider" "--provider" "$out"
contains "loop --help names the Codex executable variable" "AGENT_KIT_LOOP_CODEX" "$out"
grep -qF -- '--provider codex' "$src/kit/docs/stages.md" || { echo "  stages.md: the autoloop section does not name --provider codex"; fails=$((fails+1)); }
exit "$((fails > 0))"
