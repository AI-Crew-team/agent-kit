#!/usr/bin/env bash
# kit/bin/doctor against a fake repo and throwaway profiles.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/old-gitleaks.sh
source "$src/tests/lib/old-gitleaks.sh"
readonly SHIFT_LABEL_AND_TEXT=2
readonly RULE_LINES_OVER_LIMIT=41
readonly TIGHT_DESC_BYTES=10
readonly TIGHT_PLUGINS=5
readonly TIGHT_MCP=2
readonly BIG_AGENTS_BYTES=9000
readonly AGENTS_LIMIT_BYTES=8000
readonly SMALL_INDEX_BYTES=100
readonly INDEX_LIMIT_BYTES=3000
readonly NOT_A_CELL=3
fixture   # $tmp/repo with bin/ copied, fake denylist, git repo
mkdir -p "$repo/kit/bin" "$repo/kit/skills/alpha" "$repo/kit/hooks/guard" "$repo/kit/rules" "$repo/kit/settings/claude"
cp -R "$src"/kit/bin/. "$repo/kit/bin/"; cp "$src/kit/budgets.json" "$repo/kit/"
kit="$repo/kit"; prof="$tmp/profile"; mkdir -p "$prof"
export T3CODE_HOME="$tmp/no-t3" AGENT_KIT_SETTINGS="$tmp/no-settings.json"   # not this machine's T3 Code or settings
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/guard/meta.yaml"
echo 'exit 0' >"$kit/hooks/guard/test.sh"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
cp "$src/kit/tiers.json" "$kit/"; mkdir -p "$kit/agents" "$kit/docs"
echo "a doc the skills point at" >"$kit/docs/stages.md"
printf -- '---\nname: finder\ndescription: Finds.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nFind it.\n' >"$kit/agents/finder.md"
doc() { "$kit/bin/doctor" "$@" 2>&1; }
expect_fail() {   # expect_fail LABEL TEXT ARGS...
  local label="$1" text="$2"; shift "$SHIFT_LABEL_AND_TEXT"
  local out rc; out="$(doc "$@")"; rc=$?
  check "$label" 1 "$rc"; contains "$label (message)" "$text" "$out"
}

export AGENT_KIT_PACKAGE_LIB="$tmp/no-package"
out="$(doc)"; check "clean kit" 0 $?
# gitleaks: the packaged one counts, and one too old to scan a text is a failure
path_without_gitleaks "$tmp/nogl"
old_gitleaks_make "$tmp/gl-packaged/bin" 8.16.0; old_gitleaks_make "$tmp/gl-pieces" 8.18.4; old_gitleaks_make "$tmp/gl-old" 8.16.0; old_gitleaks_make "$tmp/gl-ancient" 8.10.0
out="$(PATH="$tmp/nogl" doc)"; check "no gitleaks anywhere" 1 $?; contains "no gitleaks anywhere" "tools missing: gitleaks" "$out"
out="$(AGENT_KIT_PACKAGE_LIB="$tmp/gl-packaged" PATH="$tmp/nogl" doc)"; check "gitleaks only from the package" 0 $?
lacks "gitleaks only from the package" "tools missing" "$out"
out="$(PATH="$tmp/gl-old:$tmp/nogl" doc)"; check "gitleaks 8.16 is enough" 0 $?; lacks "gitleaks 8.16 is enough" "too old" "$out"
out="$(PATH="$tmp/gl-pieces:$tmp/nogl" doc)"; check "a gitleaks that reads in pieces" 1 $?
contains "a gitleaks that reads in pieces is a FAIL that says so" "reads a file in pieces" "$(grep -E '^ *FAIL .*gitleaks' <<<"$out")"
out="$(PATH="$tmp/gl-ancient:$tmp/nogl" doc)"; check "gitleaks 8.10 is too old" 1 $?
contains "gitleaks 8.10 is a FAIL that says so" "too old" "$(grep -E '^ *FAIL .*gitleaks' <<<"$out")"
out="$(AGENT_KIT_PACKAGE_LIB="$tmp/gl-packaged" PATH="$tmp/gl-ancient:$tmp/nogl" doc)"; check "the packaged gitleaks is the one judged" 0 $?
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || echo "  fixture install failed"
out="$(doc --profile "$prof")"; check "fresh install" 0 $?; contains "links counted (alpha, kit-bin, kit-docs)" "links checked: 3" "$out"; contains "agents counted" "agents checked: 1" "$out"

