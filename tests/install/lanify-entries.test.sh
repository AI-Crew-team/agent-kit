#!/usr/bin/env bash
# The Lanify connector writes its own hooks and server entry into the same files as the kit. A kit install, a second one, an update and an
# uninstall leave them as they were, in every tool, whichever program came first. Codex ties its trust in a hook to the hook's place in the
# file, so the place stays too. Fake kit, releases and homes under mktemp; no tool and no connector runs.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user" AGENT_KIT_RELEASES="$tmp/releases"; mkdir -p "$HOME"
unset CODEX_HOME GROK_HOME CLAUDE_CONFIG_DIR BRAIN_DIR
readonly HOOK="PATH=\"\$PATH:/x\" exec '$HOME/.local/bin/lanify' hook "
fail() { echo "  $1"; fails=$((fails+1)); }

repo="$tmp/repo"; brain="$tmp/brain"; mkdir -p "$repo"
fake_kit "$repo/kit" "$brain"
git init -q --bare "$tmp/remote.git"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" remote add origin "$tmp/remote.git"
git -C "$repo" add -A; git -C "$repo" commit -qm one; git -C "$repo" tag v1.0.0
echo 'One more rule.' >>"$repo/kit/rules/AGENTS.global.md"; git -C "$repo" commit -qam two; git -C "$repo" tag v2.0.0
git -C "$repo" push -q origin main v1.0.0 v2.0.0

merge() { mkdir -p "$(dirname "$1")"; [ -f "$1" ] || echo '{}' >"$1"; jq --arg h "$HOOK" "$2" "$1" >"$tmp/m" && cat "$tmp/m" >"$1"; }   # merge FILE FILTER
add_text() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >>"$1"; }
readonly GROUPS_JQ='reduce ("PreToolUse", "Stop") as $e (.; .hooks[$e] += [{hooks: [{type: "command", command: ($h + $e), timeout: 5}]}])'
readonly SERVER_JQ='.mcpServers.lanify = {command: "lanify", args: ["mcp"]}'
readonly SERVER_TOML=$'[mcp_servers.lanify]\ncommand = "lanify"   # theirs\nargs = ["mcp"]'

connect() {   # connect TARGET: what `lanify setup` leaves in $home
  local place
  case "$1" in
    claude) merge "$home/settings.json" "$GROUPS_JQ"; merge "$home/.claude.json" "$SERVER_JQ" ;;
    codex)
      merge "$home/hooks.json" "$GROUPS_JQ"; place="$(places "$home/hooks.json" | head -n 1)"
      trust="[hooks.state.\"$home/hooks.json:pre_tool_use:${place##* }:0\"]"$'\ntrusted_hash = "sha256:abc"'
      add_text "$home/config.toml" "$SERVER_TOML"; add_text "$home/config.toml" "$trust" ;;
    grok) merge "$home/hooks/lanify.json" "$GROUPS_JQ"; add_text "$home/config.toml" "$SERVER_TOML" ;;
    antigravity)
      merge "$home/config/hooks.json" '.lanify = {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: ($h + "PreToolUse")}]}]}'
      merge "$home/config/mcp_config.json" "$SERVER_JQ" ;;
  esac
}
readonly CONNECTOR_CALL="/lanify' hook "   # the connector's command; the kit's lanify-reminder hook is no entry of it
places() { jq -r --arg c "$CONNECTOR_CALL" '.hooks | to_entries[] | .key as $e | .value | to_entries[] | select(.value.hooks | any(.command // "" | contains($c))) | "\($e) \(.key)"' "$1"; }
theirs() {   # theirs TARGET: every entry of the connector as it stands now
  case "$1" in
    claude) jq -cS --arg c "$CONNECTOR_CALL" '[.hooks | to_entries[] | .key as $e | .value[] | select(.hooks | any(.command | contains($c))) | [$e, .]]' "$home/settings.json"; cat "$home/.claude.json" ;;
    codex) places "$home/hooks.json"; jq -cS --arg c "$CONNECTOR_CALL" '[.hooks[][] | select(.hooks | any(.command | contains($c)))]' "$home/hooks.json"; toml ;;
    grok) cat "$home/hooks/lanify.json"; toml ;;
    antigravity) jq -cS '.lanify' "$home/config/hooks.json"; cat "$home/config/mcp_config.json" ;;
  esac
}
toml() {   # the connector's own text of config.toml, line for line
  local text; text="$(cat "$home/config.toml")"
  case "$text" in *"$SERVER_TOML"*) echo "$SERVER_TOML" ;; *) echo "server entry changed: $text" ;; esac
  [ "$target" != codex ] || case "$text" in *"$trust"*) echo "$trust" ;; *) echo "trust changed: $text" ;; esac
}
step() {   # step LABEL COMMAND...: it succeeds, and the connector's entries are what they were
  local label="$target, $order, $1" out rc now; shift
  out="$("$@" 2>&1)"; rc=$?; check "$label" 0 "$rc"; [ "$rc" -eq 0 ] || sed 's/^/    /' <<<"$out"
  now="$(theirs "$target")"
  [ "$now" = "$want" ] || { fail "$label: the connector's entries changed"; diff <(echo "$want") <(echo "$now") | sed 's/^/    /'; }
}
# shellcheck disable=SC2120  # step calls it with "--uninstall"
inst() { "$repo/kit/bin/install" --target "$target" --profile "$home" --no-brain "$@"; }

for target in claude codex grok antigravity; do
  for order in connector-first kit-first; do
    home="$tmp/$target-$order"; mkdir -p "$home"; trust=""
    if [ "$order" = kit-first ]; then out="$(inst 2>&1)" || fail "$target: the first install failed: $out"; fi
    connect "$target"; want="$(theirs "$target")"
    case "$want" in *lanify*) ;; *) fail "$target: the fixture holds no entry of the connector" ;; esac
    step install inst
    step "a second install" inst
    step "update to v1.0.0" "$repo/kit/bin/update" --target "$target" --profile "$home" --tag v1.0.0
    step "update to v2.0.0" "$repo/kit/bin/update" --profile "$home" --tag v2.0.0
    step rollback "$repo/kit/bin/update" --profile "$home" --rollback
    step uninstall inst --uninstall
  done
done
exit "$fails"
