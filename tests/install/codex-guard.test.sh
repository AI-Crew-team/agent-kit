#!/usr/bin/env bash
# install --target codex registers command-guard in hooks.json: the whole limit its header asks for, a block when it fails,
# a command that stays the same across releases (Codex stores trust per command), beside the person's own and the Lanify
# connector's hooks, whose place and stored trust stay. doctor tells a trusted guard from one that only is registered.
# Fake kit and fake homes under mktemp; never a real ~/.codex, no codex run.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
readonly HOOK_LIMIT_S=60 CONNECTOR_LIMIT_S=5 HASH_BITS=256
# The groups of hooks.json by place: the kit's follows the person's, the connector's follows the kit's.
readonly OURS_AT=1 CONNECTOR_AT=2 TWO_GROUPS=2
readonly OTHER_HASH="sha256:11" CONNECTOR_HASH="sha256:22"   # stored hashes that are not the kit's
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$tmp/kit"; brain="$tmp/brain"; home="$tmp/codex-home"
fake_kit "$kit" "$brain"
hooks="$home/hooks.json"; config="$home/config.toml"; mkdir -p "$home"
cx() { "$kit/bin/install" --target codex --profile "$home" "$@" 2>&1; }
doctor() { "$kit/bin/doctor" --profile "$home" 2>&1; }
want_command="bash '$home/kit-bin/../hooks/command-guard/run.sh' codex"
ours() {   # ours FILE: how many groups run command-guard
  jq '[.hooks.PreToolUse[]? | select(any(.hooks[]?; .command | contains("/command-guard/run.sh")))] | length' "$1"
}
group_at() { jq -cS ".hooks.PreToolUse[$2]" "$1"; }   # group_at FILE INDEX

# The person's own hook and the connector's, with the trust Codex stored for them.
lanify="exec '$HOME/.local/bin/lanify' hook "
jq -n --arg c "$lanify" --argjson t "$CONNECTOR_LIMIT_S" '{hooks: {PreToolUse: [{matcher: "^Bash$", hooks: [{type: "command", command: "true"}]}],
  Stop: [{hooks: [{type: "command", command: ($c + "stop"), timeout: $t}]}]}}' >"$hooks"
cat >"$config" <<T
model = "x"

[mcp_servers.lanify]
command = "lanify"

[hooks.state."$hooks:stop:0:0"]
trusted_hash = "sha256:00"
T
original="$(jq -S . "$hooks")"; original_config="$(cat "$config")"

out="$(cx --dry-run)"; check "dry run" 0 $?; contains "dry run lists the guard" "hooks.json" "$out"
same "dry run changed hooks.json" "$original" "$(jq -S . "$hooks")"

out="$(cx --brain "$brain")"; check "install" 0 $?
contains "asks for the person's trust" "/hooks" "$out"
jq -e --arg c "$want_command" --argjson t "$HOOK_LIMIT_S" \
  --argjson at "$OURS_AT" --argjson n "$TWO_GROUPS" \
  '.hooks.PreToolUse[$at] == {hooks: [{type: "command", command: $c, timeout: $t, onFailure: "block"}]} and (.hooks.PreToolUse | length) == $n' "$hooks" >/dev/null ||
  { echo "  hooks.json is wrong:"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }
same "the person's group moved" "$(group_at <(printf '%s' "$original") 0)" "$(group_at "$hooks" 0)"
# Codex ties trust to the position: the connector's groups come first and as they were, the kit's leftovers check after them.
same "the connector's hook changed or moved" "$(jq -S .hooks.Stop <<<"$original")" \
  "$(jq -S --argjson n "$(jq '.hooks.Stop | length' <<<"$original")" '.hooks.Stop[:$n]' "$hooks")"
same "config.toml changed" "$original_config" "$(cat "$config")"
payload="$(jq -nc --arg d "$tmp" '{session_id: "s", cwd: $d, hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: "rm -rf build"}}')"
contains "the installed guard denies" '"permissionDecision":"deny"' "$(CODEX_HOME="$home" sh -c "$want_command" <<<"$payload")"

before="$(jq -S . "$hooks")"; out="$(cx --brain "$brain")"; check "rerun" 0 $?; contains "rerun no-op" "nothing to change" "$out"
same "rerun changed hooks.json" "$before" "$(jq -S . "$hooks")"

# doctor: registered but not trusted, trusted, trusted for another command, switched off, hooks off.
key="$hooks:pre_tool_use:$OURS_AT:0"
# The hash Codex compares (codex-rs/hooks discovery.rs): sha256 of the normalised hook as compact JSON with sorted keys.
hash="sha256:$(jq -jcSn --arg c "$want_command" --argjson t "$HOOK_LIMIT_S" \
  '{event_name: "pre_tool_use", hooks: [{type: "command", command: $c, timeout: $t, async: false, onFailure: "block"}]}' | shasum -a "$HASH_BITS" | cut -d' ' -f1)"
