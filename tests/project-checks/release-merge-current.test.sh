#!/usr/bin/env bash
# kit/project-checks/release-merge-current.sh: the static preflight of /release step 7, run as
# `kit-bin/checks/project-checks . --only release-merge-current`. It decides, without running anything, whether the project's
# `code_host.merge` command is a current kit release adapter that honours `merge ID --expected-head SHA`.
# Exit codes as kit/project-checks/README.md: 0 done, 1 missing, 2 does not apply. Folders, adapters and scripts are made up;
# no gh, glab, curl or network is reached (shims on PATH log any call and none may happen).
#
# Interface these tests fix (the builder implements exactly this):
#   bash release-merge-current.sh PROJECT_DIR
#   The adapter is PROJECT_DIR/agent-kit.json, else PROJECT_DIR/private/agent-kit.json. No adapter, no `code_host.merge` key or a
#   null one: exit 2 (a project with nothing to merge through is skipped; /release itself requires the key, see the docs test).
#   A configured command is accepted (exit 0, no output) only when it is exactly `scripts/PATH.sh merge`, `./scripts/PATH.sh merge`,
#   `bash scripts/PATH.sh merge` or `bash ./scripts/PATH.sh merge`, PATH a relative path of names (no `..` segment, absolute path,
#   quote, space, glob, `$`, backquote or other shell character), and PROJECT_DIR/scripts/PATH.sh is a regular file (not a symlink;
#   PATH may have subfolders, none a symlink out of the project) whose bytes equal one of
#   kit/templates/project/code-hosts/{git,github,gitlab}.sh as they are now. A direct command (no `bash`) also needs the script's
#   executable bit; with `bash` the bit does not matter. An empty command counts as not configured (exit 2).
#   Everything else configured fails closed: exit 1. Line 1 of stdout is one sentence that names `code_host.merge`; the lines after
#   it say to copy the current script for the host from templates/project/code-hosts/ to scripts/code-host.sh and to set
#   code_host.merge to `bash scripts/code-host.sh merge`.
#   The check only reads: it never runs the command, the script or a shell on the command string, and never writes.
#   Line 2 is `# changelog: By hand: ...`.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1
readonly EXIT_NOT_APPLICABLE=2
readonly CHECKSUM_BITS=256
readonly CHECK_NAME=release-merge-current
readonly STD_CMD='scripts/code-host.sh merge'
readonly STD_PATH=scripts/code-host.sh
readonly HOSTS=(git github gitlab)
readonly TRUNCATE_LINES=20
readonly SHIM_EXIT=99
readonly FROM_SECOND_LINE=+2
readonly WANT_FILES_ONE=2   # agent-kit.json and one script
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
chk="$src/kit/project-checks/$CHECK_NAME.sh"
runner="$src/kit/bin/checks/project-checks"
tpls="$src/kit/templates/project/code-hosts"
[ -f "$chk" ] || { echo "  kit/project-checks/$CHECK_NAME.sh is missing"; fails=$((fails+1)); }
for h in "${HOSTS[@]}"; do [ -f "$tpls/$h.sh" ] || { echo "  kit template code-hosts/$h.sh is missing"; fails=$((fails+1)); }; done

# --- shims: any call to a host tool is a failure, and so is the marker file --------------------------------------------------------------
shim="$tmp/shim"; mkdir -p "$shim"
for t in gh glab curl ssh; do
  printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit %s\n' "$t" "$tmp/tool-calls.log" "$SHIM_EXIT" >"$shim/$t"
  chmod +x "$shim/$t"
