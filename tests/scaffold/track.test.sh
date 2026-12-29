#!/usr/bin/env bash
# The saved track of /scaffold (scripts/track.sh) and the text of its two question sets (SKILL.md,
# references/tracks.md). The script is run only against a mktemp profile folder; no network, nothing outside it is written.
source "$(dirname "$0")/../lib/lib.sh"

readonly EXIT_OK=0 EXIT_USAGE=2 EXIT_NONE=3
readonly TRACK_TECH="technical" TRACK_NON="non-technical"
readonly TRACK_FILE="scaffold-track" GROUP_FILE="scaffold-group"
readonly ASK_LINE="Do you write code yourself?"
readonly SWITCH_TAIL='Say "switch" to change it for this run, or "switch for good" to save the change.'
readonly GROUP_VALUE="Acme Team" GROUP_VALUE_2="Other Account" BAD_TRACK="expert"
readonly MIN_QUESTIONS=7
readonly H_NON="## Non-technical track" H_TECH="## Technical track"
readonly TOPIC_KEYWORDS=(does who device "sign in" pay data language)
readonly BANNED_WORDS=(Vue React Angular Svelte SvelteKit Flutter Swift Kotlin Go Rust Python TypeScript JavaScript Node Postgres MongoDB Docker GraphQL REST API SQL framework library database)

sk="$src/kit/skills/scaffold"
track="$sk/scripts/track.sh"
skill="$sk/SKILL.md"
tracks="$sk/references/tracks.md"
bad() { echo "  $1"; fails=$((fails+1)); }

prof="$(mktemp -d)"
other="$(mktemp -d)"
trap 'rm -rf "$prof" "$other"' EXIT
unset CLAUDE_CONFIG_DIR
export AGENT_KIT_PROFILE_DIR="$prof"

out="" err="" rc=0
# run ARGS...: runs track.sh against $prof; sets out, err, rc.
run() {
  local errf="$other/.err"
  out="$(bash "$track" "$@" 2>"$errf")"; rc=$?
  err="$(cat "$errf" 2>/dev/null)"; rm -f "$errf"
}
reset() { rm -rf "$prof"; mkdir -p "$prof"; }
lines_in() { [ -f "$1" ] && wc -l <"$1" | tr -d ' '; }
want_file() {   # want_file label file expected-content
  local got; got="$(cat "$2" 2>/dev/null; echo x)"
  [ "$got" = "$3"$'\n'x ] || bad "$1: $2 holds '${got%x}', wanted '$3' and a newline"
}

[ -f "$track" ] || bad "kit/skills/scaffold/scripts/track.sh does not exist"
[ -x "$track" ] || bad "track.sh is not executable"

# --help and usage errors
reset; run --help
check "help" $EXIT_OK "$rc"
for w in get set open group; do contains "help names $w" "$w" "$out"; done
reset; run
check "no subcommand" $EXIT_USAGE "$rc"
[ -n "$err" ] || bad "no subcommand: usage not on stderr"
reset; run frobnicate
check "unknown subcommand" $EXIT_USAGE "$rc"
[ -n "$err" ] || bad "unknown subcommand: usage not on stderr"

# per track: first run, set, open twice, get
for t in "$TRACK_TECH" "$TRACK_NON"; do
  reset
  run open
  check "$t first open" $EXIT_NONE "$rc"
  [ "$out" = "$ASK_LINE" ] || bad "$t first open: printed '$out', wanted the question"
  [ ! -e "$prof/$TRACK_FILE" ] || bad "$t first open wrote a file"
  run get
  check "$t get before set" $EXIT_NONE "$rc"
  [ -z "$out" ] || bad "$t get before set printed '$out'"
  run set "$t"
  check "$t set" $EXIT_OK "$rc"
  want_file "$t set" "$prof/$TRACK_FILE" "$t"
  run get
  check "$t get" $EXIT_OK "$rc"
  [ "$out" = "$t" ] || bad "$t get printed '$out'"
  run open
  check "$t open" $EXIT_OK "$rc"
  [ "$out" = "Track: $t. $SWITCH_TAIL" ] || bad "$t open printed '$out'"
  lacks "$t open" "$ASK_LINE" "$out"
  first="$out"
  run open
  check "$t second open" $EXIT_OK "$rc"
  [ "$out" = "$first" ] || bad "$t second open differs from the first"
  lacks "$t second open" "$ASK_LINE" "$out"
done

# switching replaces the value, one line
reset; run set "$TRACK_TECH"; run set "$TRACK_NON"
check "switch" $EXIT_OK "$rc"
want_file "switch" "$prof/$TRACK_FILE" "$TRACK_NON"
[ "$(lines_in "$prof/$TRACK_FILE")" = 1 ] || bad "switch: track file is not one line"