trust() {   # trust HASH [EXTRA-LINE]
  { printf '%s\n' "$original_config"; printf '\n[hooks.state."%s"]\ntrusted_hash = "%s"\n%s\n' "$key" "$1" "${2:-}"; } >"$config"
}
out="$(doctor)"; contains "not trusted yet" "not trusted" "$out"; contains "says how" "/hooks" "$out"
lacks "not trusted is not ok" "guard hook trusted" "$out"
trust "$hash"; out="$(doctor)"; check "doctor with trust" 0 $?; contains "trusted" "guard hook trusted" "$out"
trust "$OTHER_HASH"; out="$(doctor)"; contains "another command was trusted" "changed since it was trusted" "$out"
trust "$hash" 'enabled = false'; out="$(doctor)"; contains "switched off" "switched off" "$out"
trust "$hash"; printf '\n[features]\nhooks = false\n' >>"$config"; out="$(doctor)"; contains "hooks off in Codex" "features.hooks" "$out"
lacks "hooks off is not trusted" "guard hook trusted" "$out"
# codex_hooks is the older name of features.hooks. Codex applies the keys of [features] in name order, so hooks, when it is
# there, has the last word.
features() {   # features LINE...: a trusted guard, with these lines under [features]
  trust "$hash"; { printf '\n[features]\n'; printf '%s\n' "$@"; } >>"$config"
}
features 'codex_hooks = false'; out="$(doctor)"; check "doctor, hooks off by the older name" 1 $?
contains "the older name turns hooks off" "features.codex_hooks = false" "$out"; lacks "off by the older name is not trusted" "guard hook trusted" "$out"
features 'codex_hooks = false' 'hooks = true'; out="$(doctor)"; check "doctor, hooks wins over the older name" 0 $?
contains "hooks = true wins" "guard hook trusted" "$out"
features 'codex_hooks = true' 'hooks = false'; out="$(doctor)"; contains "hooks = false wins" "features.hooks = false" "$out"; lacks "hooks = false wins: not trusted" "guard hook trusted" "$out"
features 'codex_hooks = true'; out="$(doctor)"; contains "the older name on" "guard hook trusted" "$out"
trust "$hash"; { printf 'features.codex_hooks = false\n'; cat "$config"; } >"$tmp/dotted" && cp "$tmp/dotted" "$config"
out="$(doctor)"; contains "the older name as a dotted key" "features.codex_hooks = false" "$out"
ln -s "$home" "$tmp/codex-link"; trust "$hash"
out="$("$kit/bin/doctor" --profile "$tmp/codex-link" 2>&1)"; contains "trusted through a link to the home" "guard hook trusted" "$out"
cp "$hooks" "$tmp/hooks.bak"
jq --argjson at "$OURS_AT" 'del(.hooks.PreToolUse[$at])' "$tmp/hooks.bak" >"$hooks"; out="$(doctor)"; check "doctor without the guard" 1 $?; contains "not registered" "guard hook is not registered" "$out"
cp "$tmp/hooks.bak" "$hooks"

# The connector adds a group after the kit's: uninstall must not move it, or Codex forgets its trust.
jq --arg c "$lanify" --argjson t "$CONNECTOR_LIMIT_S" '.hooks.PreToolUse += [{hooks: [{type: "command", command: ($c + "pre-tool-use"), timeout: $t}]}]' "$tmp/hooks.bak" >"$hooks"
connector="$(group_at "$hooks" "$CONNECTOR_AT")"
printf '%s\n\n[hooks.state."%s:pre_tool_use:%s:0"]\ntrusted_hash = "%s"\n' "$original_config" "$hooks" "$CONNECTOR_AT" "$CONNECTOR_HASH" >"$config"; kept_config="$(cat "$config")"
out="$(cx --brain "$brain")"; check "rerun beside the connector" 0 $?
same "the connector's group moved on rerun" "$connector" "$(group_at "$hooks" "$CONNECTOR_AT")"
out="$(cx --uninstall)"; check "uninstall" 0 $?
[ "$(ours "$hooks")" = 0 ] || { echo "  the guard stays after uninstall"; fails=$((fails+1)); }
same "the connector's group moved on uninstall" "$connector" "$(group_at "$hooks" "$CONNECTOR_AT")"
same "the person's group after uninstall" "$(group_at <(printf '%s' "$original") 0)" "$(group_at "$hooks" 0)"
same "config.toml after uninstall" "$kept_config" "$(cat "$config")"
out="$(cx --brain "$brain")"; check "install again" 0 $?
[ "$(ours "$hooks")" = 1 ] || { echo "  one guard group after a reinstall, got $(ours "$hooks")"; fails=$((fails+1)); }
same "the connector's group moved on reinstall" "$connector" "$(group_at "$hooks" "$CONNECTOR_AT")"