done
marker="$tmp/SIDE-EFFECT-RAN"
p="$tmp/p"
fresh() { rm -rf "$p" "$marker" "$tmp/tool-calls.log"; mkdir -p "$p/scripts"; }
put() { mkdir -p "$p/$(dirname "$1")"; printf '%s\n' "$2" >"$p/$1"; }                  # put FILE TEXT
merge_is() { jq -n --arg m "$1" '{code_host: {merge: $m}}' >"$p/agent-kit.json"; }    # merge_is COMMAND
install_tpl() { mkdir -p "$p/$(dirname "$2")"; cp "$tpls/$1.sh" "$p/$2"; chmod +x "$p/$2"; }   # install_tpl HOST PATH, as scaffold leaves it
run() { out="$(cd "$tmp" && PATH="$shim:$PATH" bash "$chk" "$p" 2>/dev/null)"; rc=$?; }
no_side_effect() {   # no_side_effect LABEL: nothing the project's own files could do has happened
  [ ! -e "$marker" ] || { echo "  $1: the check ran project code (the marker file exists)"; fails=$((fails+1)); }
  [ ! -s "$tmp/tool-calls.log" ] || { echo "  $1: a host tool was called: $(cat "$tmp/tool-calls.log")"; fails=$((fails+1)); }
}
expect() {   # expect LABEL RC: the check's exit code is RC and it ran no code
  check "$1" "$2" "$rc"; no_side_effect "$1"
}
rejected() {   # rejected LABEL: exit 1, line 1 names code_host.merge, and the fix lines say what to copy
  expect "$1" "$EXIT_FAILED"
  contains "$1: line 1 names code_host.merge" "code_host.merge" "$(head -n 1 <<<"$out")"
  contains "$1: the fix names the kit's scripts" "templates/project/code-hosts" "$out"
  contains "$1: the fix names scripts/code-host.sh" "$STD_PATH" "$out"
  contains "$1: the fix gives the merge command" "bash scripts/code-host.sh merge" "$out"
}
# a script that does a visible side effect when run, shaped like an old adapter whose `merge` ignores --expected-head
stale_script() {
  cat <<STALE
#!/usr/bin/env bash
touch "$marker"
case "\${1:-}" in
  merge) gh pr merge "\$2" --merge && echo "merged HEAD" ;;
  *) exit 2 ;;
esac
STALE
}

# --- does not apply: nothing to merge through (an empty command is nothing configured; /release itself refuses it) ----------------------------------------------------------------------------------------------
fresh; rm -rf "$p"; mkdir -p "$p"; run; expect "no adapter" "$EXIT_NOT_APPLICABLE"
fresh; put agent-kit.json '{"check": "true"}'; run; expect "an adapter with no code_host" "$EXIT_NOT_APPLICABLE"
fresh; put agent-kit.json '{"code_host": {}}'; run; expect "a code_host with no merge" "$EXIT_NOT_APPLICABLE"
fresh; put agent-kit.json '{"code_host": {"open": "scripts/code-host.sh open", "revert": "scripts/code-host.sh revert <sha>"}}'
run; expect "a code_host with open and revert but no merge" "$EXIT_NOT_APPLICABLE"
fresh; put agent-kit.json '{"code_host": {"merge": null}}'; run; expect "a null merge" "$EXIT_NOT_APPLICABLE"
fresh; put agent-kit.json '{"code_host": {"merge": ""}}'; run; expect "an empty merge" "$EXIT_NOT_APPLICABLE"
fresh; install_tpl github "$STD_PATH"; run; expect "a current script but no adapter" "$EXIT_NOT_APPLICABLE"

# --- accepted: an unmodified current kit adapter, in every command form --------------------------------------------------------------------
for h in "${HOSTS[@]}"; do
  for cmd in 'scripts/code-host.sh merge' 'bash scripts/code-host.sh merge' './scripts/code-host.sh merge' 'bash ./scripts/code-host.sh merge'; do
    fresh; install_tpl "$h" "$STD_PATH"; merge_is "$cmd"; run
    expect "current $h.sh as '$cmd'" 0
    is_empty="$out"; [ -z "$is_empty" ] || { echo "  current $h.sh as '$cmd': expected no output, got '$out'"; fails=$((fails+1)); }
  done