# kit-docs is a link like kit-bin: a missing or redirected one fails the profile check and names the link.
rm "$prof/kit-docs"; expect_fail "deleted kit-docs link" "kit-docs: link missing" --profile "$prof"
ln -s /elsewhere "$prof/kit-docs"; expect_fail "redirected kit-docs link" "kit-docs: points to /elsewhere" --profile "$prof"
rm "$prof/kit-docs"; ln -s "$kit/docs" "$prof/kit-docs"
echo "edited" >>"$kit/docs/stages.md"; expect_fail "changed kit docs" "kit-docs: changed since install; rerun install" --profile "$prof"
echo "a doc the skills point at" >"$kit/docs/stages.md"
out="$(doc --profile "$prof")"; check "kit-docs restored" 0 $?; contains "links counted again" "links checked: 3" "$out"

# Kit-level failures.
printf -- '---\nname: wrong\ndescription: x\n---\n' >"$kit/skills/alpha/SKILL.md"
out="$(doc)"; check "bad skill" 1 $?; contains "name rule" "frontmatter name must equal" "$out"; contains "meta rule" "metadata lacks origin licence share" "$out"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"

# Skill lint: a FAIL fails doctor and names the skill; warnings are counted.
out="$(doc)"; contains "lint runs" "skill lint: 1 skills, 0 FAIL" "$out"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nOpen the Trello board.\n' >"$kit/skills/alpha/SKILL.md"
out="$(doc)"; check "lint fail" 1 $?; contains "lint fail named" "skill alpha: lint: SKILL.md:9: names the tracker \"Trello\"" "$out"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo 'echo boom; exit 1' >"$kit/hooks/guard/test.sh"
expect_fail "failing hook test" "hook guard: tests fail"
echo 'exit 0' >"$kit/hooks/guard/test.sh"
mkdir -p "$kit/hooks/bare"; expect_fail "hook without test or meta" "hook bare: no test.sh"; rm -r "$kit/hooks/bare"
for i in $(seq "$RULE_LINES_OVER_LIMIT"); do echo "- line $i"; done >"$kit/rules/AGENTS.global.md"
expect_fail "rules over 40 lines" "global rules lines: 41 lines, over the limit of 40"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf -- '- two\n' >>"$kit/rules/AGENTS.global.md"; expect_fail "rule without evidence" "2 bullets but 1 evidence rows"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
echo '{bad' >"$kit/settings/claude/broken.json"; expect_fail "broken fragment" "not a JSON object: settings/claude/broken.json"; rm "$kit/settings/claude/broken.json"

# A hook's test.sh runs with the GIT_* variables of a git hook unset (189e3e5): this fake hook's test fails when any is set.
# The variables point at the fixture repo, never at the real one.
mkdir -p "$kit/hooks/gitenv"; printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/gitenv/meta.yaml"
cat >"$kit/hooks/gitenv/test.sh" <<'T'
bad=""; for v in GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; do [ -z "${!v:-}" ] || bad="$bad $v"; done
[ -z "$bad" ] || { echo "set in the hook test:$bad"; exit 1; }
T
out="$(GIT_DIR="$repo/.git" GIT_WORK_TREE="$repo" GIT_INDEX_FILE="$repo/.git/index" doc)"; rc=$?
check "hook tests run without GIT_DIR, GIT_WORK_TREE, GIT_INDEX_FILE" 0 "$rc"
contains "gitenv hook passes" "hook gitenv: tests pass" "$out"; lacks "gitenv hook sees no GIT_* variable" "set in the hook test" "$out"
rm -r "$kit/hooks/gitenv"

