# shellcheck shell=bash
# shellcheck disable=SC2034 # the scripts that source this file use these names
# Sourced by loop, tracker-moment, item-size, gates/next-step, parent-command and project-checks/tracker-mcp.sh, never run: what the tracker scripts read from a handoff and from agent-kit.json.
readonly LIB_SLICES_KEY="Slices:"
readonly LIB_SLICES_NONE=none
readonly LIB_AGENT_PREFIX=agent:
readonly LIB_SIZE_LABEL=Size: LIB_SIZE_KEY=.tracker.size
readonly LIB_SIZE_PATTERN='^(XS|S|M|L|XL)$'
readonly LIB_ITEM_PLACEHOLDER='<N>' LIB_TRACKER_TIMEOUT_S=10
readonly LIB_WRITES_AUTO=auto
readonly LIB_MCP_NONE=none   # tracker.mcp_server: the agent: lines need no MCP server
readonly LIB_EXIT_FORK_FAILED=125 LIB_EXIT_EXEC_FAILED=127 LIB_EXIT_TIMED_OUT=124 LIB_WAIT_STATUS_SHIFT=8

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

# with_timeout SECONDS CMD...: run CMD in its own process group; kill the whole group after SECONDS (exit 124).
with_timeout() {
  perl -e 'my ($fork_failed, $exec_failed, $timed_out, $status_shift) = (shift, shift, shift, shift);
    my $t = shift; my $p = fork // exit $fork_failed;
    if (!$p) { setpgrp(0, 0); exec @ARGV or exit $exec_failed }
    local $SIG{ALRM} = sub { kill "KILL", -$p; waitpid $p, 0; exit $timed_out };
    alarm $t; waitpid $p, 0; exit($? >> $status_shift)' "$LIB_EXIT_FORK_FAILED" "$LIB_EXIT_EXEC_FAILED" "$LIB_EXIT_TIMED_OUT" "$LIB_WAIT_STATUS_SHIFT" "$@"
}

is_size() { [[ $1 =~ $LIB_SIZE_PATTERN ]]; }

# size_word FILE LABEL: the first word after LABEL on its first line in FILE.
size_word() {
  awk -v label="$2" 'index($0, label) == 1 { $0 = substr($0, length(label) + 1); print $1; exit }' "$1" | tr -d '[:space:]'
}

# size_command ID: the tracker.size of the project (lib.sh) for that item, or nothing.
size_command() {
  local cmd
  cmd="$(project_key "$LIB_SIZE_KEY")"
  printf '%s' "${cmd//"$LIB_ITEM_PLACEHOLDER"/$1}"
}

# tracker_size CMD: what CMD prints, run from the checkout's top, spaces dropped; nothing when it fails or times out.
tracker_size() {
  local out
  out="$(cd "$(git rev-parse --show-toplevel)" && with_timeout "$LIB_TRACKER_TIMEOUT_S" sh -c "$1" 2>/dev/null </dev/null)" || return 0
  printf '%s' "$out" | tr -d '[:space:]'
}
