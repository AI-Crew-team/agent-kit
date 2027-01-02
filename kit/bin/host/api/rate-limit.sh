# shellcheck shell=bash
# rate-limit: waits out a code host's rate limit, for the drivers' calls that only read. Sourced, never run. bash 3.2.
#   rl_read COMMAND [ARGS...]  runs COMMAND and hands on its stdout, stderr and exit code. When it fails and its stderr (or
#                             its stdout, for a caller that joins the two) says the host limits the rate, waits and runs
#                             it again: for the time the host names (`retry after 3s`), else RL_UNNAMED_WAIT_SECONDS.
#                             At most RL_MAX_TRIES runs and RL_MAX_WAIT_SECONDS of waiting; past either, the failure
#                             stands, so a caller never reads "no answer" as an answer.
#                             COMMAND must only read: a write that ran twice could merge or comment twice.
# GitHub's primary limit ("API rate limit exceeded") resets up to an hour later and is not waited for.
readonly RL_MAX_TRIES=4
readonly RL_MAX_WAIT_SECONDS=120
# GitHub asks for at least a minute after a secondary limit; GitLab counts most of its limits by the minute.
readonly RL_UNNAMED_WAIT_SECONDS=60
readonly RL_LIMITED_RE='rate limited|secondary rate limit|HTTP 429|429 Too Many Requests'
readonly RL_NAMED_WAIT_RE='[Rr]etry[ -][Aa]fter:? *([0-9]+)'
readonly RL_NAMED_WAIT_GROUP=1

rl_read() {
  local out err rc tries=1 waited=0 wait said
  err="$(mktemp)" || { "$@"; return; }
  while :; do
    rc=0; out="$("$@" 2>"$err")" || rc=$?
    [ "$rc" -ne 0 ] || break
    said="$(cat "$err")$out"
    [[ "$said" =~ $RL_LIMITED_RE ]] || break
    wait="$RL_UNNAMED_WAIT_SECONDS"
    [[ ! "$said" =~ $RL_NAMED_WAIT_RE ]] || wait="${BASH_REMATCH[$RL_NAMED_WAIT_GROUP]}"
    # a host that says 0 seconds still gets a pause
    [ "$wait" -gt 0 ] || wait=1
    [ "$tries" -lt "$RL_MAX_TRIES" ] && [ $((waited + wait)) -le "$RL_MAX_WAIT_SECONDS" ] || break
    sleep "$wait"
    tries=$((tries + 1)); waited=$((waited + wait))
  done
  [ -z "$out" ] || printf '%s\n' "$out"
  cat "$err" >&2; rm -f "$err"
  return "$rc"
}