# Profile drift.
echo 'more' >>"$kit/skills/alpha/SKILL.md"
expect_fail "changed skill" "skills/alpha: changed since install; rerun install" --profile "$prof"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
out="$(doc --profile "$prof")"; check "reinstall clears drift" 0 $?
echo '{}' >"$prof/.agent-kit/manifest.pending"
expect_fail "unfinished install" "did not finish (manifest.pending)" --profile "$prof"
rm "$prof/.agent-kit/manifest.pending"
printf 'exit 0 %s v2\n' '#' >"$kit/hooks/guard/test.sh"
expect_fail "changed hook" "hook hooks/guard: changed since install" --profile "$prof"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
mkdir -p "$kit/skills/beta"; printf -- '---\nname: beta\ndescription: b\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n' >"$kit/skills/beta/SKILL.md"
expect_fail "new kit skill" "skills/beta: in the kit but not installed" --profile "$prof"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
rm "$prof/skills/alpha"; expect_fail "deleted link" "skills/alpha: link missing" --profile "$prof"
ln -s /elsewhere "$prof/skills/alpha"; expect_fail "redirected link" "skills/alpha: points to /elsewhere" --profile "$prof"
rm "$prof/skills/alpha"; ln -s "$kit/skills/alpha" "$prof/skills/alpha"
jq '.permissions.deny = []' "$prof/settings.json" >"$tmp/s" && cp "$tmp/s" "$prof/settings.json"
out="$(doc --profile "$prof")"; check "removed entry is a warning" 0 $?; contains "removed entry named" "settings.json permissions.deny: kit entry removed or changed by hand" "$out"

# Startup proxies: own skill + an enabled plugin with two skills (one hidden), plugin MCP, user MCP.
plug="$tmp/plugin"; mkdir -p "$plug/skills/p1" "$plug/skills/p2" "$plug/.claude-plugin"
printf -- '---\nname: p1\ndescription: >\n  Folded\n  description.\n---\n' >"$plug/skills/p1/SKILL.md"
printf -- '---\nname: p2\ndescription: Hidden one.\ndisable-model-invocation: true\n---\n' >"$plug/skills/p2/SKILL.md"
echo '{"mcpServers": {}}' >"$plug/.mcp.json"
jq -n --arg d "$plug" '{plugins: {"p@m": [{installPath: $d}]}}' >"$prof/plugins.json"; mkdir -p "$prof/plugins"; mv "$prof/plugins.json" "$prof/plugins/installed_plugins.json"
jq '.enabledPlugins = {"p@m": true, "off@m": false}' "$prof/settings.json" >"$tmp/s" && cp "$tmp/s" "$prof/settings.json"
echo '{"mcpServers": {"a": {}, "b": {}}}' >"$prof/.claude.json"
out="$(doc --profile "$prof")"
# alpha "Does alpha things." 18 + beta "b" 1 + p1 "Folded description." 19 = 38
contains "description bytes" "skill descriptions: 38 / 4500" "$out"
contains "plugin count" "enabled plugins: 1 / 5" "$out"
contains "mcp count" "MCP servers (user + plugins): 3 / 3" "$out"
jq -n --argjson d "$TIGHT_DESC_BYTES" --argjson p "$TIGHT_PLUGINS" --argjson m "$TIGHT_MCP" '{skill_description_bytes: $d, enabled_plugins: $p, mcp_servers: $m}' >"$tmp/tight.json"
out="$(doc --profile "$prof" --budgets "$tmp/tight.json")"; check "over budget" 1 $?
contains "desc over" "skill descriptions: 38 bytes, over the limit of 10" "$out"; contains "mcp over" "over the limit of 2" "$out"

# An agent whose tools name an MCP server the profile lacks: a warning naming agent and server, once per server.
lacks "no MCP agent yet" "its tools need MCP server" "$out"
printf -- '---\nname: looker\ntools: Read, mcp__docs__*, mcp__docs__query, mcp__a__x, mcp__plugin_p_srv__y\n---\n' >"$prof/agents/looker.md"
out="$(doc --profile "$prof")"; check "missing agent MCP server is a warning" 0 $?
contains "missing server named" "agent looker: its tools need MCP server 'docs'" "$out"
[ "$(grep -c "MCP server 'docs'" <<<"$out")" = 1 ] || { echo "  missing server warned more than once"; fails=$((fails+1)); }
contains "plugin server missing too" "MCP server 'plugin_p_srv'" "$out"
lacks "user-scope server found" "MCP server 'a'" "$out"
echo '{"mcpServers": {"srv": {}}}' >"$plug/.mcp.json"
jq '.mcpServers.docs = {}' "$prof/.claude.json" >"$tmp/c" && cp "$tmp/c" "$prof/.claude.json"
out="$(doc --profile "$prof")"
lacks "plugin and user servers found" "its tools need MCP server" "$out"; contains "agent servers counted" "MCP servers agents need: 3, all set up" "$out"
rm "$prof/agents/looker.md"; echo '{"mcpServers": {}}' >"$plug/.mcp.json"; echo '{"mcpServers": {"a": {}, "b": {}}}' >"$prof/.claude.json"