done
fresh; install_tpl github scripts/hosts/github.sh; merge_is 'bash scripts/hosts/github.sh merge'; run; expect "a current script in a subfolder" 0
fresh; install_tpl gitlab scripts/release-merge.sh; merge_is './scripts/release-merge.sh merge'; run; expect "a current script under another name" 0
# a direct command needs the executable bit (it would fail with "permission denied" at the merge); a bash command does not
for cmd in 'scripts/code-host.sh merge' './scripts/code-host.sh merge'; do
  fresh; install_tpl git "$STD_PATH"; chmod -x "$p/$STD_PATH"; merge_is "$cmd"; run; rejected "a current script without the executable bit as '$cmd'"
done
for cmd in 'bash scripts/code-host.sh merge' 'bash ./scripts/code-host.sh merge'; do
  fresh; install_tpl git "$STD_PATH"; chmod -x "$p/$STD_PATH"; merge_is "$cmd"; run; expect "a current script without the executable bit as '$cmd'" 0
done
fresh; install_tpl git "$STD_PATH"; merge_is "$STD_CMD"; mkdir -p "$p/private"; printf '{"code_host": {"merge": "private/nowhere.sh merge"}}\n' >"$p/private/agent-kit.json"
run; expect "agent-kit.json wins over private/agent-kit.json" 0
fresh; rm "$p/agent-kit.json" 2>/dev/null; install_tpl github "$STD_PATH"; mkdir -p "$p/private"
printf '{"code_host": {"merge": "%s"}}\n' "$STD_CMD" >"$p/private/agent-kit.json"; run; expect "the adapter in private/agent-kit.json" 0
fresh; install_tpl github "$STD_PATH"; merge_is "$STD_CMD"
out="$(cd "$p/scripts" && PATH="$shim:$PATH" bash "$chk" "$p" 2>/dev/null)"; rc=$?; expect "run from another folder, absolute PROJECT_DIR" 0

# --- scripts that are not a current kit adapter fail closed, and are never run ------------------------------------------------------------
fresh; merge_is "$STD_CMD"; run; rejected "the script is missing"
fresh; merge_is "$STD_CMD"; : >"$p/$STD_PATH"; run; rejected "an empty script"
fresh; merge_is "$STD_CMD"; mkdir -p "$p/$STD_PATH"; run; rejected "a folder where the script should be"
fresh; merge_is "$STD_CMD"; stale_script >"$p/$STD_PATH"; chmod +x "$p/$STD_PATH"; run
rejected "a stale script that would touch a file and merge without --expected-head"
fresh; merge_is "bash $STD_PATH merge"; stale_script >"$p/$STD_PATH"; run; rejected "the same stale script through bash"
fresh; merge_is "./$STD_PATH merge"; stale_script >"$p/$STD_PATH"; chmod +x "$p/$STD_PATH"; run; rejected "the same stale script as ./path"
for h in "${HOSTS[@]}"; do
  fresh; merge_is "$STD_CMD"; { printf '#!/usr/bin/env bash\ntouch "%s"\n' "$marker"; tail -n "$FROM_SECOND_LINE" "$tpls/$h.sh"; } >"$p/$STD_PATH"; run
  rejected "$h.sh with a side effect added at the top"
  fresh; merge_is "$STD_CMD"; { cat "$tpls/$h.sh"; printf 'touch "%s"\n' "$marker"; } >"$p/$STD_PATH"; run; rejected "$h.sh with a side effect added at the end"
  fresh; merge_is "$STD_CMD"; { cat "$tpls/$h.sh"; printf '\n'; } >"$p/$STD_PATH"; run; rejected "$h.sh with one more empty line"
  fresh; merge_is "$STD_CMD"; { cat "$tpls/$h.sh"; printf ' '; } >"$p/$STD_PATH"; run; rejected "$h.sh with one trailing space"
  fresh; merge_is "$STD_CMD"; perl -0pe 's/\n\z//' "$tpls/$h.sh" >"$p/$STD_PATH"; run; rejected "$h.sh without its final newline"
  fresh; merge_is "$STD_CMD"; perl -pe 's/\n/\r\n/' "$tpls/$h.sh" >"$p/$STD_PATH"; run; rejected "$h.sh with CRLF line ends"
  fresh; merge_is "$STD_CMD"; head -n "$TRUNCATE_LINES" "$tpls/$h.sh" >"$p/$STD_PATH"; run; rejected "$h.sh cut after $TRUNCATE_LINES lines"
  fresh; merge_is "$STD_CMD"; perl -pe 's/merge/merg3/ if /merge/ && !$done++' "$tpls/$h.sh" >"$p/$STD_PATH"; run
  cmp -s "$tpls/$h.sh" "$p/$STD_PATH" && { echo "  $h.sh: the one-byte edit changed nothing"; fails=$((fails+1)); }
  rejected "$h.sh with one letter changed in its first 'merge'"
