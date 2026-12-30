#!/usr/bin/env bash
# Tells whether fresh Claude Code sessions choose a skill for given requests. usage() has the contract.
set -euo pipefail

readonly EXIT_FAIL=1 EXIT_USAGE=2 ARGS_MIN=2
readonly TURN_LIMIT=6
readonly NOT_FLAG="--not" HELP_FLAG="--help"
# In a -p run, dontAsk refuses every call that would need a person's yes.
readonly PERMISSION_MODE="dontAsk"
readonly DENIED_TOOLS=(Bash Edit Write NotebookEdit "mcp__*")
readonly PROJECT_SOURCE="project"
readonly SWITCH_ON=1
readonly FIELD_BREAK=$'\037'
readonly CHOSE="chose" PASSED_OVER="passed-over" OUT_OF_TURNS="out-of-turns" BROKE="broke"
readonly WANT_START="start" WANT_SKIP="skip"

usage() {
  cat <<TEXT
usage: fires.sh <skill-name> "<request>" ... [$NOT_FLAG "<request>" ...]

Sends each request to its own new Claude Code session and reports whether the
session chose the skill. Requests after $NOT_FLAG are expected to leave it alone.
Each request is a paid session of at most $TURN_LIMIT turns.

Run it in the folder where the skill should be found: sessions load what is
installed for that folder. FIRES_ONLY_PROJECT=1 leaves out your personal skills
and plugins.

Sessions get no Bash, no file editing tools and no MCP tools, and any other call
that needs approval is refused. Your hooks and your own allow rules still apply,
so this is not a sandbox.

Exit: 0 every request behaved as expected, 1 one did not or its session failed,
2 wrong usage, or claude or jq is missing.
TEXT
}
stop() { echo "fires.sh: $1" >&2; exit "$EXIT_USAGE"; }

if [ "${1:-}" = "$HELP_FLAG" ]; then usage; exit 0; fi
if [ "$#" -lt "$ARGS_MIN" ]; then usage >&2; exit "$EXIT_USAGE"; fi
skill="$1"; shift

requests=(); wants=(); want="$WANT_START"; starts=0; skips=0
for arg in "$@"; do
  case "$arg" in
    "$NOT_FLAG") want="$WANT_SKIP"; continue ;;
    -*) stop "unknown option: $arg" ;;   # a mistyped --not must not become a paid request
    *[![:space:]]*) ;;
    *) stop "a request is empty" ;;
  esac
  requests+=("$arg"); wants+=("$want")
  if [ "$want" = "$WANT_START" ]; then starts=$((starts + 1)); else skips=$((skips + 1)); fi
done
case "$skill" in ""|-*) stop "the first argument is the skill's name, not '$skill'" ;; esac
if [ "${#requests[@]}" -eq 0 ]; then usage >&2; exit "$EXIT_USAGE"; fi
for tool in claude jq; do
  command -v "$tool" >/dev/null 2>&1 || stop "$tool is not installed or not on PATH"
done

options=(--output-format stream-json --verbose --max-turns "$TURN_LIMIT" --no-session-persistence
         --permission-mode "$PERMISSION_MODE" --strict-mcp-config)
if [ "${FIRES_ONLY_PROJECT:-}" = "$SWITCH_ON" ]; then options+=(--setting-sources "$PROJECT_SOURCE"); fi
options+=(--disallowedTools "${DENIED_TOOLS[@]}")

# Reads one session's event stream. Prints: outcome, skills chosen, whether the session listed the skill, error text.
# A choice that was made stands even if the session broke later. A failed sign-in or a rate limit arrives as subtype
# "success" with is_error true, so the subtype alone proves nothing.
# shellcheck disable=SC2016
readonly READ_SESSION='
  [inputs | fromjson? | objects] as $events
  | [$events[] | select(.type == "assistant") | .message.content[]? | objects
     | select(.type == "tool_use" and .name == "Skill") | .input.skill // empty] as $chosen
  | ([$events[] | select(.type == "result")] | last) as $result
  | ([$events[] | select(.type == "system" and .subtype == "init") | .skills // empty] | last) as $listed
  | (if any($chosen[]; . == $skill) then $chose
     elif $result == null then $broke
     elif $result.subtype == "error_max_turns" then $out_of_turns
     elif $result.subtype != "success" or $result.is_error == true or $status != "0" then $broke
     else $passed_over end) as $outcome
  | [ $outcome,
      (reduce $chosen[] as $s ([]; if index([$s]) then . else . + [$s] end) | join(", ")),
      ($listed == null or any($listed[]; . == $skill) | tostring),
      ($result.result // ($result.errors // [] | join("; ")) // "" | tostring | gsub("[[:space:]]+"; " "))
    ] | join($field_break)'

complaints="$(mktemp)"
trap 'rm -f "$complaints"' EXIT

started=0; skipped=0; broken=0; unlisted=0
i=0
for request in "${requests[@]}"; do
  want="${wants[$i]}"; i=$((i + 1))
  status=0
  events="$(claude -p "$request" "${options[@]}" </dev/null 2>"$complaints")" || status=$?
  report="$(jq -nrR --arg skill "$skill" --arg status "$status" --arg field_break "$FIELD_BREAK" \
    --arg chose "$CHOSE" --arg passed_over "$PASSED_OVER" --arg out_of_turns "$OUT_OF_TURNS" --arg broke "$BROKE" \
    "$READ_SESSION" <<<"$events")"
  IFS="$FIELD_BREAK" read -r outcome chosen listed reason <<<"$report"
  [ "$listed" = true ] || unlisted=$((unlisted + 1))

  verdict="WRONG"; seen="not chosen"; note=""
  case "$outcome" in
    "$CHOSE")
      seen="chosen"
      if [ "$want" = "$WANT_START" ]; then verdict="right"; started=$((started + 1)); fi ;;
    "$PASSED_OVER"|"$OUT_OF_TURNS")
      if [ "$want" = "$WANT_SKIP" ]; then verdict="right"; skipped=$((skipped + 1)); fi
      if [ "$outcome" = "$OUT_OF_TURNS" ]; then note=" | used all $TURN_LIMIT turns, so it may have stopped too early"; fi ;;
    *)
      verdict="ERROR"; seen="session failed"; broken=$((broken + 1))
      [ -n "$reason" ] || reason="$(tr -s '[:space:]' ' ' <"$complaints")"
      note=" | ${reason:-no result and no message, exit $status}" ;;
  esac
  printf '%s | %s | %s | skills chosen: %s%s\n' "$verdict" "$seen" "${request//$'\n'/ }" "${chosen:-none}" "$note"
done

echo "Should start $skill: $started of $starts did"
if [ "$skips" -gt 0 ]; then echo "Should leave $skill alone: $skipped of $skips did"; fi
if [ "$broken" -gt 0 ]; then echo "Sessions that failed and prove nothing: $broken"; fi
if [ "$unlisted" -gt 0 ]; then
  echo "fires.sh: $unlisted sessions did not list $skill. Check that it is installed for $PWD and that its frontmatter parses. A skill with user-invocable: false is never listed." >&2
fi
if [ "$((started + skipped))" -eq "${#requests[@]}" ]; then echo PASS; else echo FAIL; exit "$EXIT_FAIL"; fi