# Agents and tiers.
printf -- '---\nname: finder\ndescription: Finds.\nmodel: opus\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n' >"$tmp/finder.md"
cp "$kit/agents/finder.md" "$tmp/finder.ok"; cp "$tmp/finder.md" "$kit/agents/finder.md"
out="$(doc)"; check "agent with model" 1 $?; contains "model refused" "agent finder: names a model" "$out"; contains "tier missing" "agent finder: no tier" "$out"
cp "$tmp/finder.ok" "$kit/agents/finder.md"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
out="$(doc --profile "$prof")"; check "rendered agent matches" 0 $?
jq '.claude.light = {"model": "sonnet"}' "$kit/tiers.json" >"$tmp/t" && cp "$tmp/t" "$kit/tiers.json"
expect_fail "tier changed after install" "agents/finder.md: differs from a fresh render" --profile "$prof"
jq '.claude.light = {"model": "haiku"}' "$kit/tiers.json" >"$tmp/t" && cp "$tmp/t" "$kit/tiers.json"
echo extra >>"$prof/agents/finder.md"
expect_fail "hand-edited agent" "agents/finder.md: differs from a fresh render" --profile "$prof"
cp "$src/kit/tiers.json" "$kit/"
out="$(doc)"; check "v2 tiers" 0 $?
contains "tiers line names every tool" "tiers: light, standard, strong, top, inherit for claude, codex, gemini, grok" "$out"
bad_tiers() {   # bad_tiers LABEL JQ-FILTER CELL-NAMED: doctor fails on the changed file and names the cell
  jq "$2" "$src/kit/tiers.json" >"$kit/tiers.json"
  expect_fail "$1" "tiers.json: $3"
  cp "$src/kit/tiers.json" "$kit/"
}
bad_tiers "tool missing" 'del(.codex)' "codex"
bad_tiers "tier missing" 'del(.gemini.inherit)' "gemini.inherit"
bad_tiers "top missing" 'del(.claude.top)' "claude.top"
bad_tiers "cell is a number" ".grok.top = $NOT_A_CELL" "grok.top"
bad_tiers "empty model" '.codex.light = {"model": ""}' "codex.light"
bad_tiers "unknown effort" '.codex.strong.effort = "huge"' "codex.strong"
bad_tiers "empty family" '.codex.light = {"family": ""}' "codex.light: empty family"
bad_tiers "model and family" '.codex.light = {"model": "x", "family": "sol"}' "codex.light: model and family together"
bad_tiers "family under claude" '.claude.light = {"family": "sol"}' "claude.light: family is only for codex and gemini"
bad_tiers "family under grok" '.grok.top = {"family": "sol"}' "grok.top: family is only for codex and gemini"
bad_tiers "cursor key" '.cursor = .claude' "cursor"
# An effort renders, and the re-render in doctor agrees with install.
perl -ni -e 'print unless /^extra$/' "$prof/agents/finder.md"   # undo the hand edit above, or install refuses to overwrite it
jq '.claude.light = {"model": "haiku", "effort": "low"}' "$src/kit/tiers.json" >"$kit/tiers.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1; check "install with an effort cell" 0 $?
grep -qx 'effort: low' "$prof/agents/finder.md" || { echo "  effort line not rendered"; fails=$((fails+1)); }
out="$(doc --profile "$prof")"; check "agent with effort matches" 0 $?
cp "$src/kit/tiers.json" "$kit/"; "$kit/bin/install" --profile "$prof" >/dev/null 2>&1
# A profile installed from a release copy with a v1 tiers.json (string cells) still re-renders the same.
old="$tmp/oldkit"; cp -R "$kit" "$old"
jq 'with_entries(.value |= with_entries(.value |= (if type == "object" then .model else . end)))' "$src/kit/tiers.json" \
  | jq 'with_entries(select(.key == "claude")) | .claude |= del(.inherit)' >"$old/tiers.json"
