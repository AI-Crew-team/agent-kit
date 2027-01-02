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
# A wait as a host names it: plain seconds (`30`), or a duration as glab prints one (`3s`, `1m30s`, `1h0m0s`, `1.5s`).
readonly RL_NAMED_WAIT_RE='[Rr]etry[ -][Aa]fter:? *([0-9][0-9.hms]*)'
readonly RL_NAMED_WAIT_GROUP=1
readonly RL_PART_RE='^([0-9]+)(\.[0-9]*)?(ms|h|m|s)?(.*)$'
readonly RL_PART_NUMBER=1 RL_PART_FRACTION=2 RL_PART_UNIT=3 RL_PART_REST=4
readonly RL_SECONDS_PER_MINUTE=60 RL_SECONDS_PER_HOUR=3600
readonly RL_DECIMAL=10   # `08` is eight, not a broken octal number

# rl_seconds DURATION: prints it as whole seconds, a part of a second rounded up.
rl_seconds() {
  local rest="$1" total=0 number part=0
  while [[ "$rest" =~ $RL_PART_RE ]]; do
    number=$(($RL_DECIMAL#${BASH_REMATCH[$RL_PART_NUMBER]}))
    [ -z "${BASH_REMATCH[$RL_PART_FRACTION]#.}" ] || part=1
    case "${BASH_REMATCH[$RL_PART_UNIT]}" in
      h) total=$((total + number * RL_SECONDS_PER_HOUR)) ;;
      m) total=$((total + number * RL_SECONDS_PER_MINUTE)) ;;
      ms) [ "$number" -eq 0 ] || part=1 ;;
      *) total=$((total + number)) ;;
    esac
    rest="${BASH_REMATCH[$RL_PART_REST]}"
  done
  echo $((total + part))
}

rl_read() {
  local out err rc tries=1 waited=0 wait said
  err="$(mktemp)" || { "$@"; return; }
  while :; do
    rc=0; out="$("$@" 2>"$err")" || rc=$?
    [ "$rc" -ne 0 ] || break
    said="$(cat "$err")$out"
    [[ "$said" =~ $RL_LIMITED_RE ]] || break
    wait="$RL_UNNAMED_WAIT_SECONDS"
    [[ ! "$said" =~ $RL_NAMED_WAIT_RE ]] || wait="$(rl_seconds "${BASH_REMATCH[$RL_NAMED_WAIT_GROUP]}")"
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
