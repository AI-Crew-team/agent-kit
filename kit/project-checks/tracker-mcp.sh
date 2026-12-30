#!/usr/bin/env bash
# changelog: By hand: name the tracker's MCP server for `loop`
# With the project's autoloop on and a tracker that /build reaches through `agent:` lines, kit-bin/stages/loop starts only when
# tracker.mcp_server names the MCP server, or says "none" for lines that need no server.
# A project with no adapter, with the `autoloop` key off or missing, or with no such line does not apply. Whether the server is configured
# is the loop's question: it may be in a profile this check does not see.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly PRIVATE_ADAPTER=private/agent-kit.json
kit="$(cd -P "$(dirname "$0")/.." && pwd)" || exit "$EXIT_CANNOT_CHECK"
# shellcheck source=/dev/null
source "$kit/bin/stages/tracker-lib.sh"
if [ -f "$1/$ADAPTER" ]; then f="$1/$ADAPTER"
elif [ -f "$1/$PRIVATE_ADAPTER" ]; then f="$1/$PRIVATE_ADAPTER"
else exit "$EXIT_NOT_APPLICABLE"
fi
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
jq -e -s 'length == 1 and (.[0] | type == "object")' "$f" >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
jq -e '.autoloop | . == true or (type == "string" and ascii_downcase == "on")' "$f" >/dev/null 2>&1 || exit "$EXIT_NOT_APPLICABLE"
keys="$(autoloop_agent_keys "$f" | tr '\n' ' ' | sed 's/ $//; s/ /, /g')"
[ -n "$keys" ] || exit "$EXIT_NOT_APPLICABLE"
jq -e '.tracker.mcp_server | type == "string" and . != ""' "$f" >/dev/null 2>&1 && exit 0
echo "${f#"$1"/} has the autoloop on and agent: lines for the tracker ($keys), but no tracker.mcp_server, so the autoloop refuses to start"
echo "Set tracker.mcp_server to the name of the tracker's MCP server, as the project's .mcp.json or the profile's .claude.json lists it."
echo "Set it to \"$LIB_MCP_NONE\" when these lines need no MCP server, for example because they call a command line tool."
exit 1
