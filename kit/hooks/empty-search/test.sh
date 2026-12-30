#!/usr/bin/env bash
# Tests for run.sh: feed hook JSON for an empty search over a fixture tree, read the context line.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
# Run by a git hook or a debugging agent, GIT_DIR and friends are set; the fixture's `git init` would then rewrite that repo's config.
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_EMPTY_SEARCH_LOG="$tmp/state/empty-search.jsonl"
readonly LOG_MODE=600
readonly HEAD_LINES=5
readonly ERROR_EXIT_TEXT="Exit code 2"
unset AGENT_KIT_EMPTY_SEARCH
fails=0

# Fixture: notes is a symlink to a real folder that holds a nested link; repo is a git repo with an
# ignored folder and a hidden one; plain has none of these.
mkdir -p "$tmp/real/sub" "$tmp/other" "$tmp/repo/.hidden" "$tmp/repo/build" "$tmp/plain/a"
echo x >"$tmp/other/f.txt"; echo x >"$tmp/plain/a/f.txt"; echo x >"$tmp/repo/build/out.txt"
echo x >"$tmp/repo/.hidden/h.txt"; echo x >"$tmp/repo/main.txt"
ln -s "$tmp/real" "$tmp/notes"
ln -s "$tmp/other" "$tmp/real/sub/linked"
ln -s "$tmp/nowhere" "$tmp/real/dead"
printf 'build/\n' >"$tmp/repo/.gitignore"
git -C "$tmp/repo" init -q 2>/dev/null

# run EVENT CMD [STDOUT_OR_ERROR]: prints the additionalContext, "" for none.
run() {
  local input out rc
  if [ "$1" = PostToolUseFailure ]; then
    input="$(jq -nc --arg c "$2" --arg e "${3-Exit code 1}" --arg cwd "$tmp" \
      '{hook_event_name: "PostToolUseFailure", tool_name: "Bash", cwd: $cwd, tool_input: {command: $c}, error: $e}')"
  else
    input="$(jq -nc --arg c "$2" --arg o "${3-}" --arg cwd "$tmp" \
      '{hook_event_name: "PostToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $c},
        tool_response: {stdout: $o, stderr: "", interrupted: false}}')"
  fi
  out="$(bash "$here/run.sh" <<<"$input")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $2"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r '.hookSpecificOutput.additionalContext' <<<"$out"
}
has() {   # has "needle" EVENT CMD [OUT]
  local want="$1"; shift
  local got; got="$(run "$@")"
  case "$got" in *"$want"*) ;; *) echo "  want '$want' for '$2', got: '$got'"; fails=$((fails + 1)) ;; esac
}
lacks() {   # lacks "needle" EVENT CMD [OUT]; "" means no output at all
  local bad="$1"; shift
  local got; got="$(run "$@")"
  if [ -z "$bad" ]; then
    [ -z "$got" ] || { echo "  want silence for '$2', got: '$got'"; fails=$((fails + 1)); }
  else
    case "$got" in *"$bad"*) echo "  did not want '$bad' for '$2', got: '$got'"; fails=$((fails + 1)) ;; esac
  fi
}
F=PostToolUseFailure; P=PostToolUse

# A symlinked start folder.
has "\`notes\` is a symlink, and /usr/bin/grep -r does not enter it" $F "/usr/bin/grep -r zz notes"
has "\`$tmp/notes\` is a symlink" $F "/usr/bin/grep -rn zz $tmp/notes"
has "is a symlink, and find does not enter it" $P "find notes -name '*.md'"
has "is a symlink" $F "command grep -ri zz notes"
lacks "is a symlink" $F "/usr/bin/grep -r zz notes/"
lacks "is a symlink" $F "/usr/bin/grep -rO zz notes"
lacks "is a symlink" $F "grep -r zz notes"          # ugrep follows the start folder
lacks "is a symlink" $P "find -L notes -name x"
lacks "is a symlink" $P "find -H notes -name x"

