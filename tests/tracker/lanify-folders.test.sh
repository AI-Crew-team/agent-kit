#!/usr/bin/env bash
# kit/bin/host/lanify-folders: the list of account folders for the Lanify connector, and the one run of `lanify setup`. A temp HOME and a
# stand-in for the connector's program; never the real one.
source "$(dirname "$0")/../lib/lib.sh"
readonly BIN="$src/kit/bin/host/lanify-folders"
readonly EXIT_USAGE=2 PRIVATE_FILE=600 PRIVATE_FOLDER=700 PUBLIC_FILE=644 LOCKED_FOLDER=555 OPEN_FOLDER=755 SHORT_LIMIT=1 LONG_SLEEP=30 SOON=10
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
T=$'\t'
fail() { echo "  $1"; fails=$((fails+1)); }
eq() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
fresh() { export HOME="$tmp/$1"; mkdir -p "$HOME"; dir="$HOME/.config/lanify-connect"; list="$dir/tool-folders"; calls="$HOME/calls"; }
a="$tmp/a"   # the settings folders the calls name
place() { mkdir -p "$a/$2"; : >"$a/$2/$1"; }   # place MARK FOLDER
for name in one new on old .; do place settings.json "$name"; done; place config.toml two; place auth.json "three four"; mkdir -p "$a/five/config"
run() { out="$("$BIN" "$@" 2>&1 </dev/null)"; rc=$?; }
connector() {   # connector BODY: a connector that is set up; its program notes each call, then runs BODY
  mkdir -p "$dir" "$HOME/.local/bin"; echo '{"/a/settings.json": {"existed": true, "written": "0"}}' >"$dir/setup.json"
  printf '#!/bin/bash\necho "$*|$(cat)" >>"%s"\n%s\n' "$calls" "$1" >"$HOME/.local/bin/lanify"; chmod +x "$HOME/.local/bin/lanify"
}

# The kit first, no connector: the list is written, nothing runs, nothing is said.
fresh first
run claude "$a/one" codex "$a/two" grok "$a/three four"
check "first: exit" 0 "$rc"; eq "first: silent" "" "$out"
eq "first: list" "claude$T$a/one"$'\n'"codex$T$a/two"$'\n'"grok$T$a/three four" "$(cat "$list")"
eq "first: file mode" "$PRIVATE_FILE" "$(mode "$list")"; eq "first: folder mode" "$PRIVATE_FOLDER" "$(mode "$dir")"
eq "first: nothing else in the folder" tool-folders "$(ls -A "$dir")"
[ ! -e "$calls" ] || fail "first: something was run"

# Only Antigravity: nothing is made.
fresh agy; run antigravity "$a/five"; check "antigravity: exit" 0 "$rc"; [ ! -e "$HOME/.config" ] || fail "antigravity: a folder was made"

# Another Antigravity folder than the one the connector serves is said, not dropped in silence.
contains "antigravity: another folder is said" "sessions of $a/five do not show" "$out"
mkdir -p "$HOME/.gemini"; run antigravity "$HOME/.gemini"; eq "antigravity: its own folder is silent" "" "$out"

# A folder that is no settings folder of the tool is left out, said, and exit 2; the other pairs are written.
fresh strange; mkdir -p "$a/project"; : >"$a/project/README.md"; mkdir -p "$a/kit-codex/.agent-kit"; echo '{"target": "codex"}' >"$a/kit-codex/.agent-kit/manifest.json"
run claude "$a/project" claude "$a/kit-codex" claude "$a/nowhere" codex "$a/kit-codex"; check "strange: exit" "$EXIT_USAGE" "$rc"
contains "strange: names it" "$a/project is not a settings folder of claude" "$out"; eq "strange: list" "codex$T$a/kit-codex" "$(cat "$list")"

