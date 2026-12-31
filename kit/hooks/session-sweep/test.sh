#!/usr/bin/env bash
# Tests for the session-sweep hook: a SessionStart hook that starts `kit-bin/landing/sweep --landed` in the background, then
# `kit-bin/stages/held purge`. The hook is copied into a fake kit folder whose bin/ holds stub scripts that record how they were run.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
#
# The contract:
#  - Follows the defaults of `sweep`: runs when either "remove_finished_worktrees" or "remove_merged_branches" in ~/.config/agent-kit/settings.json
#    allows (no file, no key or "all"); does nothing when both say "none" or another value, or when the file cannot be read; and only
#    when the session's folder is in a git repository with a main work tree.
#  - Runs the sweep from the main folder (also when the session starts in a linked worktree), detached, its output in
#    ~/.local/state/agent-kit/session-sweep.log (one run's output, overwritten); then `held purge`.
#  - At most once an hour for each repository (a stamp in <git common dir>/agent-kit/).
#  - On Windows it starts nothing: whether a process uses a worktree cannot be established there. A kit without bin/lib.sh sweeps.
#  - Returns in under a second, prints nothing, exits 0 (fails open). AGENT_KIT_SESSION_SWEEP=off turns it off.
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --global user.email t@example.com; git config --global user.name t; git config --global init.defaultBranch main
unset AGENT_KIT_SESSION_SWEEP AGENT_KIT_SETTINGS CLAUDE_CONFIG_DIR AGENT_KIT_OS
readonly MAX_RETURN_MS=1000       # the hook returns within a second
readonly STUB_SLEEP_S=3           # the slow stub sweep outlives that
readonly MS_PER_S=1000
readonly WAIT_TICKS=150           # polls of a tenth of a second (15 s) for a background run to finish
readonly QUIET_TICKS=10           # one second of waiting before "nothing ran" is believed
readonly TICK_S=0.1
readonly HOUR_AND_MORE_S=7200     # a stamp this old no longer counts
readonly LOG_REL=.local/state/agent-kit/session-sweep.log
readonly SETTINGS="$HOME/.config/agent-kit/settings.json"
readonly STAMP_DIR_NAME=agent-kit
fails=0
[ -f "$here/run.sh" ] || { echo "  the hook does not exist: $here/run.sh"; exit 1; }

# A fake kit: the hook next to bin/landing/sweep and bin/stages/held, stubs that record "tool|cwd|args" and print something.
kit="$tmp/kit"; mkdir -p "$kit/hooks" "$kit/bin/landing" "$kit/bin/stages"
cp -R "$here" "$kit/hooks/session-sweep"
calls="$tmp/calls"; : >"$calls"
cat >"$kit/bin/landing/sweep" <<STUB
#!/usr/bin/env bash
echo "sweep|\$(pwd -P)|\$*" >>"$calls"
echo "stub sweep output \$(echo x >>"$tmp/counter"; wc -l <"$tmp/counter" | tr -d ' ')"; echo "stub sweep error" >&2
[ -z "\${STUB_SLEEP:-}" ] || sleep "\$STUB_SLEEP"
STUB
cat >"$kit/bin/stages/held" <<STUB
#!/usr/bin/env bash
echo "held|\$(pwd -P)|\$*" >>"$calls"
echo "stub held output"
STUB
chmod +x "$kit/bin/landing/sweep" "$kit/bin/stages/held"
cp "$here/../../bin/landing/removal-setting.sh" "$kit/bin/landing/"
cp "$here/../../bin/lib.sh" "$kit/bin/"

# Repositories: main work tree with a linked worktree, a second one, a bare one, a plain folder.
mkrepo() { git init -q "$1"; echo one >"$1/f"; git -C "$1" add f; git -C "$1" commit -qm first; }
repo="$tmp/repo"; mkrepo "$repo"; mkdir -p "$repo/sub"
git -C "$repo" worktree add -q "$tmp/linked" -b side
other="$tmp/other"; mkrepo "$other"
git init -q --bare "$tmp/bare.git"
plain="$tmp/plain"; mkdir -p "$plain"