oldprof="$tmp/oldprof"; mkdir -p "$oldprof"
"$old/bin/install" --profile "$oldprof" >/dev/null 2>&1; check "install from a v1 kit" 0 $?
out="$(doc --profile "$oldprof")"; lacks "v1 profile re-renders" "differs from a fresh render" "$out"
grep -qx 'model: haiku' "$oldprof/agents/finder.md" || { echo "  v1 kit did not render model: haiku"; fails=$((fails+1)); }

# Projects and brain.
proj="$tmp/proj"; mkdir -p "$proj"; head -c "$BIG_AGENTS_BYTES" /dev/zero | tr '\0' a >"$proj/AGENTS.md"
expect_fail "big AGENTS.md" "AGENTS.md: $BIG_AGENTS_BYTES bytes, over the limit of $AGENTS_LIMIT_BYTES" --project "$proj"
mkdir -p "$tmp/brain"; head -c "$SMALL_INDEX_BYTES" /dev/zero | tr '\0' a >"$tmp/brain/index.md"
out="$(doc --brain "$tmp/brain")"; check "small brain index" 0 $?; contains "brain measured" "index.md: $SMALL_INDEX_BYTES / $INDEX_LIMIT_BYTES" "$out"
printf -- '- one\n- two\n' >"$tmp/brain/rules.local.md"; printf '| Rule | Why | E |\n|---|---|---|\n| one | x | y |\n' >"$tmp/brain/rules.why.local.md"
out="$(doc --brain "$tmp/brain")"; check "brain rule without evidence" 1 $?; contains "brain evidence named" "brain rules: 2 bullets but 1 evidence rows" "$out"
printf '| two | x | y |\n' >>"$tmp/brain/rules.why.local.md"
out="$(doc --brain "$tmp/brain")"; check "brain rules with evidence" 0 $?; contains "brain evidence ok" "every brain rule has its evidence row (2)" "$out"
# The private layer is gone: --private is an unknown option, and a manifest still holding a `private` key from an older
# install draws no warning and no error (the next update drops it).
readonly EXIT_USAGE=2 STALE_KEY=private STALE_LAYER_DIR=gone-layer
out="$(doc --private "$tmp/brain")"; check "doctor --private" "$EXIT_USAGE" $?
out="$(doc --brain "$tmp/brain" --private "$tmp/brain")"; check "doctor --brain --private" "$EXIT_USAGE" $?
! grep -qi 'private layer' "$kit/bin/doctor" || { echo "  kit/bin/doctor still names the private layer"; fails=$((fails+1)); }
pp="$tmp/pprofile"; mkdir -p "$pp"
"$kit/bin/install" --profile "$pp" --brain "$tmp/brain" >/dev/null 2>&1 || echo "  fixture install with a brain failed"
out="$(doc --profile "$pp")"; check "profile with a brain" 0 $?; plain_out="$out"
for layer in "$tmp/$STALE_LAYER_DIR" "$tmp/brain"; do   # a folder that is gone, and one that exists
  jq --arg k "$STALE_KEY" --arg v "$layer" '.[$k] = $v' "$pp/.agent-kit/manifest.json" >"$tmp/stale-manifest" && cp "$tmp/stale-manifest" "$pp/.agent-kit/manifest.json"
  out="$(doc --profile "$pp")"; check "stale private key ($layer)" 0 $?
  lacks "no warning for a stale private key ($layer)" "private" "$out"
  lacks "no WARN for a stale private key ($layer)" "WARN" "$(grep -vxF -- "$plain_out" <<<"$out")"
  [ "$(grep -c . <<<"$out")" = "$(grep -c . <<<"$plain_out")" ] || { echo "  stale private key ($layer): doctor prints a different number of lines"; fails=$((fails+1)); }