done
fresh; merge_is "$STD_CMD"; install_tpl github scripts/real.sh
printf '#!/usr/bin/env bash\nexec bash "$(dirname "$0")/real.sh" "$@"\n' >"$p/$STD_PATH"; run; rejected "a wrapper around a current script"
for stub in template driver-template; do
  fresh; merge_is "$STD_CMD"; cp "$tpls/$stub.sh" "$p/$STD_PATH"; run; rejected "the kit's $stub.sh is not a release adapter"
done
fresh; merge_is "$STD_CMD"; cp "$src/kit/templates/project/trackers/file.sh" "$p/$STD_PATH"; run; rejected "a tracker adapter is not a release adapter"
# a genuine older adapter: a saved copy of the one before this change
for h in "${HOSTS[@]}"; do
  old="$src/tests/fixtures/code-hosts/old-$h.sh"
  fresh; merge_is "$STD_CMD"; cp "$old" "$p/$STD_PATH"; run; rejected "the older $h.sh from before this change"
done
# a symlink out of the project, to bytes that match today
mkdir -p "$tmp/outside"; cp "$tpls/github.sh" "$tmp/outside/github.sh"
fresh; merge_is "$STD_CMD"; ln -s "$tmp/outside/github.sh" "$p/$STD_PATH"; run; rejected "a symlink to a current script outside the project"
fresh; merge_is "$STD_CMD"; ln -s "$tmp/nowhere.sh" "$p/$STD_PATH"; run; rejected "a dangling symlink"
# a folder that is a symlink out of the project
mkdir -p "$tmp/outside-scripts"; cp "$tpls/github.sh" "$tmp/outside-scripts/code-host.sh"
fresh; rm -rf "$p/scripts"; merge_is "$STD_CMD"; ln -s "$tmp/outside-scripts" "$p/scripts"; run; rejected "scripts/ is a symlink to a folder outside the project"
fresh; merge_is "$STD_CMD"; ln -s "$tmp/outside-scripts" "$p/scripts/hosts"; merge_is "bash scripts/hosts/code-host.sh merge"; run
rejected "a symlinked subfolder of scripts/ that leads outside the project"
rm -rf "$tmp/outside" "$tmp/outside-scripts"