setting() { printf '{"remove_finished_worktrees": "%s", "remove_merged_branches": "%s"}\n' "$1" "$1" >"$SETTINGS"; }
readonly WORKTREES_OFF='{"remove_finished_worktrees": "none"}' BRANCHES_OFF='{"remove_merged_branches": "none"}'
readonly BOTH_OFF='{"remove_finished_worktrees": "none", "remove_merged_branches": "none"}'
set_time() { perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1]' "$1" "$2"; }   # set_time SECONDS FILE; touch and date differ per system
age_stamp() {   # age_stamp REPO: make the stamp of REPO older than an hour, whatever it holds
  local d f old; d="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)/$STAMP_DIR_NAME"
  old="$(( $(date +%s) - HOUR_AND_MORE_S ))"
  while IFS= read -r f; do
    set_time "$old" "$f"
    grep -Eq '^[0-9]+$' "$f" 2>/dev/null && echo "$old" >"$f"
  done < <(find "$d" -type f 2>/dev/null)
  set_time "$old" "$d"
  return 0
}

# run CWD: prints the hook's stdout and stderr; checks exit 0. Sets run_ms.
now_ms() { perl -MTime::HiRes=time -e 'printf "%d", time() * $ARGV[0]' "$MS_PER_S"; }
run_ms=0
run() {
  local out rc t0 t1
  t0="$(now_ms)"
  out="$(jq -nc --arg c "$1" '{hook_event_name: "SessionStart", source: "startup", cwd: $c}' | (cd "$1" && bash "$kit/hooks/session-sweep/run.sh") 2>&1)"; rc=$?
  t1="$(now_ms)"
  run_ms=$((t1 - t0))
  [ "$rc" = 0 ] || { echo "  exit $rc for $1"; fails=$((fails + 1)); }
  printf '%s' "$out"
}
calls_n() { grep -c "^$1|" "$calls" 2>/dev/null || true; }
wait_for() {   # wait_for TOOL COUNT: the stubs have recorded COUNT calls of TOOL
  local i=0
  while [ "$i" -lt "$WAIT_TICKS" ]; do [ "$(calls_n "$1")" -ge "$2" ] && return 0; sleep "$TICK_S"; i=$((i + 1)); done
  return 1
}
quiet() {   # quiet LABEL: nothing ran in the time it takes a background start to show
  sleep "$(awk "BEGIN { print $QUIET_TICKS * $TICK_S }")"
  [ ! -s "$calls" ] || { echo "  $1: want no sweep, but the stubs ran: $(tr '\n' ' ' <"$calls")"; fails=$((fails + 1)); }
}
reset() { : >"$calls"; rm -rf "$HOME/.local" "$repo/.git/$STAMP_DIR_NAME" "$other/.git/$STAMP_DIR_NAME"; }
silent() { [ -z "$2" ] || { echo "  $1: want no output, got: $2"; fails=$((fails + 1)); }; }

# Both settings "none", an unknown value, a file that cannot be read: nothing runs (sweep would only list).
reset; setting none; out="$(run "$repo")"; silent "none" "$out"; quiet "setting none"
reset; setting maybe; out="$(run "$repo")"; silent "unknown value" "$out"; quiet "setting maybe"
reset; printf 'not json' >"$SETTINGS"; out="$(run "$repo")"; silent "broken settings" "$out"; quiet "broken settings"
reset; printf '["all"]' >"$SETTINGS"; out="$(run "$repo")"; silent "settings that are no object" "$out"; quiet "settings that are an array"
reset; : >"$SETTINGS"; out="$(run "$repo")"; silent "empty settings" "$out"; quiet "an empty settings file"
reset; rm -f "$SETTINGS"; mkdir "$SETTINGS"; out="$(run "$repo")"; silent "a folder for settings" "$out"; quiet "a folder in place of the settings file"; rmdir "$SETTINGS"

# No file, an empty object, another key: the same default as sweep, so the sweep runs with --landed from the main folder, then held purge.
runs() {   # runs LABEL: the sweep and the purge ran, nothing was printed
  wait_for held 1 || { echo "  $1: held purge did not run"; fails=$((fails + 1)); }
  [ "$(calls_n sweep)" = 1 ] || { echo "  $1: want one sweep, got $(calls_n sweep)"; fails=$((fails + 1)); }
  [ "$(grep '^sweep|' "$calls" | head -n 1)" = "sweep|$repo|--landed" ] || { echo "  $1: want 'sweep|$repo|--landed', got '$(grep '^sweep|' "$calls" | head -n 1)'"; fails=$((fails + 1)); }
}
reset; rm -f "$SETTINGS"; out="$(run "$repo")"; silent "no settings file" "$out"; runs "no settings file"
reset; printf '{}\n' >"$SETTINGS"; out="$(run "$repo")"; silent "empty object" "$out"; runs "an empty settings object"
reset; printf '{"other": "none"}\n' >"$SETTINGS"; out="$(run "$repo")"; silent "other key" "$out"; runs "another key only"
reset; rm -f "$SETTINGS"; out="$(AGENT_KIT_SETTINGS="$tmp/nowhere.json" run "$repo")"; silent "AGENT_KIT_SETTINGS names no file" "$out"; runs "AGENT_KIT_SETTINGS names a file that does not exist"
reset; printf '%s\n' "$BOTH_OFF" >"$tmp/none.json"; setting all; out="$(AGENT_KIT_SETTINGS="$tmp/none.json" run "$repo")"; silent "AGENT_KIT_SETTINGS none" "$out"; quiet "AGENT_KIT_SETTINGS says none, the default file says all"