done
jq --arg k "$STALE_KEY" 'del(.[$k])' "$pp/.agent-kit/manifest.json" >"$tmp/stale-manifest" && cp "$tmp/stale-manifest" "$pp/.agent-kit/manifest.json"
out="$(doc --profile "$tmp/nope")"; check "missing profile" 1 $?

# A Codex home: AGENTS.md, links for skills tagged codex, rules/kit.rules. Doctor skips the Claude-only
# startup checks and the agents, re-renders rules and kit.rules, and notices a skill tagged after the install.
cdx="$tmp/codex"; mkdir -p "$cdx"
printf '{"permissions": {"deny": ["Bash(git reset --hard*)", "Bash(security find-generic-password * -w*)", "Read(~/.ssh/**)"]}}\n' >"$kit/settings/claude/deny.json"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n  tools: [claude, codex]\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
"$kit/bin/install" --profile "$cdx" --target codex --no-brain >/dev/null 2>&1 || { echo "  fixture Codex install failed"; fails=$((fails+1)); }
out="$(doc --profile "$cdx")"; check "fresh Codex install" 0 $?
lacks "no failure line on a fresh Codex install" "  FAIL " "$out"
lacks "untagged skill not reported" "skills/beta: in the kit but not installed" "$out"
lacks "agents not reported" "agents/finder.md" "$out"
lacks "no settings.json check" "settings.json" "$out"
lacks "no plugin check" "enabled plugins" "$out"
lacks "no MCP check" "MCP servers" "$out"
mkdir -p "$kit/skills/gamma"; printf -- '---\nname: gamma\ndescription: g\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n  tools: [codex]\n---\n' >"$kit/skills/gamma/SKILL.md"
expect_fail "skill tagged after the install" "skills/gamma: in the kit but not installed" --profile "$cdx"
"$kit/bin/install" --profile "$cdx" --target codex --no-brain >/dev/null 2>&1
out="$(doc --profile "$cdx")"; check "Codex reinstall clears it" 0 $?
cp "$cdx/rules/kit.rules" "$tmp/kit.rules"; echo '# hand edit' >>"$cdx/rules/kit.rules"
expect_fail "hand-edited kit.rules" "rules/kit.rules: differs from a fresh render" --profile "$cdx"
cp "$tmp/kit.rules" "$cdx/rules/kit.rules"
out="$(doc --profile "$cdx")"; check "kit.rules restored" 0 $?
cp "$kit/rules/AGENTS.global.md" "$tmp/rules.saved"; cp "$kit/rules/AGENTS.global.why.md" "$tmp/rules-why.saved"
echo '- changed' >>"$kit/rules/AGENTS.global.md"; printf '| changed | it broke |\n' >>"$kit/rules/AGENTS.global.why.md"
expect_fail "Codex AGENTS.md is re-rendered" "AGENTS.md: differs from a fresh render" --profile "$cdx"
cp "$tmp/rules.saved" "$kit/rules/AGENTS.global.md"; cp "$tmp/rules-why.saved" "$kit/rules/AGENTS.global.why.md"
rm -r "$kit/skills/gamma" "$kit/settings/claude/deny.json"

# A profile's manifest can be written by anything that reaches the profile folder: doctor never runs a program it names.
mkdir -p "$cdx/evil/bin"; printf '#!/bin/sh\ntouch "%s"\n' "$tmp/ran" >"$cdx/evil/bin/install"; chmod +x "$cdx/evil/bin/install"
cp "$cdx/.agent-kit/manifest.json" "$tmp/cm"; jq --arg k "$cdx/evil" '.kit = $k' "$tmp/cm" >"$cdx/.agent-kit/manifest.json"
out="$(doc --profile "$cdx")"; rc=$?
check "a kit named by the manifest fails the profile" 1 "$rc"
contains "a kit named by the manifest is flagged" "installed from another kit copy: $cdx/evil" "$out"
contains "a kit named by the manifest cannot vouch for the profile" "kit item is gone; rerun install" "$out"
[ ! -e "$tmp/ran" ] || { echo "  doctor ran a program the manifest named"; fails=$((fails+1)); }
cp "$tmp/cm" "$cdx/.agent-kit/manifest.json"

exit "$fails"
