# shellcheck shell=bash
# shellcheck disable=SC2034 # the scripts that source this file use these names
# Sourced by loop, tracker-moment and project-checks/tracker-mcp.sh, never run: what the tracker scripts read from a handoff and from agent-kit.json.
readonly LIB_SLICES_KEY="Slices:"
readonly LIB_SLICES_NONE=none
readonly LIB_AGENT_PREFIX=agent:
readonly LIB_WRITES_AUTO=auto
readonly LIB_MCP_NONE=none   # tracker.mcp_server: the agent: lines need no MCP server

# handoff_slices FILE: the ids of the `Slices:` line of a playtest-handoff.md or playtest.md, separated by spaces (leading # dropped).
# Nothing for no line, an empty line and `none`.
handoff_slices() {
  awk -v k="$LIB_SLICES_KEY" -v none="$LIB_SLICES_NONE" 'index($0, k) == 1 { v = substr($0, length(k) + 1); gsub(/[#,\t\r]/, " ", v)
    c = split(v, a, " "); if (c > 0 && tolower(a[1]) != none) print v; exit }' "$1"
}

# autoloop_agent_keys FILE: the tracker keys of that agent-kit.json whose `agent:` line a /build session of the autoloop has to carry out,
# one per line. The reads always run; a moment runs by itself only with writes `auto` (in `ask` it is shown, in `never` the owner does it).
autoloop_agent_keys() {
  jq -r --arg p "$LIB_AGENT_PREFIX" --arg auto "$LIB_WRITES_AUTO" '.tracker | objects
    | [{key: "show", value: .show}, {key: "size", value: .size}]
      + (if .writes == $auto then (.moments | objects | to_entries | map(select(.key | IN("build-started", "build-finished", "sent-back")) | .key |= "moments." + .)) // [] else [] end)
    | .[] | select(.value | type == "string" and startswith($p)) | .key' "$1" 2>/dev/null
}
