#!/usr/bin/env bash
# kit/templates/project/mcp-playwright*.json: each template's command, run by the real package manager it names, hands the
# server exactly the flags that follow `playwright-mcp`. npx without `--` takes the server's flags as its own npm config,
# and the server dies with "too many arguments" (Claude Code shows CONNECTION_CLOSED). The scaffold tests use a fake package
# manager and only compare .mcp.json to the template, so they cannot see this. The server here is a stub in node_modules/.bin.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" npm_config_cache="$tmp/npm-cache" npm_config_update_notifier=false; mkdir -p "$HOME"
tpl="$src/kit/templates/project"
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

for f in "$tpl"/mcp-playwright*.json; do
  n="$(basename "$f")"
  cmd="$(jq -r .mcpServers.playwright.command "$f")"
  command -v "$cmd" >/dev/null 2>&1 || { echo "  $n: needs $cmd on PATH"; fails=$((fails+1)); continue; }
  p="$tmp/${n%.json}"; mkdir -p "$p/node_modules/.bin"
  printf '{"name":"t","version":"1.0.0","private":true}\n' >"$p/package.json"
  printf '#!/bin/sh\nfor a in "$@"; do printf "%%s\\n" "$a"; done >"%s/got"\n' "$p" >"$p/node_modules/.bin/playwright-mcp"
  chmod +x "$p/node_modules/.bin/playwright-mcp"
  args=(); while IFS= read -r a; do args+=("$a"); done < <(jq -r '.mcpServers.playwright.args[]' "$f")
  want="$(jq -r '.mcpServers.playwright.args | .[(index("playwright-mcp") + 1):][]' "$f")"
  out="$(cd "$p" && "$cmd" "${args[@]}" 2>&1 </dev/null)"; rc=$?
  check "$n: $cmd starts the server ($out)" 0 "$rc"
  is "$n: the server gets exactly the template's flags" "$want" "$(cat "$p/got" 2>/dev/null)"
  lacks "$n: $cmd reads no server flag as its own" "Unknown cli config" "$out"
done
# scaffold.sh's browser download, one line per package manager. tests/scaffold/scaffold.test.sh runs it against fake package
# managers, so it runs here with the real ones against the same stub: the server must get `install-browser chromium`.
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
lines="$(grep -E '^[[:space:]]*(pnpm|npx|npm)[[:space:]].*playwright-mcp install-browser' "$sc" | sed -E 's/^[[:space:]]+//; s/[[:space:]]*\|\|.*$//')"
is "scaffold.sh: one browser-download line for pnpm and one for npm" "npx pnpm" "$(cut -d' ' -f1 <<<"$lines" | sort | tr '\n' ' ' | sed 's/ $//')"
while IFS= read -r l; do
  [ -n "$l" ] || continue
  p="$tmp/scaffold-$(cut -d' ' -f1 <<<"$l")"; mkdir -p "$p/node_modules/.bin"
  printf '{"name":"t","version":"1.0.0","private":true}\n' >"$p/package.json"
  printf '#!/bin/sh\nfor a in "$@"; do printf "%%s\\n" "$a"; done >"%s/got"\n' "$p" >"$p/node_modules/.bin/playwright-mcp"
  chmod +x "$p/node_modules/.bin/playwright-mcp"
  read -r -a words <<<"$l"
  out="$(cd "$p" && "${words[@]}" 2>&1 </dev/null)"; rc=$?
  check "scaffold.sh '$l' runs ($out)" 0 "$rc"
  is "scaffold.sh '$l': the server gets its arguments" "$(printf 'install-browser\nchromium')" "$(cat "$p/got" 2>/dev/null)"
done <<<"$lines"

[ "$fails" -eq 0 ] || exit 1
exit 0