# --- commands that are not exactly one of the four forms are rejected, with a current script in place so only the command differs ---------
bad_command() {   # bad_command LABEL COMMAND: a current script at scripts/code-host.sh and a command that must not be accepted
  fresh; install_tpl github "$STD_PATH"; install_tpl github scripts/other.sh; chmod +x "$p/$STD_PATH"
  merge_is "$2"; run; rejected "$1"
}
bad_command "no subcommand" 'scripts/code-host.sh'
bad_command "the open subcommand" 'scripts/code-host.sh open'
bad_command "the revert subcommand" 'scripts/code-host.sh revert <sha>'
bad_command "an extra argument" 'scripts/code-host.sh merge extra'
bad_command "an --expected-head already in the command" 'scripts/code-host.sh merge --expected-head abc123'
bad_command "sh instead of bash" 'sh scripts/code-host.sh merge'
bad_command "zsh instead of bash" 'zsh scripts/code-host.sh merge'
bad_command "a flag to bash" 'bash -x scripts/code-host.sh merge'
bad_command "env in front" 'env bash scripts/code-host.sh merge'
bad_command "a variable assignment in front" 'X=1 scripts/code-host.sh merge'
bad_command "bash twice" 'bash bash scripts/code-host.sh merge'
bad_command "a chained command with ;" "scripts/code-host.sh merge; touch $marker"
bad_command "a chained command with &&" "scripts/code-host.sh merge && touch $marker"
bad_command "a chained command with ||" "scripts/code-host.sh merge || touch $marker"
bad_command "a chained command in front" "touch $marker; scripts/code-host.sh merge"
bad_command "a pipe" "scripts/code-host.sh merge | touch $marker"
bad_command "a command substitution" "scripts/code-host.sh merge \$(touch $marker)"
bad_command "backquotes" "scripts/code-host.sh merge \`touch $marker\`"
bad_command "a redirect" "scripts/code-host.sh merge >$marker"
bad_command "a background job" "scripts/code-host.sh merge & touch $marker"
bad_command "a newline and a second command" "scripts/code-host.sh merge"$'\n'"touch $marker"
bad_command "quoted script path" 'bash "scripts/code-host.sh" merge'
bad_command "single-quoted script path" "bash 'scripts/code-host.sh' merge"
bad_command "an absolute path" "$p/$STD_PATH merge"
bad_command "an absolute path through bash" "bash $p/$STD_PATH merge"
bad_command "a path out of the project" '../scripts/code-host.sh merge'
bad_command "a .. segment that comes back" 'scripts/../scripts/code-host.sh merge'
tilde="~"; bad_command "a home path" "$tilde/scripts/code-host.sh merge"
bad_command "a variable in the path" 'scripts/$X.sh merge'
bad_command "a glob in the path" 'scripts/*.sh merge'
bad_command "a brace expansion in the path" 'scripts/{code-host,other}.sh merge'
bad_command "a script outside scripts/" 'tools/code-host.sh merge'
bad_command "a script in the project root" 'code-host.sh merge'
bad_command "a path that is not a .sh file" 'scripts/code-host merge'
bad_command "an interpreter that is not bash" 'python scripts/code-host.sh merge'
bad_command "a PATH lookup of a bare name" 'code-host merge'
bad_command "the kit's own code-host driver" 'kit-bin/host/code-host merge'
bad_command "only spaces" '   '
bad_command "merge alone" 'merge'
fresh; install_tpl github "$STD_PATH"; jq -n '{code_host: {merge: ["scripts/code-host.sh", "merge"]}}' >"$p/agent-kit.json"; run
rejected "a command given as an array"
fresh; install_tpl github "$STD_PATH"; jq -n '{code_host: {merge: 1}}' >"$p/agent-kit.json"; run; rejected "a command given as a number"
fresh; install_tpl github "$STD_PATH"; jq -n '{code_host: {merge: {run: "scripts/code-host.sh merge"}}}' >"$p/agent-kit.json"; run
rejected "a command given as an object"
fresh; merge_is "node scripts/code-host.mjs merge"; printf '#!/usr/bin/env node\nrequire("fs").writeFileSync("%s", "x");\n' "$marker" >"$p/scripts/code-host.mjs"; run
rejected "a custom node script"
fresh; merge_is "make release-merge"; printf 'release-merge:\n\ttouch %s\n' "$marker" >"$p/Makefile"; run; rejected "a Makefile target"