# Symlinks inside (the dead one does not count).
has "symlinks under \`notes\` (1, e.g. sub/linked) were skipped: add -R" $F "grep -r zz notes"
has "were skipped: add -S" $F "/usr/bin/grep -r zz notes/"
has "were skipped: add -L" $F "rg zz notes"
has "were skipped: add -L" $P "fd zz notes"
lacks "symlinks under" $F "grep -R zz notes"
lacks "symlinks under" $F "/usr/bin/grep -rS zz notes"
lacks "symlinks under" $F "rg -L zz notes"
lacks "symlinks under" $F "rg --follow zz notes"
lacks "" $F "grep -r zz plain"

# Gitignored and hidden files.
has "gitignored files under \`repo\` (e.g. build) were skipped: use /usr/bin/grep -rS" $F "grep -r zz repo"
has "gitignored files under \`repo\` (e.g. build) were skipped: add -uu" $F "rg zz repo"
# .hidden or .gitignore: the example is the first one the file system lists.
has "hidden files under \`repo\` (e.g. ." $F "rg zz repo"
has "gitignored files" $P "fd zz repo"
lacks "hidden files" $F "grep -r zz repo"           # Claude Code's grep passes --hidden
lacks "gitignored" $F "/usr/bin/grep -r zz repo"
lacks "gitignored" $F "rg -u zz repo"
has "hidden files" $F "rg -u zz repo"
lacks "" $F "rg -uu zz repo"
lacks "hidden files" $F "rg --hidden zz repo"
lacks "" $P "fd -u zz repo"

# cwd when no path is named; pipelines and prefixes.
has "symlinks under \`.\`" $F "cd $tmp && rg zz"
has "is a symlink" $P "/usr/bin/grep -r zz notes | head -$HEAD_LINES"
has "is a symlink" $F "LC_ALL=C /usr/bin/grep -r zz notes"
has "is a symlink" $P "find ~/../notes -name x" ""

# Silent cases.
lacks "" $P "/usr/bin/grep -r zz notes" "notes/a.md:zz"   # it found something
lacks "" $F "/usr/bin/grep -r zz notes" "$ERROR_EXIT_TEXT"     # an error, not an empty result
lacks "" $F "/usr/bin/grep -r zz notes" $'Exit code 1\nsomething printed'
lacks "" $F "/usr/bin/grep zz notes/a.md"                 # not recursive
lacks "" $P "echo hi"
lacks "" $F "false"
lacks "" $P "ls notes"
AGENT_KIT_EMPTY_SEARCH=off lacks "" $F "/usr/bin/grep -r zz notes"
out="$(printf 'not json' | bash "$here/run.sh")"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "  bad input: exit $rc, output '$out'"; fails=$((fails + 1)); }
out="$(jq -nc '{hook_event_name: "PostToolUse", tool_name: "Read", tool_input: {file_path: "x"}, tool_response: {}}' \
  | bash "$here/run.sh")"
[ -z "$out" ] || { echo "  Read tool: want silence, got '$out'"; fails=$((fails + 1)); }

# The output is valid hook JSON naming the event, and each note is logged.
out="$(jq -nc --arg cwd "$tmp" '{hook_event_name: "PostToolUseFailure", tool_name: "Bash", cwd: $cwd,
  tool_input: {command: "/usr/bin/grep -r zz notes"}, error: "Exit code 1"}' | bash "$here/run.sh")"
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out")" = PostToolUseFailure ] \
  || { echo "  hookEventName wrong: $out"; fails=$((fails + 1)); }
[ "$(stat -c %a "$AGENT_KIT_EMPTY_SEARCH_LOG" 2>/dev/null || stat -f %Lp "$AGENT_KIT_EMPTY_SEARCH_LOG")" = "$LOG_MODE" ] \
  || { echo "  log is not mode 600"; fails=$((fails + 1)); }
[ "$(tail -1 "$AGENT_KIT_EMPTY_SEARCH_LOG" | jq -r .command)" = "/usr/bin/grep -r zz notes" ] \
  || { echo "  log line wrong"; fails=$((fails + 1)); }

if [ "$fails" = 0 ]; then echo "empty-search: all tests pass"; else echo "empty-search: $fails failed"; fi
exit "$fails"
