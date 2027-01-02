#!/usr/bin/env bash
# install --target antigravity: rules, kit-bin, kit-docs, kit-agents and skills tagged antigravity under
# config/, the deny list merged into antigravity-cli/settings.json; update and doctor know the target.
# Fake kit and fake home under mktemp; never a real ~/.gemini.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly TARGET=antigravity
readonly OVER_RULE_BYTES=25000 RULE_CAP=24000 HOOK_LIMIT_S=60
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$tmp/kit"; home="$tmp/gemini"; brain="$tmp/brain"
cfg="$home/config"; settings="$home/antigravity-cli/settings.json"; hooks="$cfg/hooks.json"
readonly CONNECTOR_LIMIT_S=5 LEGACY_LIMIT_S=30   # the Lanify connector's hook, and the old agy-guard's
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/tagged" "$kit/skills/plain" "$kit/skills/typed" "$kit/agents" "$kit/docs" \
  "$kit/settings/claude" "$brain/skills/btagged" "$brain/skills/bplain" "$cfg/skills/mine" "$home/antigravity-cli"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$src/kit/models.json" "$kit/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"; echo doc >"$kit/docs/note.txt"
meta='metadata:\n  origin: own\n  licence: own\n  share: yes\n'
printf -- "---\nname: tagged\ndescription: Tagged.\n$meta  tools: [claude, antigravity]\n---\nBody.\n" >"$kit/skills/tagged/SKILL.md"
printf -- "---\nname: plain\ndescription: Plain.\n$meta  tools: [claude, codex]\n---\nBody.\n" >"$kit/skills/plain/SKILL.md"
# typed-only needs no extra file: agy reads disable-model-invocation itself
printf -- "---\nname: typed\ndescription: Typed.\ndisable-model-invocation: true\n$meta  tools: [antigravity]\n---\nBody.\n" >"$kit/skills/typed/SKILL.md"
printf -- "---\nname: reviewer\ndescription: Reviews.\ntier: light\n$meta---\nReview.\n" >"$kit/agents/reviewer.md"
cat >"$kit/settings/claude/deny.json" <<'J'
{"permissions": {"deny": [
  "Bash(git reset --hard*)", "Bash(rm -r*)", "Bash(git checkout -- .)", "Bash(security find-generic-password * -w*)",
  "Read(~/.ssh/**)", "Read(~/.netrc)", "Read(.env)", "Read(.env.*.local)", "Read(/.claude.json)", "Edit(/hooks/**)"]}}