# Only one of the two is off: there is still something for sweep to do.
reset; printf '%s\n' "$WORKTREES_OFF" >"$SETTINGS"; out="$(run "$repo")"; silent "worktrees off" "$out"; runs "only worktree removal is off"
reset; printf '%s\n' "$BRANCHES_OFF" >"$SETTINGS"; out="$(run "$repo")"; silent "branches off" "$out"; runs "only branch removal is off"

# "all": the sweep runs with --landed from the main folder, then held purge; nothing printed; the output goes to the log.
reset; setting all
out="$(run "$repo")"; silent "all" "$out"
wait_for held 1 || { echo "  all: held purge did not run"; fails=$((fails + 1)); }
[ "$(calls_n sweep)" = 1 ] || { echo "  all: want one sweep, got $(calls_n sweep)"; fails=$((fails + 1)); }
[ "$(grep '^sweep|' "$calls" | head -n 1)" = "sweep|$repo|--landed" ] || { echo "  all: want 'sweep|$repo|--landed', got '$(grep '^sweep|' "$calls" | head -n 1)'"; fails=$((fails + 1)); }
grep -q '^held|.*|purge$' "$calls" || { echo "  all: want a 'held purge' call, got: $(tr '\n' ' ' <"$calls")"; fails=$((fails + 1)); }
[ "$(head -n 1 "$calls" | cut -d'|' -f1)" = sweep ] || { echo "  all: the sweep must start first, then held purge"; fails=$((fails + 1)); }
grep -q 'stub sweep output' "$HOME/$LOG_REL" 2>/dev/null || { echo "  all: the log does not hold the sweep's output"; fails=$((fails + 1)); }
grep -q 'stub sweep error' "$HOME/$LOG_REL" 2>/dev/null || { echo "  all: the log does not hold the sweep's error output"; fails=$((fails + 1)); }

# A session started in a subfolder, and one in a linked worktree, sweep from the main folder.
reset; out="$(run "$repo/sub")"; silent "subfolder" "$out"
wait_for held 1 || { echo "  subfolder: held purge did not run"; fails=$((fails + 1)); }
[ "$(grep '^sweep|' "$calls" | head -n 1)" = "sweep|$repo|--landed" ] || { echo "  subfolder: want the sweep in $repo, got '$(grep '^sweep|' "$calls" | head -n 1)'"; fails=$((fails + 1)); }
reset; out="$(run "$tmp/linked")"; silent "linked worktree" "$out"
wait_for held 1 || { echo "  linked: held purge did not run"; fails=$((fails + 1)); }
[ "$(grep '^sweep|' "$calls" | head -n 1)" = "sweep|$repo|--landed" ] || { echo "  linked: want the sweep in the main folder $repo, got '$(grep '^sweep|' "$calls" | head -n 1)'"; fails=$((fails + 1)); }

# Not a repository, a bare repository: nothing runs.
reset; out="$(run "$plain")"; silent "plain folder" "$out"; quiet "not a repository"
reset; out="$(run "$tmp/bare.git")"; silent "bare repository" "$out"; quiet "a bare repository has no main work tree"

# The off switch.
reset; out="$(AGENT_KIT_SESSION_SWEEP=off run "$repo")"; silent "off" "$out"; quiet "AGENT_KIT_SESSION_SWEEP=off"

# Windows, as kit/bin/lib.sh tells it: neither the sweep nor the purge starts.
reset; out="$(AGENT_KIT_OS=windows run "$repo")"; silent "Windows" "$out"; quiet "Windows"

# Without kit/bin/lib.sh the hook cannot ask for the system, and sweeps as elsewhere.
reset; mv "$kit/bin/lib.sh" "$kit/bin/lib.sh.off"
out="$(run "$repo")"; silent "no lib.sh" "$out"; runs "no lib.sh"
mv "$kit/bin/lib.sh.off" "$kit/bin/lib.sh"