# invalid values keep the old one
reset; run set "$TRACK_TECH"
run set "$BAD_TRACK"
check "invalid value" $EXIT_USAGE "$rc"
[ -n "$err" ] || bad "invalid value: no message on stderr"
run set
check "set without value" $EXIT_USAGE "$rc"
run set ""
check "set empty value" $EXIT_USAGE "$rc"
want_file "invalid keeps old" "$prof/$TRACK_FILE" "$TRACK_TECH"
reset; run set "$BAD_TRACK"
[ ! -e "$prof/$TRACK_FILE" ] || bad "invalid value on a fresh profile wrote a file"

# group
reset; run group get
check "group get none" $EXIT_NONE "$rc"
[ -z "$out" ] || bad "group get none printed '$out'"
run group set "$GROUP_VALUE"
check "group set" $EXIT_OK "$rc"
want_file "group set" "$prof/$GROUP_FILE" "$GROUP_VALUE"
run group get
check "group get" $EXIT_OK "$rc"
[ "$out" = "$GROUP_VALUE" ] || bad "group get printed '$out'"
run group set "$GROUP_VALUE_2"
want_file "group replace" "$prof/$GROUP_FILE" "$GROUP_VALUE_2"
[ "$(lines_in "$prof/$GROUP_FILE")" = 1 ] || bad "group file is not one line"
run group set ""
check "group empty" $EXIT_USAGE "$rc"
run group set $'two\nlines'
check "group newline" $EXIT_USAGE "$rc"
run group set
check "group no value" $EXIT_USAGE "$rc"
want_file "group refusals keep old" "$prof/$GROUP_FILE" "$GROUP_VALUE_2"
reset; run group set ""
[ ! -e "$prof/$GROUP_FILE" ] || bad "empty group on a fresh profile wrote a file"

# profile folder: created when missing; CLAUDE_CONFIG_DIR when AGENT_KIT_PROFILE_DIR is unset
reset; rm -rf "$prof"
run set "$TRACK_TECH"
check "missing profile folder" $EXIT_OK "$rc"
[ -f "$prof/$TRACK_FILE" ] || bad "profile folder was not created"
mkdir -p "$prof"
out="$(env -u AGENT_KIT_PROFILE_DIR CLAUDE_CONFIG_DIR="$other" bash "$track" set "$TRACK_NON" 2>/dev/null)"; rc=$?
check "CLAUDE_CONFIG_DIR fallback" $EXIT_OK "$rc"
want_file "CLAUDE_CONFIG_DIR fallback" "$other/$TRACK_FILE" "$TRACK_NON"

# SKILL.md
if [ -f "$skill" ]; then
  s="$(cat "$skill")"
  contains "SKILL.md" "$ASK_LINE" "$s"
  contains "SKILL.md" "scripts/track.sh open" "$s"
  contains "SKILL.md" "references/tracks.md" "$s"
  contains "SKILL.md" "track.sh group" "$s"
  bl="$(grep -i beginner "$skill")"
  [ -n "$bl" ] || bad "SKILL.md: no line with 'beginner'"
  while IFS= read -r l; do
    grep -qF "non-technical" <<<"$l" || bad "SKILL.md: a beginner line does not say non-technical"
  done <<<"$bl"
else
  bad "SKILL.md does not exist"
fi

# references/tracks.md
if [ -f "$tracks" ]; then
  non="$(awk -v h="$H_NON" '$0==h{on=1;next} /^## /{on=0} on' "$tracks")"
  tech="$(awk -v h="$H_TECH" '$0==h{on=1;next} /^## /{on=0} on' "$tracks")"
  grep -qxF "$H_NON" "$tracks" || bad "tracks.md lacks '$H_NON'"
  grep -qxF "$H_TECH" "$tracks" || bad "tracks.md lacks '$H_TECH'"
  qs="$(grep '^- Q' <<<"$non")"
  n="$(grep -c . <<<"$qs")"
  [ "$n" -ge "$MIN_QUESTIONS" ] || bad "non-technical section has $n question lines, wanted at least $MIN_QUESTIONS"
  while IFS= read -r q; do
    [ -z "$q" ] && continue
    case "$q" in *'?') ;; *) bad "question does not end with ?: $q" ;; esac
    for w in "${BANNED_WORDS[@]}"; do
      ! grep -qw -- "$w" <<<"$q" || bad "question names '$w': $q"
    done
  done <<<"$qs"
  for k in "${TOPIC_KEYWORDS[@]}"; do
    grep -qi -- "$k" <<<"$qs" || bad "no non-technical question covers '$k'"
  done
  contains "non-technical section" "one plain sentence" "$non"
  contains "non-technical section" "project's docs" "$non"
  contains "technical section" "you pick" "$tech"
else
  bad "references/tracks.md does not exist"
fi

[ "$fails" -eq 0 ] || exit 1
exit "$fails"
