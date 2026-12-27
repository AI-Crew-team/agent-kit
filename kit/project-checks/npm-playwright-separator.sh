#!/usr/bin/env bash
# changelog: The npm Playwright template, `templates/project/mcp-playwright.npm.json`, now has `--` after `--no`.
# A project's .mcp.json that starts the Playwright server with `npx --no playwright-mcp ...` loses the server's
# flags to npx, and Claude Code shows CONNECTION_CLOSED. The fix is a "--" right after "--no".
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly MCP_JSON=.mcp.json
readonly ARGS_SEPARATOR=--
f="$1/$MCP_JSON"
[ -f "$f" ] || exit "$EXIT_NOT_APPLICABLE"
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
names="$(jq -r '
  (.mcpServers // {}) | to_entries[]
  | select(.value.command == "npx" and ((.value.args // []) | index("playwright-mcp")) and ((.value.args // [])[0] == "--no"))
  | "\(.key)\t\(.value.args[1] // "")"' "$f" 2>/dev/null)" || exit "$EXIT_CANNOT_CHECK"
[ -n "$names" ] || exit "$EXIT_NOT_APPLICABLE"
bad="$(awk -F'\t' -v sep="$ARGS_SEPARATOR" '$2 != sep {print $1}' <<<"$names")"
[ -z "$bad" ] && exit 0
name="$(head -n 1 <<<"$bad")"
echo "the $name server in .mcp.json passes its flags to npx, so it exits on start (CONNECTION_CLOSED)"
echo "In .mcp.json, under \"$name\", add \"--\" to args right after \"--no\". Then reconnect $name in /mcp."
exit 1