# Lines of others stay, also with no line break at the end; none is written twice, also within one call.
fresh others; mkdir -p "$dir"; printf '# theirs\nclaude\t%s/one\nother\tx' "$a" >"$list"; chmod "$PUBLIC_FILE" "$list"
run claude "$a/one" claude "$a/new" claude "$a/new"
eq "others: list" "# theirs"$'\n'"claude$T$a/one"$'\n'"other${T}x"$'\n'"claude$T$a/new" "$(cat "$list")"
eq "others: file mode" "$PRIVATE_FILE" "$(mode "$list")"
before="$(cat "$list")"; run claude "$a/one" claude "$a/new"; eq "others: again changes nothing" "$before" "$(cat "$list")"
run claude "$a/on"; eq "others: a folder that starts another is new" "claude$T$a/on" "$(tail -n 1 "$list")"

# A setup.json that names no tool: nothing runs.
fresh emptyset; connector ':'; echo '{}' >"$dir/setup.json"; run claude "$a"; [ ! -e "$calls" ] || fail "empty setup.json: setup ran"

# A program without setup.json, or setup.json without a program: nothing runs.
fresh noset; connector ':'; rm "$dir/setup.json"; run claude "$a"; check "no setup.json: exit" 0 "$rc"; [ ! -e "$calls" ] || fail "no setup.json: setup ran"
fresh noprog; connector ':'; rm "$HOME/.local/bin/lanify"; run claude "$a"; check "no program: exit" 0 "$rc"; eq "no program: silent" "" "$out"

# Set up: one `setup` with no input, after the list is written; what it prints stays out of the kit's own output.
fresh ready; connector "echo noise; cp '$list' '$HOME/seen'"
run claude "$a/one" codex "$a/two"; check "ready: exit" 0 "$rc"; eq "ready: silent" "" "$out"
eq "ready: one setup, no input" "setup|" "$(cat "$calls")"; eq "ready: the list was there" "$(cat "$list")" "$(cat "$HOME/seen")"

# A setup that fails or hangs is one line and exit 0; its children end with it.
fresh bad; connector 'echo secret-looking-noise >&2; false'; run claude "$a"
check "failing setup: exit" 0 "$rc"; eq "failing setup: one line" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
contains "failing setup: says what to run" "lanify setup" "$out"
case "$out" in *noise*) fail "failing setup: its output came through" ;; esac
fresh slow; connector "sleep $LONG_SLEEP & echo \$! >'$HOME/child'; wait"; start=$SECONDS
export AGENT_KIT_LANIFY_SETUP_SECONDS=$SHORT_LIMIT; run claude "$a"; unset AGENT_KIT_LANIFY_SETUP_SECONDS
check "slow setup: exit" 0 "$rc"; contains "slow setup: one line" "lanify setup" "$out"
[ $((SECONDS - start)) -lt "$SOON" ] || fail "slow setup: it was waited for"
! kill -0 "$(cat "$HOME/child")" 2>/dev/null || fail "slow setup: its child still runs"

# A list that cannot be written is one line and exit 0, and the old list stays whole.
fresh locked; mkdir -p "$dir"; echo "claude$T/old" >"$list"; chmod "$LOCKED_FOLDER" "$dir"; run claude "$a"; chmod "$OPEN_FOLDER" "$dir"
check "locked folder: exit" 0 "$rc"; contains "locked folder: says so" "could not write" "$out"; eq "locked folder: list" "claude$T/old" "$(cat "$list")"
eq "locked folder: no temp file" tool-folders "$(ls -A "$dir")"
fresh taken; mkdir -p "$HOME/.config"; echo x >"$HOME/.config/lanify-connect"; run claude "$a"; check "a file in its place: exit" 0 "$rc"
contains "a file in its place: says so" "could not write" "$out"; eq "a file in its place: stays" x "$(cat "$HOME/.config/lanify-connect")"

# A wrong call changes nothing.
fresh usage
for args in "" "claude" "claude rel/path" "cursor /a" "claude /a codex"; do
  # shellcheck disable=SC2086  # words on purpose
  run $args; check "usage '$args'" "$EXIT_USAGE" "$rc"
done
run claude "/a${T}b"; check "usage: a tab" "$EXIT_USAGE" "$rc"; run claude $'/a\nb'; check "usage: a line break" "$EXIT_USAGE" "$rc"
[ ! -e "$HOME/.config" ] || fail "usage: something was written"
exit "$fails"