# Once an hour for each repository, by a stamp in the common git folder.
reset
run "$repo" >/dev/null; wait_for held 1 || { echo "  hour: the first run did not finish"; fails=$((fails + 1)); }
[ -d "$repo/.git/$STAMP_DIR_NAME" ] && [ -n "$(find "$repo/.git/$STAMP_DIR_NAME" -type f 2>/dev/null)" ] || { echo "  hour: no stamp file under $repo/.git/$STAMP_DIR_NAME"; fails=$((fails + 1)); }
: >"$calls"; out="$(run "$repo")"; silent "second run" "$out"; quiet "a second session within the hour"
: >"$calls"; out="$(run "$tmp/linked")"; silent "second run, linked" "$out"; quiet "a linked worktree shares the repository's stamp"
: >"$calls"; out="$(run "$other")"; silent "other repository" "$out"
wait_for held 1 || { echo "  hour: another repository has its own stamp, but its sweep did not run"; fails=$((fails + 1)); }
[ "$(grep '^sweep|' "$calls" | head -n 1)" = "sweep|$other|--landed" ] || { echo "  hour: want the sweep in $other, got '$(grep '^sweep|' "$calls" | head -n 1)'"; fails=$((fails + 1)); }
age_stamp "$repo"; : >"$calls"
out="$(run "$repo")"; silent "after the hour" "$out"
wait_for held 1 || { echo "  hour: a stamp older than an hour should let the sweep run again"; fails=$((fails + 1)); }
[ "$(calls_n sweep)" = 1 ] || { echo "  hour: want one sweep after the stamp aged, got $(calls_n sweep)"; fails=$((fails + 1)); }

# A clock that was set back leaves a stamp and a claim from the future: neither stops the sweeps until that day comes.
reset; mkdir -p "$repo/.git/$STAMP_DIR_NAME/session-sweep.claim"
echo "$(( $(date +%s) + HOUR_AND_MORE_S ))" >"$repo/.git/$STAMP_DIR_NAME/session-sweep.stamp"
set_time "$(( $(date +%s) + HOUR_AND_MORE_S ))" "$repo/.git/$STAMP_DIR_NAME/session-sweep.claim"
run "$repo" >/dev/null; wait_for held 1 || { echo "  clock: a stamp from the future stopped the sweep"; fails=$((fails + 1)); }

# The log holds one run's output: the second run replaces the first.
reset
run "$repo" >/dev/null; wait_for held 1 || { echo "  log: first run did not finish"; fails=$((fails + 1)); }
first="$(cat "$HOME/$LOG_REL" 2>/dev/null)"
age_stamp "$repo"; : >"$calls"
run "$repo" >/dev/null; wait_for held 1 || { echo "  log: second run did not finish"; fails=$((fails + 1)); }
second="$(cat "$HOME/$LOG_REL" 2>/dev/null)"
[ "$(grep -c 'stub sweep output' <<<"$second")" = 1 ] || { echo "  log: want one run's output after two runs, got: $second"; fails=$((fails + 1)); }
[ "$first" != "$second" ] || { echo "  log: the second run did not replace the first (same text: $first)"; fails=$((fails + 1)); }

# A slow sweep does not hold the session: the hook returns within a second, prints nothing, and the sweep still finishes.
reset
out="$(STUB_SLEEP=$STUB_SLEEP_S run "$repo")"
silent "slow sweep" "$out"
[ "$run_ms" -lt "$MAX_RETURN_MS" ] || { echo "  slow sweep: the hook took ${run_ms} ms; want under $MAX_RETURN_MS"; fails=$((fails + 1)); }
[ "$(calls_n held)" = 0 ] || { echo "  slow sweep: held purge ran before the sweep ended"; fails=$((fails + 1)); }
wait_for held 1 || { echo "  slow sweep: held purge never ran after the sweep ended"; fails=$((fails + 1)); }

# Fails open: broken input, a missing sweep, and a failing sweep all end with exit 0 and no output.
reset
out="$(printf 'not json' | (cd "$repo" && bash "$kit/hooks/session-sweep/run.sh") 2>&1)"; rc=$?
[ "$rc" = 0 ] || { echo "  bad JSON: exit $rc"; fails=$((fails + 1)); }; silent "bad JSON" "$out"
reset; mv "$kit/bin/landing/sweep" "$kit/bin/landing/sweep.off"
out="$(run "$repo")"; silent "no sweep script" "$out"
mv "$kit/bin/landing/sweep.off" "$kit/bin/landing/sweep"

[ "$fails" = 0 ] && echo "session-sweep: all tests pass"
exit "$fails"
