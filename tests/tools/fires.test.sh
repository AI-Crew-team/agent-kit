#!/usr/bin/env bash
# write-great-skill's fires.sh with a fake `claude` first on PATH: no session starts and nothing is spent.
# The fake picks its answer by the request's first word and records its arguments and its folder.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SYSTEM_BASH=/bin/bash   # on macOS this is bash 3.2, the oldest shell the script supports
readonly EVERY_REQUEST_FAILED="Sessions that failed and prove nothing: 1"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fires="$src/kit/skills/write-great-skill/scripts/fires.sh"
[ -x "$fires" ] || { echo "  fires.sh is not executable"; fails=$((fails+1)); }
mkdir -p "$tmp/bin" "$tmp/work"
export FAKE_CALLS="$tmp/calls"
cat >"$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
{ printf '<%s>' "$@"; printf ' in %s\n' "$PWD"; } >>"$FAKE_CALLS"
listed='["label-parcels","other"]'
choose() { printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"%s"}}]}}\n' "$1"; }
finish() { printf '{"type":"result","subtype":"success","is_error":false,"result":"SESSION TEXT"}\n'; }
turns_out() { printf '{"type":"result","subtype":"error_max_turns","is_error":true,"errors":["Reached maximum number of turns"]}\n'; }
[ "$2" != "${2#unlisted}" ] && listed='["other"]'
printf '{"type":"system","subtype":"init","skills":%s}\n' "$listed"
printf '{"type":"assistant","message":{"content":[{"type":"text","text":"SESSION TEXT label-parcels"}]}}\n'
case "${2%% *}" in
  pick) choose label-parcels; finish ;;
  lookalike) choose labelXparcels; finish ;;
  prefixed) choose shop:label-parcels; finish ;;
  two) choose other; choose label-parcels; choose other; finish ;;
  pickturns) choose label-parcels; turns_out; exit 1 ;;
  turns) turns_out; exit 1 ;;
  signin) printf '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}\n'; exit 1 ;;
  crash) echo "error: unknown option" >&2; exit 1 ;;
  silent) exit 0 ;;
  exits) finish; exit 1 ;;
  noise) echo "not json"; choose label-parcels; finish ;;
  *) finish ;;
esac
FAKE
chmod +x "$tmp/bin/claude"
export PATH="$tmp/bin:$PATH"
unset FIRES_ONLY_PROJECT
cd "$tmp/work" || exit 1