J
echo '# index' >"$brain/index.md"; echo '- brain rule' >"$brain/rules.local.md"
printf -- '---\nname: btagged\ndescription: B.\nmetadata:\n  tools: [antigravity]\n---\nB.\n' >"$brain/skills/btagged/SKILL.md"
printf -- '---\nname: bplain\ndescription: B.\n---\nB.\n' >"$brain/skills/bplain/SKILL.md"
echo mine >"$cfg/skills/mine/SKILL.md"; echo '{}' >"$cfg/config.json"
cp -R "$src/kit/settings/antigravity" "$kit/settings/"; mkdir -p "$kit/hooks"
for h in command-guard agy-guard merge-word push-guard kill-guard check-guard bg-job temp-rm spec-guard; do cp -R "$src/kit/hooks/$h" "$kit/hooks/"; done
# doctor runs every hook's test.sh; the real ones have their own suite
for t in "$kit"/hooks/*/test.sh; do echo 'exit 0' >"$t"; done
# the person's own hook, and the Lanify connector's member and MCP server
lanify="exec '$HOME/.local/bin/lanify' hook "
jq -n --arg c "$lanify" --argjson t "$CONNECTOR_LIMIT_S" '{theirs: {PreToolUse: [{matcher: "run_command", hooks: [{type: "command", command: "true"}]}]},
  lanify: {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: ($c + "pre-tool-use"), timeout: $t}]}]}}' >"$hooks"
echo '{"mcpServers": {"lanify": {"command": "lanify", "args": ["mcp"]}}}' >"$cfg/mcp_config.json"
original_hooks="$(jq -S . "$hooks")"
echo '{"model": "m", "permissions": {"allow": ["command(git)"], "deny": ["command(sudo)"]}}' >"$settings"
original_settings="$(jq -S . "$settings")"
# Everything but the kit's state folder and the settings file, which is compared as JSON.
snap_home() { (cd "$home" && find . -path ./.agent-kit -prune -o -path ./antigravity-cli/settings.json -prune -o -path ./config/hooks.json -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done); }
ag() { "$kit/bin/install" --target "$TARGET" --profile "$home" "$@" 2>&1; }
original="$(snap_home)"

# Dry run writes nothing.
out="$(ag --brain "$brain" --dry-run)"; check "dry run" 0 $?
[ "$original" = "$(snap_home)" ] && [ "$original_settings" = "$(jq -S . "$settings")" ] || { echo "  dry run changed the home"; fails=$((fails+1)); }
contains "dry run lists the skill link" "config/skills/tagged" "$out"
contains "dry run lists a deny rule" "command(rm -r)" "$out"
contains "dry run lists the guard hook" "config/hooks.json" "$out"
[ "$original_hooks" = "$(jq -S . "$hooks")" ] || { echo "  dry run changed hooks.json"; fails=$((fails+1)); }

# Install.
out="$(ag --brain "$brain")"; check "antigravity install" 0 $?
rules="$cfg/AGENTS.md"
grep -qx '# global rules' "$rules" || { echo "  AGENTS.md lacks the kit rules"; fails=$((fails+1)); }
grep -qx -e '- brain rule' "$rules" || { echo "  AGENTS.md lacks the brain rules"; fails=$((fails+1)); }
# Agy sets no variable and its sandbox hides the home folder, so the rules say what to do.
grep -qF "export BRAIN_DIR='$brain'; " "$rules" || { echo "  AGENTS.md does not set BRAIN_DIR"; fails=$((fails+1)); }
grep -qF 'BypassSandbox' "$rules" && grep -qF 'Operation not permitted' "$rules" || { echo "  AGENTS.md lacks the sandbox rule"; fails=$((fails+1)); }
grep -qF "$cfg" "$rules" || { echo "  AGENTS.md does not name the config folder"; fails=$((fails+1)); }
# agy refuses a read through a link that leaves config/, so the rules name the folders the links point at.
for d in docs agents bin; do grep -qF "\`$kit/$d/\`" "$rules" || { echo "  AGENTS.md does not name $kit/$d/"; fails=$((fails+1)); }; done
[ ! -L "$rules" ] || { echo "  AGENTS.md is a link"; fails=$((fails+1)); }
for l in kit-bin:bin kit-docs:docs kit-agents:agents skills/tagged:skills/tagged skills/typed:skills/typed; do
  [ "$(readlink "$cfg/${l%%:*}")" = "$kit/${l#*:}" ] || { echo "  config/${l%%:*} not linked"; fails=$((fails+1)); }
done
[ "$(readlink "$cfg/skills/btagged")" = "$brain/skills/btagged" ] || { echo "  tagged brain skill not linked"; fails=$((fails+1)); }
[ ! -e "$cfg/skills/plain" ] && [ ! -e "$cfg/skills/bplain" ] || { echo "  an untagged skill was linked"; fails=$((fails+1)); }
for f in AGENTS.md skills kit-bin agents CLAUDE.md settings.json rules; do [ ! -e "$home/$f" ] || { echo "  $f written at the home's root"; fails=$((fails+1)); }; done
want="$(jq -n --arg h "$HOME" '["command(sudo)", "command(git reset --hard)", "command(rm -r)", "command(git checkout -- .)",
  "read_file(\($h)/.ssh)", "read_file(\($h)/.netrc)", "read_file(.env)"] | sort')"
got="$(jq '.permissions.deny | sort' "$settings")"
[ "$got" = "$want" ] || { echo "  deny list differs:"; diff <(echo "$want") <(echo "$got") | sed 's/^/    /'; fails=$((fails+1)); }
jq -e '.model == "m" and .permissions.allow == ["command(git)"] and (has("env") | not)' "$settings" >/dev/null || { echo "  user settings changed"; fails=$((fails+1)); }
contains "names what has no Antigravity rule" "security find-generic-password * -w*" "$out"
contains "names the glob Read entry" "Read(.env.*.local)" "$out"
# The guard hook: added beside the user's own, and the installed command really refuses.
[ "$(jq -S '[.theirs, .lanify]' "$hooks")" = "$(jq -S '[.theirs, .lanify]' <<<"$original_hooks")" ] || { echo "  the user's or the connector's hook changed"; fails=$((fails+1)); }
guard="$(jq -r '."agent-kit-guard".PreToolUse[] | select(.matcher == "*") | .hooks[].command' "$hooks")"
contains "the guard runs command-guard of this kit" "bash '$kit/hooks/command-guard/run.sh' antigravity" "$guard"
contains "the guard has the whole limit its header asks for" "$HOOK_LIMIT_S" "$(jq '."agent-kit-guard".PreToolUse[0].hooks[0].timeout' "$hooks")"
out_guard="$(jq -nc --arg c "$tmp" '{toolCall: {name: "view_file", args: {AbsolutePath: "/x/.env.a.local"}}, cwd: $c}' | sh -c "$guard")"
contains "the installed guard denies" '"decision":"deny"' "$out_guard"
jq -e --arg t "$TARGET" '.target == $t and ([.rendered[].kind] == ["antigravity-rules"]) and (.settings | length > 0)' "$home/.agent-kit/manifest.json" >/dev/null || { echo "  manifest wrong"; fails=$((fails+1)); }

# Rerun is a no-op; target changes and --project are refused.
before="$(snap_home)"; out="$(ag --brain "$brain")"; check "rerun" 0 $?; contains "rerun no-op" "nothing to change" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  rerun changed the home"; fails=$((fails+1)); }
out="$("$kit/bin/install" --profile "$home" 2>&1)"; check "antigravity to claude refused" "$EXIT_USAGE" $?
contains "target change named" "installed as --target antigravity" "$out"
out="$(ag --project x)"; check "--project refused" "$EXIT_USAGE" $?

# Doctor: clean, then drift.
out="$("$kit/bin/doctor" --profile "$home" 2>&1)"
lacks "doctor: no link or render failure" "rerun install" "$out"
contains "doctor: settings entries" "settings entries present" "$out"
contains "doctor: guard ok" "guard hook registered" "$out"
cp "$hooks" "$tmp/hooks.bak"
jq 'del(."agent-kit-guard")' "$tmp/hooks.bak" >"$hooks"; out="$("$kit/bin/doctor" --profile "$home" 2>&1)"; contains "doctor: guard removed" "guard hook is not registered" "$out"
jq '."agent-kit-guard".enabled = false' "$tmp/hooks.bak" >"$hooks"; out="$("$kit/bin/doctor" --profile "$home" 2>&1)"; contains "doctor: guard disabled" "guard hook is not registered" "$out"
cp "$tmp/hooks.bak" "$hooks"
echo '# x' >>"$kit/hooks/push-guard/run.sh"; out="$("$kit/bin/doctor" --profile "$home" 2>&1)"; contains "doctor: guard code drift" "hooks/push-guard: changed since install" "$out"
cp "$src/kit/hooks/push-guard/run.sh" "$kit/hooks/push-guard/run.sh"
echo drift >>"$rules"; out="$("$kit/bin/doctor" --profile "$home" 2>&1)"
contains "doctor: drifted rules" "config/AGENTS.md: differs from a fresh render" "$out"
sed '$d' "$rules" >"$tmp/r" && cat "$tmp/r" >"$rules"
mkdir -p "$kit/skills/late"; printf -- "---\nname: late\ndescription: L.\n$meta  tools: [antigravity]\n---\nL.\n" >"$kit/skills/late/SKILL.md"
out="$("$kit/bin/doctor" --profile "$home" 2>&1)"; contains "doctor: new tagged skill" "skills/late: in the kit but not installed" "$out"
lacks "doctor: untagged skill ignored" "skills/plain" "$out"
rm -rf "$kit/skills/late"

# A rule file past Antigravity's per-file cap would be cut: refused.
cp "$kit/rules/AGENTS.global.md" "$tmp/rules.bak"
awk -v n="$OVER_RULE_BYTES" 'BEGIN { for (i = 0; i < n; i++) printf "x"; print "" }' >>"$kit/rules/AGENTS.global.md"
before="$(snap_home)"; out="$(ag)"; check "oversize rules refused" 1 $?; contains "size named" "$RULE_CAP" "$out"
[ "$before" = "$(snap_home)" ] || { echo "  refused install changed the home"; fails=$((fails+1)); }
cp "$tmp/rules.bak" "$kit/rules/AGENTS.global.md"

# Uninstall leaves the home as it was.
out="$(ag --uninstall)"; check "uninstall" 0 $?
[ "$original" = "$(snap_home)" ] || { echo "  home differs after uninstall:"; diff <(echo "$original") <(snap_home) | sed 's/^/    /'; fails=$((fails+1)); }
[ "$original_settings" = "$(jq -S . "$settings")" ] || { echo "  settings differ after uninstall"; fails=$((fails+1)); }
[ "$original_hooks" = "$(jq -S . "$hooks")" ] || { echo "  hooks.json differs after uninstall"; fails=$((fails+1)); }

# A home with no settings file yet gets one.
fresh="$tmp/fresh"; mkdir -p "$fresh"
out="$("$kit/bin/install" --target "$TARGET" --profile "$fresh" 2>&1)"; check "fresh home" 0 $?
jq -e '.permissions.deny | index("command(rm -r)") != null' "$fresh/antigravity-cli/settings.json" >/dev/null || { echo "  fresh home has no deny list"; fails=$((fails+1)); }

jq -e 'has("agent-kit-guard")' "$fresh/config/hooks.json" >/dev/null || { echo "  fresh home has no guard hook"; fails=$((fails+1)); }

# A profile of an older release, whose guard was agy-guard: the update takes that entry out and registers command-guard.
old="$tmp/old"; mkdir -p "$old/config"
jq -n --arg c "bash '$tmp/releases-old/v0/kit/hooks/agy-guard/run.sh'" --argjson t "$LEGACY_LIMIT_S" \
  '{"agent-kit-guard": {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c, timeout: $t}]}]}, mine: {PreToolUse: []}}' >"$old/config/hooks.json"
out="$("$kit/bin/install" --target "$TARGET" --profile "$old" 2>&1)"; check "over an old guard" 0 $?
contains "says it dropped the old guard" "hooks/agy-guard/run.sh" "$out"
jq -e --arg run "$kit/hooks/command-guard/run.sh" '[.. | .command? // empty | select(test("hooks/(lanify-reminder|leftovers|thread-leave)/") | not)] as $c | ($c | length) == 1 and ($c[0] | contains($run)) and has("mine")' "$old/config/hooks.json" >/dev/null ||
  { echo "  the old guard was not replaced:"; sed 's/^/    /' "$old/config/hooks.json"; fails=$((fails+1)); }

# A retired hook is taken out one command at a time: the person's hooks and matchers stay, inside the kit's own member
# too, and in a member of theirs that runs agy-guard next to something else. A command that only mentions it, or chains it
# with their own, is theirs.
mixed="$tmp/mixed"; mkdir -p "$mixed/config"
oldkit="$tmp/releases-old/v0/kit"
jq -n --arg guard "bash '$oldkit/hooks/agy-guard/run.sh'" --arg live "bash '$oldkit/hooks/lanify-live/run.sh' antigravity" '
  def cmd($c): {type: "command", command: $c};
  {"agent-kit-guard": {PreToolUse: [{matcher: "*", hooks: [cmd($guard), cmd("in-the-kit-group")]}, {matcher: "my-matcher", hooks: [cmd("in-the-kit-member")]}],
     PostToolUse: [{matcher: "*", hooks: [cmd("after-the-kit")]}]},
   "agent-kit-live": {Stop: [cmd($live), cmd("stop-of-mine")], SessionStart: [cmd($live)]},
   mine: {PreToolUse: [{matcher: "*", hooks: [cmd($guard), cmd("beside-agy-guard")]}], Stop: [cmd($guard), cmd("after-agy-guard")], enabled: false},
   mention: {PreToolUse: [{matcher: "*", hooks: [cmd("echo hooks/agy-guard/run.sh is gone"), cmd($guard + " && mine")]}]}}' >"$mixed/config/hooks.json"
want="$(jq -S --arg guard "bash '$oldkit/hooks/agy-guard/run.sh'" --arg live "bash '$oldkit/hooks/lanify-live/run.sh' antigravity" \
  'walk(if type == "array" then map(select(.command? as $c | $c != $guard and $c != $live)) else . end)
   | del(."agent-kit-live".SessionStart)' "$mixed/config/hooks.json")"
out="$("$kit/bin/install" --target "$TARGET" --profile "$mixed" 2>&1)"; check "over a mixed hooks file" 0 $?
contains "says it dropped the retired hooks" "hooks/agy-guard/run.sh" "$out"
got="$(jq -S --arg run "$kit/hooks/command-guard/run.sh" \
  'del(."agent-kit-lanify", ."agent-kit-leftovers") | with_entries(select(.value | tostring | contains("hooks/thread-leave/") | not)) | ."agent-kit-guard".PreToolUse |= map(select(any(.hooks[]; .command | contains($run)) | not))' "$mixed/config/hooks.json")"
[ "$want" = "$got" ] || { echo "  the person's hooks did not survive the retire step:"; diff <(echo "$want") <(echo "$got") | sed 's/^/    /'; fails=$((fails+1)); }
jq -e --arg run "$kit/hooks/command-guard/run.sh" '[.. | .command? // empty | select(contains($run))] | length == 1' "$mixed/config/hooks.json" >/dev/null ||
  { echo "  the new guard is not there once"; fails=$((fails+1)); }

# update knows the target.
repo="$tmp/repo"; remote="$tmp/remote.git"; uhome="$tmp/uhome"; mkdir -p "$repo" "$uhome"
cp -R "$kit" "$repo/kit"
git init -q --bare "$remote"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" add kit; git -C "$repo" commit -qm kit; git -C "$repo" tag v1.0.0
git -C "$repo" remote add origin "$remote"; git -C "$repo" push -q origin main v1.0.0
export AGENT_KIT_RELEASES="$tmp/releases"
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 --target "$TARGET" 2>&1)"; check "update first install" 0 $?
[ -L "$uhome/config/skills/tagged" ] || { echo "  update did not install the skills: $out"; fails=$((fails+1)); }
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 2>&1)"; check "update reads the target from the manifest" 0 $?
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 --target claude 2>&1)"; check "update refuses another target" "$EXIT_USAGE" $?

# An update to the next release leaves the connector's entries as they are.
jq --arg c "$lanify" --argjson t "$CONNECTOR_LIMIT_S" \
  '.lanify = {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: ($c + "pre-tool-use"), timeout: $t}]}]}' \
  "$uhome/config/hooks.json" >"$tmp/uhooks.json" && cp "$tmp/uhooks.json" "$uhome/config/hooks.json"
echo '{"mcpServers": {"lanify": {"command": "lanify", "args": ["mcp"]}}}' >"$uhome/config/mcp_config.json"
connector="$(jq -S .lanify "$uhome/config/hooks.json")"; connector_mcp="$(cat "$uhome/config/mcp_config.json")"
echo more >>"$repo/kit/docs/note.txt"; git -C "$repo" commit -qam more; git -C "$repo" tag v1.0.1; git -C "$repo" push -q origin main v1.0.1
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.1 2>&1)"; check "update to the next release" 0 $?
[ "$(jq -S .lanify "$uhome/config/hooks.json")" = "$connector" ] || { echo "  update changed the connector's hook"; fails=$((fails+1)); }
[ "$(cat "$uhome/config/mcp_config.json")" = "$connector_mcp" ] || { echo "  update changed the connector's server"; fails=$((fails+1)); }
exit "$((fails > 0))"