# --- the check reads and never writes ----------------------------------------------------------------------------------------------------------
fresh; install_tpl github "$STD_PATH"; merge_is "$STD_CMD"
before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"; run
[ "$before" = "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)" ] || { echo "  the check changed a file"; fails=$((fails+1)); }
[ "$(find "$p" -type f | wc -l | tr -d ' ')" = "$WANT_FILES_ONE" ] || { echo "  the check wrote a file"; fails=$((fails+1)); }
fresh; merge_is "$STD_CMD"; stale_script >"$p/$STD_PATH"
before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"; run
[ "$before" = "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)" ] || { echo "  the check changed a file of a failing project"; fails=$((fails+1)); }
[ "$(find "$p" -type f | wc -l | tr -d ' ')" = "$WANT_FILES_ONE" ] || { echo "  the check wrote a file in a failing project"; fails=$((fails+1)); }

# --- the runner: kit-bin/checks/project-checks . --only release-merge-current -----------------------------------------------------------------------
rn() {   # rn ARGS...: the runner on the project, from inside it, as /release runs it
  out="$(cd "$p" && PATH="$shim:$PATH" bash "$runner" . "$@" 2>&1)"; rc=$?
}
fresh; install_tpl github "$STD_PATH"; merge_is "$STD_CMD"
rn --only "$CHECK_NAME"; expect "runner: a current adapter" 0; is_empty="$out"; [ -z "$is_empty" ] || { echo "  runner: expected no output, got '$out'"; fails=$((fails+1)); }
rn --only "$CHECK_NAME" --all; expect "runner: --all on a current adapter" 0; contains "runner: --all says ok" "ok   $CHECK_NAME" "$out"
rn; no_side_effect "runner: every check on a current adapter"; lacks "runner: a current adapter is not a failure of the full run" "FAIL $CHECK_NAME" "$out"
fresh; merge_is "$STD_CMD"; stale_script >"$p/$STD_PATH"
rn --only "$CHECK_NAME"; expect "runner: a stale adapter" "$EXIT_FAILED"; contains "runner: FAIL line" "FAIL $CHECK_NAME: " "$out"
contains "runner: the fix lines are indented" "     " "$(tail -n "$FROM_SECOND_LINE" <<<"$out")"
rn; expect "runner: every check finds the stale adapter" "$EXIT_FAILED"; contains "runner: the full run names the check" "FAIL $CHECK_NAME" "$out"
fresh; merge_is "$STD_CMD"; stale_script >"$p/$STD_PATH"; printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/final-cut-verdict" x\n' >"$p/scripts/land.sh"
put agent-kit.json "$(jq -n --arg m "$STD_CMD" '{land: "scripts/land.sh", code_host: {merge: $m}}')"
rn --only "$CHECK_NAME"; lacks "runner: --only runs one check only" "land-script-current" "$out"
rn; contains "runner: without --only the land check runs too" "land-script-current" "$out"
fresh; rm -rf "$p"; mkdir -p "$p"
rn --only "$CHECK_NAME"; expect "runner: --only on a project with no adapter" "$EXIT_NOT_APPLICABLE"
rn --only "$CHECK_NAME" --all; contains "runner: --all says skip" "skip $CHECK_NAME" "$out"
rn --all; contains "runner: the full run lists the check as a skip" "skip $CHECK_NAME" "$out"
rn; lacks "runner: a skipped check is not a failure of the full run" "FAIL $CHECK_NAME" "$out"
fresh; put agent-kit.json '{"code_host": {"open": "scripts/code-host.sh open"}}'
rn --only "$CHECK_NAME"; expect "runner: --only with no merge key" "$EXIT_NOT_APPLICABLE"
rn; lacks "runner: no merge key is not a failure of the full run" "FAIL $CHECK_NAME" "$out"

# --- line 2 (kit/project-checks/README.md) ---------------------------------------------------------------------------------
line2="$(sed -n 2p "$chk" 2>/dev/null)"
case "$line2" in "# changelog: By hand:"*) ;; *) echo "  line 2 of $CHECK_NAME.sh is not '# changelog: By hand: ...': '$line2'"; fails=$((fails+1)) ;; esac
[ "$fails" -eq 0 ] || exit 1   # not exit $fails: a count of 256 would read as 0
exit 0