run() { : >"$FAKE_CALLS"; out="$("$SYSTEM_BASH" "$fires" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
last() { [ "$(tail -1 <<<"$out")" = "$2" ] || { echo "  $1: last line is not $2"; fails=$((fails+1)); }; }
calls() { local n; n="$(grep -c . "$FAKE_CALLS")"; [ "$n" = "$2" ] || { echo "  $1: $n sessions, expected $2"; fails=$((fails+1)); }; }

# --- the plain cases ---
run label-parcels "pick one" "two of them" --not "leave it"
check "all as expected" 0 "$rc"; last "all as expected" PASS
contains "a hit" "right | chosen | pick one | skills chosen: label-parcels" "$out"
contains "each chosen skill once" "skills chosen: other, label-parcels" "$out"
contains "a request left alone" "right | not chosen | leave it | skills chosen: none" "$out"
contains "first count" "Should start label-parcels: 2 of 2 did" "$out"
contains "second count" "Should leave label-parcels alone: 1 of 1 did" "$out"
lacks "session text stays hidden" "SESSION TEXT" "$out$err"
contains "runs in the caller's folder" "work" "$(cat "$FAKE_CALLS")"

run label-parcels "miss it"
check "a miss" 1 "$rc"; last "a miss" FAIL
contains "a miss is wrong" "WRONG | not chosen" "$out"
lacks "no second count without --not" "leave label-parcels alone" "$out"
run label-parcels "pick one" --not "pick again"
check "a misfire" 1 "$rc"; last "a misfire" FAIL
contains "a misfire is wrong" "WRONG | chosen | pick again" "$out"
run label-parcels "noise first"; check "a line that is not JSON is skipped" 0 "$rc"
run label-parcels $'pick\none'; contains "a request stays on one line" "| pick one |" "$out"

# --- a failed session proves nothing, in either group ---
for kind in signin crash silent exits; do
  run label-parcels "pick one" --not "$kind now"
  check "$kind after --not" 1 "$rc"; last "$kind after --not" FAIL
  contains "$kind is an error" "ERROR | session failed" "$out"
  contains "$kind is counted" "$EVERY_REQUEST_FAILED" "$out"
done
run label-parcels "signin now"; contains "the reason from the result" "Not logged in" "$out"
run label-parcels "crash now"; contains "the reason from stderr" "unknown option" "$out"

# --- running out of turns ---
run label-parcels "turns gone"
check "out of turns is no hit" 1 "$rc"
contains "out of turns is marked" "WRONG | not chosen | turns gone | skills chosen: none | used all" "$out"
run label-parcels "pick one" --not "turns gone"
check "out of turns after --not" 0 "$rc"; contains "marked after --not too" "used all" "$out"
run label-parcels "pickturns now"; check "a choice made before the limit counts" 0 "$rc"

# --- the name is plain text and matched whole ---
run label.parcels "pick one"; check "a dot is not a wildcard" 1 "$rc"
run 'label*' "pick one"; check "a star is not a wildcard" 1 "$rc"
run label-parcels "lookalike"; check "a similar name" 1 "$rc"
run label-parcels "prefixed"; check "a plugin's copy" 1 "$rc"; contains "the copy is shown" "shop:label-parcels" "$out"
run label-parcels --not "unlisted here"; contains "a skill the session did not list" "did not list label-parcels" "$err"

# --- usage ---
for args in "" "label-parcels" "label-parcels --not"; do
  # shellcheck disable=SC2086
  run $args
  check "usage for '$args'" "$EXIT_USAGE" "$rc"; contains "usage text for '$args'" "usage: fires.sh" "$err"; calls "usage for '$args'" 0
done
run label-parcels "pick one" --nto "leave it"
check "a mistyped option" "$EXIT_USAGE" "$rc"; calls "a mistyped option" 0
run label-parcels "pick one" " "; check "an empty request" "$EXIT_USAGE" "$rc"; calls "an empty request" 0
run --not label-parcels "pick one"; check "no skill name" "$EXIT_USAGE" "$rc"
run --help; check "help" 0 "$rc"; contains "help text" "not a sandbox" "$out"
run label-parcels --not "leave it"; check "only requests to refuse" 0 "$rc"; contains "says no start was tried" "0 of 0" "$out"

# --- what claude is started with ---
run label-parcels "pick one"
given="$(cat "$FAKE_CALLS")"
contains "turn limit" "<--max-turns><6>" "$given"
contains "denied tools" "<--disallowedTools><Bash><Edit><Write><NotebookEdit><mcp__*>" "$given"
lacks "personal skills stay in by default" "setting-sources" "$given"
FIRES_ONLY_PROJECT=1 run label-parcels "pick one"
contains "project skills only" "<--setting-sources><project>" "$(cat "$FAKE_CALLS")"

# --- missing tools ---
nojq_bin "$tmp/nojq"
out="$(PATH="$tmp/nojq" "$SYSTEM_BASH" "$fires" label-parcels "pick one" 2>&1)"; check "no claude" "$EXIT_USAGE" $?
contains "no claude" "claude is not installed" "$out"
cp "$tmp/bin/claude" "$tmp/nojq/claude"
out="$(PATH="$tmp/nojq" "$SYSTEM_BASH" "$fires" label-parcels "pick one" 2>&1)"; check "no jq" "$EXIT_USAGE" $?
contains "no jq" "jq is not installed" "$out"
if [ "$fails" -eq 0 ]; then exit 0; else exit 1; fi