# A home with no hooks of its own loses the file again.
fresh="$tmp/fresh"; mkdir -p "$fresh"
out="$("$kit/bin/install" --target codex --profile "$fresh" 2>&1)"; check "fresh home" 0 $?
[ "$(ours "$fresh/hooks.json")" = 1 ] || { echo "  fresh home has no guard"; fails=$((fails+1)); }
out="$("$kit/bin/install" --target codex --profile "$fresh" --uninstall 2>&1)"; check "fresh uninstall" 0 $?
[ ! -e "$fresh/hooks.json" ] || { echo "  hooks.json stays: $(cat "$fresh/hooks.json")"; fails=$((fails+1)); }

# A hooks.json that is a link into a dotfiles folder stays a link, also when uninstall leaves nothing in it.
echo '{}' >"$tmp/dot-hooks.json"; ln -s "$tmp/dot-hooks.json" "$fresh/hooks.json"
out="$("$kit/bin/install" --target codex --profile "$fresh" 2>&1)"; check "install over a linked hooks.json" 0 $?
out="$("$kit/bin/install" --target codex --profile "$fresh" --uninstall 2>&1)"; check "uninstall over a linked hooks.json" 0 $?
same "the link stays" "$tmp/dot-hooks.json" "$(readlink "$fresh/hooks.json")"; same "the file behind it" '{}' "$(jq -c . "$tmp/dot-hooks.json")"
rm "$fresh/hooks.json"
# A hooks.json of another shape: one plain line and the next step, no words of jq.
echo '{"hooks": []}' >"$fresh/hooks.json"
out="$("$kit/bin/install" --target codex --profile "$fresh" 2>&1)"; check "hooks is a list" 1 $?
contains "hooks is a list: what is wrong" "hooks.json hooks is not an object" "$out"; lacks "hooks is a list: no jq error" "jq:" "$out"
rm "$fresh/hooks.json"

# A new release keeps the command, so the person is not asked to trust it again.
repo="$tmp/repo"; remote="$tmp/remote.git"; uhome="$tmp/uhome"; mkdir -p "$repo" "$uhome"
cp -R "$kit" "$repo/kit"
git init -q --bare "$remote"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" add kit; git -C "$repo" commit -qm kit; git -C "$repo" tag v1.0.0
echo more >>"$repo/kit/docs/note.txt"; git -C "$repo" commit -qam more; git -C "$repo" tag v1.0.1
git -C "$repo" remote add origin "$remote"; git -C "$repo" push -q origin main v1.0.0 v1.0.1
export AGENT_KIT_RELEASES="$tmp/releases"
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 --target codex 2>&1)"; check "update first install" 0 $?
# The connector's group, its server and its stored trust, added between the two releases.
jq --arg c "$lanify" --argjson t "$CONNECTOR_LIMIT_S" '.hooks.PreToolUse += [{hooks: [{type: "command", command: ($c + "pre-tool-use"), timeout: $t}]}]' \
  "$uhome/hooks.json" >"$tmp/uhooks.json" && cp "$tmp/uhooks.json" "$uhome/hooks.json"
printf '[mcp_servers.lanify]\ncommand = "lanify"\n\n[hooks.state."%s:pre_tool_use:%s:0"]\ntrusted_hash = "%s"\n' \
  "$uhome/hooks.json" "$OURS_AT" "$CONNECTOR_HASH" >"$uhome/config.toml"
first="$(cat "$uhome/hooks.json" 2>/dev/null)"; first_config="$(cat "$uhome/config.toml")"
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.1 2>&1)"; check "update to the next release" 0 $?
same "hooks.json changed with the release" "$first" "$(cat "$uhome/hooks.json")"
same "config.toml changed with the release" "$first_config" "$(cat "$uhome/config.toml")"
contains "the command leads to the new release" "$AGENT_KIT_RELEASES/v1.0.1" "$(cd -P "$uhome/kit-bin/.." && pwd)"
# A hooks folder of the person's own in the home does not catch the command's path, which goes through the link.
mkdir -p "$uhome/hooks/command-guard" "$uhome/hooks/merge-word" "$uhome/hooks/push-guard"
for c in 'rm -rf build' 'pkill node' './land.sh'; do
  mkdir -p "$tmp/flow"; git init -q "$tmp/flow"; echo '{"land": "./land.sh"}' >"$tmp/flow/agent-kit.json"
  payload="$(jq -nc --arg d "$tmp/flow" --arg c "$c" '{session_id: "s", cwd: $d, hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}')"
  contains "through the link: $c" '"permissionDecision":"deny"' "$(CODEX_HOME="$uhome" sh -c "$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$uhome/hooks.json")" <<<"$payload")"
done
exit "$((fails > 0))"
