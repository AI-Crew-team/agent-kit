#!/usr/bin/env bash
# Reads its commands with push-guard/shell-reader.pl, runs under push-guard/guard.sh, asks kit/bin/stages/scratch-clean whether
# a path is a temp one, and kit/bin/landing/worktree-guard.sh whether a worktree is finished.
# Tests for the temp-rm hook: a PreToolUse hook on Bash that refuses every recursive rm, however its options are written.
# When every target is a temp path or a finished worktree, the refusal names the command to run instead; else it says to
# list the paths and ask the owner. A command that runs no recursive rm gets no answer. Fixtures lie under a made-up TMPDIR;
# what must be outside temp lies under /var/tmp, which is no temp root. No test runs the commands it judges.
# Exit code = failures.
# shellcheck disable=SC2016
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd -P)"
kit="$(cd "$here/../.." && pwd)"
hook="$here/run.sh"
readonly OUTSIDE_PARENT=/var/tmp
readonly MARK='temp-rm: '
readonly PLAIN_MARK='ask the owner to run it'
readonly SURE=sure UNCLEAR=unclear
readonly BROKE_MARK='refused unchecked'
readonly SLOW_STUB_S=30 SHORT_DEADLINE_S=1 EXIT_STUB_CRASH=70
tmp="$(cd "$(mktemp -d)" && pwd -P)"
out_root="$(cd "$(mktemp -d "$OUTSIDE_PARENT/recursive-delete-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp" "$out_root"' EXIT
export TMPDIR="$tmp/temp" HOME="$out_root/home" AGENT_KIT_HELD="$tmp/held"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$TMPDIR" "$HOME"
unset AGENT_KIT_TEMP_RM AGENT_KIT_GUARD_DEADLINE
failures="$tmp/failures"; : >"$failures"
fail() { echo "  $*"; echo x >>"$failures"; }   # a file, because the tables run beside the rest
[ -f "$hook" ] || fail "the hook does not exist: $hook"

t="$TMPDIR"; sc="$kit/bin/stages/scratch-clean"; sweep="$kit/bin/landing/sweep"
mkdir -p "$t/a/sub" "$t/b" "$t/sp ace's" "$t/claude-1/p/x/scratchpad/s" "$t/claude-1/p/x/tasks"
proj="$out_root/project"; mkdir -p "$proj/src"; echo x >"$proj/src/f"
ln -s "$proj" "$t/out-link"

# answer COMMAND [CWD] [HOOK]: the hook's whole output.
answer() {
  local input out rc
  input="$(jq -nc --arg cmd "$1" --arg d "${2-$proj}" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $d, tool_input: {command: $cmd}}')"
  out="$(bash "${3:-$hook}" <<<"$input" 2>/dev/null)"; rc=$?
  [ "$rc" = 0 ] || echo "exit $rc"
  printf '%s' "$out"
}
# told COMMAND [CWD]: the reason of the deny; nothing when the hook says nothing.
told() {
  local out; out="$(answer "$@")"
  [ -z "$out" ] && return 0
  jq -r 'select(.hookSpecificOutput.permissionDecision == "deny") | .hookSpecificOutput.permissionDecisionReason' <<<"$out" 2>/dev/null || printf '%s' "$out"
}
# says COMMAND WANT-COMMAND-LINE [CWD]: a deny whose second line is exactly WANT-COMMAND-LINE.
says() {
  local why line
  why="$(told "$1" "${3-$proj}")"
  [ "${why#"$MARK"}" != "$why" ] || { fail "want a deny for: $1 (got '$why')"; return 0; }
  line="$(sed -n 2p <<<"$why")"
  [ "$line" = "$2" ] || fail "for: $1: want command [$2], got [$line]"
}
# refused COMMAND [CWD] [HOOK]: a deny that names no exact command: list the paths, ask the owner.
refused() {
  local why; why="$(told "$@")"
  case "$why" in "$MARK"*"$PLAIN_MARK"*) ;; *) fail "want a plain refusal for: $1 (got '$why')" ;; esac
}
# reads VERDICT COMMAND: what the reader alone makes of COMMAND: sure, unclear or nothing. The hook refuses the first two and
# is silent on nothing, so a table asks the whole hook once for each row and the reader for the rest, which starts one program.
reads() {
  local got; got="$(TR_CMD="$2" TR_CWD="$proj" perl "$here/targets.pl")"
  [ "${got%%$'\n'*}" = "$1" ] || fail "the reader: want '$1' for: $2 (got '$got')"
}
unchecked() {   # unchecked COMMAND [CWD] [HOOK]: a deny because the check did not finish.
  local why; why="$(told "$@")"
  case "$why" in "$MARK"*"$BROKE_MARK"*) ;; *) fail "want an unchecked refusal for: $1 (got '$why')" ;; esac
}
silent() {   # silent COMMAND [CWD] [HOOK]
  local got; got="$(answer "$@")"
  [ -z "$got" ] || fail "want silence for: $1 (got '$got')"
}

# --- Speaks, with the exact command. ---
says "rm -rf $t/a" "$sc $t/a"
says "rm -rf $t/claude-1/p/x/scratchpad/s" "$sc $t/claude-1/p/x/scratchpad/s"
says "rm -rf $t/a $t/b" "$sc $t/a $t/b"
says "rm -rf \"$t/sp ace's\"" "$sc '$t/sp ace'\\''s'"
says "rm -rf $t/none/such" "$sc $t/none/such"
says "rm -rf a b" "$sc $t/a $t/b" "$t"
says "cd $t && rm -rf a" "$sc $t/a"
says "cd $t/a; rm -rf sub" "$sc $t/a/sub"
says "echo x && rm -rf $t/a" "$sc $t/a"
says "rm -f $t/b/one && rm -rf $t/a" "$sc $t/a"
says "rm -rf $t/a && rm -rf $t/b" "$sc $t/a $t/b"
says "bash -c 'rm -rf $t/a'" "$sc $t/a"
says "bash -c 'cd $t && rm -rf a'" "$sc $t/a"
says "eval rm -rf $t/a" "$sc $t/a"
says $'bash <<\'END\'\nrm -rf '"$t/a"$'\nEND' "$sc $t/a"
says "env X=1 rm -rf $t/a" "$sc $t/a"
says "command rm -rf $t/a" "$sc $t/a"
says "if true; then rm -rf $t/a; fi" "$sc $t/a"
says "rm -fr $t/a" "$sc $t/a"
says "rm -r $t/a" "$sc $t/a"
says "rm -R $t/a" "$sc $t/a"
says "rm -Rf $t/a" "$sc $t/a"
says "rm -r -f $t/a" "$sc $t/a"
says "rm -f -r $t/a" "$sc $t/a"
says "rm --recursive $t/a" "$sc $t/a"
says "rm -rf -- $t/a" "$sc $t/a"
says 'rm -rf "$TMPDIR/a"' "$sc $t/a"
says 'rm -rf $TMPDIR/a' "$sc $t/a"
says 'rm -rf "${TMPDIR}/a"' "$sc $t/a"
# A folder the command itself writes out in a variable, once, before the rm.
says "d=$t/a; rm -rf \"\$d\"" "$sc $t/a"
says "d=$t/a; wc -l \"\$d/f\" && rm -rf \"\$d\"" "$sc $t/a"
says "d=$t/a && rm -rf \$d/sub \${d}/x" "$sc $t/a/sub $t/a/x"
says "d='$t/sp ace'; rm -rf \"\$d\"" "$sc '$t/sp ace'"
says "/bin/rm -rf $t/a" "$sc $t/a"
says "\\rm -rf $t/a" "$sc $t/a"
contains_why="$(told "rm -rf $t/a && echo done")"
for want in "not the owner's no" "without asking the owner" "without the rm" "cannot tell whose"; do
  case "$contains_why" in *"$want"*) ;; *) fail "the reason lacks '$want': $contains_why" ;; esac
done
# The answer is a deny, never allow or ask.
[ "$(jq -r '.hookSpecificOutput | .hookEventName + " " + .permissionDecision' <<<"$(answer "rm -rf $t/a")")" = "PreToolUse deny" ] || fail "not a PreToolUse deny"

# --- The printed command really removes the folder. ---
mkdir -p "$t/gone/deep"
why="$(told "rm -rf $t/gone")"; run_it="$(sed -n 2p <<<"$why")"
[ -n "$run_it" ] && bash -c "$run_it" >/dev/null 2>&1 && [ ! -e "$t/gone" ] || fail "the printed command did not remove the folder: $run_it"
mkdir -p "$t/o'n e"
run_it="$(sed -n 2p <<<"$(told "rm -rf \"$t/o'n e\"")")"
[ -n "$run_it" ] && bash -c "$run_it" >/dev/null 2>&1 && [ ! -e "$t/o'n e" ] || fail "the quoted command did not remove the folder: $run_it"

# --- Every spelling of the options, on each kind of target. ---
# Numbers inside the judged commands: a timeout, a count of parallel runs or tries, a number of lines, a time stamp.
readonly WRAP_TIMEOUT_S=5 WRAP_PARALLEL=4 WRAP_TRIES=3 WRAP_FUNCTION_TIMEOUT_S=30 WRAP_LINES=5 WRAP_EPOCH_S=5
readonly TEMP_TARGET="$t/a" REAL_TARGET="$proj/src"
readonly -a SPELLINGS=(
  'rm -r TARGET' 'rm -R TARGET' 'rm -rf TARGET' 'rm -fr TARGET' 'rm -Rf TARGET' 'rm -fR TARGET' 'rm -vrf TARGET' 'rm -vfR TARGET' 'rm -dr TARGET' 'rm -Ivr TARGET'
  'rm -f -r TARGET' 'rm -v -f -R TARGET' 'rm --recursive TARGET' 'rm --force --recursive TARGET' 'rm --recursive --force TARGET' 'rm --rec TARGET'
  'rm --r TARGET' 'rm -f --recurs TARGET' 'rm TARGET -rf' 'rm TARGET -r' 'rm -f TARGET -R' 'rm TARGET --recursive' 'rm -rf -- TARGET' 'rm -r -f -- TARGET'
  '\rm -rf TARGET' '"rm" -vrf TARGET' "r''m -fR TARGET" "\$'rm' TARGET -rf" '/bin/rm -fR TARGET' '/usr/bin/rm TARGET -r' 'grm -vrf TARGET' 'RM -rf TARGET'
  'command rm -vrf TARGET' 'env rm -fR TARGET' 'env X=1 rm TARGET -rf' 'env - rm -vrf TARGET' 'X=1 rm -vrf TARGET' 'exec rm -vrf TARGET' 'nohup rm TARGET -r' 'busybox rm -vrf TARGET' "timeout $WRAP_TIMEOUT_S rm -vrf TARGET"
  'cd / && rm -vrf TARGET' 'true; rm TARGET -rf' 'false || rm --rec TARGET' '(rm -vrf TARGET)' '{ rm -vrf TARGET; }' 'if true; then rm -vrf TARGET; fi'
  'function f { rm -vrf TARGET; }; f' 'f() { rm TARGET -rf; }; f' '! rm -vrf TARGET' 'true | rm -vrf TARGET' 'x=$(rm -vrf TARGET)' 'echo `rm -vrf TARGET`'
  "bash -c 'rm -vrf TARGET'" "bash -lc 'rm TARGET -rf'" "bash -euo pipefail -c 'rm -vrf TARGET'" "bash -O extglob -c 'rm -vrf TARGET'" "sh -c -e 'rm -vrf TARGET'"
  "bash -c 'bash -c \"rm -vrf TARGET\"'" 'eval rm -vrf TARGET' 'eval "rm TARGET -rf"' "env -S 'rm -vrf TARGET'" "trap 'rm -vrf TARGET' EXIT"
  $'bash <<\'END\'\nrm -vrf TARGET\nEND' $'bash -s x <<\'END\'\nrm TARGET -rf\nEND' 'bash <<<"rm -vrf TARGET"' $'true\nrm -vrf TARGET'
  $'rm \\\n  -vrf \\\n  TARGET'
)
# A spelling where the hook knows the rm and not its targets, or an rm that another program runs: no exact command.
readonly -a UNCERTAIN_SPELLINGS=(
  'sudo rm -vrf TARGET' 'sudo -nu root rm -vrf TARGET' 'doas rm TARGET -rf' "sudo bash -c 'rm -vrf TARGET'" 'echo TARGET | xargs rm -r' 'echo TARGET | xargs -0 rm -vrf'
  'echo TARGET | xargs -0I {} rm -rf {}' 'echo TARGET | xargs -i rm -rf {}' 'echo TARGET | xargs --max-args 1 rm -rf' "echo TARGET | xargs -n1 -P $WRAP_PARALLEL rm -fR"
  "echo TARGET | xargs -I{} sh -c 'rm -vrf {}'" "echo TARGET | xargs sh -c 'rm -vrf \"\$@\"' _"
  'echo "rm -vrf TARGET" | bash' "printf 'cd /\\nrm -vrf %s' TARGET | sh" $'cat <<\'END\' | bash\nrm -vrf TARGET\nEND'
  "parallel rm -vrf ::: TARGET" "parallel -j 4 'rm -vrf {}' ::: TARGET" "su root -c 'rm -vrf TARGET'" "su -c 'rm -vrf TARGET'"
  'F=-rf; rm $F TARGET' 'F=rf; rm -$F TARGET' 'F="-f -r"; rm $F TARGET' 'F=(-f -r); rm "${F[@]}" TARGET' 'R=rm; $R -rf TARGET' 'C="rm -vrf TARGET"; $C' '$SUDO rm -vrf TARGET' 'SUDO=$([ "$(id -u)" -eq 0 ] || echo sudo); $SUDO rm -vrf TARGET'
  $'SUDO=$([ $(id -u) -ne 0 ] && echo sudo)\n$SUDO rm -vrf TARGET' 'SUDO="$([ "$(id -u)" = 0 ] || echo sudo)"; $SUDO rm -vrf TARGET'
  '"${SUDO[@]}" rm -vrf TARGET' 'run() { eval "$1"; }; run "rm -vrf TARGET"' 'run() { bash -c "$1"; }; run "rm TARGET -rf"'
  "runuser -l foo -c 'rm -vrf TARGET'" "su -l foo --command='rm -vrf TARGET'"
  'SUDO=`which sudo`; $SUDO rm -vrf TARGET' '`which rm` -vrf TARGET' 'export SUDO=; $SUDO rm -vrf TARGET' 'rm ${F:--rf} TARGET'
  'C=(rm -vrf TARGET); "${C[@]}"' 'function run { "$@"; }; run rm -vrf TARGET' 'run() { if ! "$@"; then exit 1; fi; }; run rm -vrf TARGET'
  'run() { timeout '"$WRAP_FUNCTION_TIMEOUT_S"' "$@"; }; run rm TARGET -rf' 'retry() { n=$1; shift; "$@"; }; retry '"$WRAP_TRIES"' rm -vrf TARGET' 'run() { eval "$*"; }; run "rm -vrf TARGET"'
  $'s="$(cat <<\'END\'\nrm -vrf TARGET\nEND\n)"; bash -c "$s"' 'runuser -u foo -- rm -vrf TARGET' 'gosu foo rm -vrf TARGET'
  '${SUDO:-} rm TARGET -rf' 'SUDO=; $SUDO rm -vrf TARGET'
  'S=$(command -v sudo); $S rm -vrf TARGET' "su - foo -c 'rm -vrf TARGET'" "sudo su - foo -lc 'rm -vrf TARGET'"
  'run() { echo "+ $*"; "$@"; }; run rm -vrf TARGET' $'bash -c "$(cat <<\'END\'\nrm -vrf TARGET\nEND\n)"'
  '$(which rm) -vrf TARGET' '"$(command -v rm)" TARGET -r'
  'C="rm -vrf TARGET"; eval "$C"' 'C="rm -vrf TARGET"; bash -c "$C"' 'rm -{r,f} TARGET' 'rm {-r,-f} TARGET' 'rm -r{f,v} TARGET'
  "bash -c 'rm -vrf \"\$1\"' _ TARGET"
)
# The tables run beside the rest of the suite: they only read the fixtures.
spelling_table() {
  local spelling
  for spelling in "${SPELLINGS[@]}"; do
    says "${spelling//TARGET/$TEMP_TARGET}" "$sc $TEMP_TARGET"
    refused "${spelling//TARGET/$REAL_TARGET}"
    reads "$SURE" "${spelling//TARGET/$TEMP_TARGET $REAL_TARGET}"
    # A trap whose target cannot be read is let through: agents write them for folders from mktemp.
    case "$spelling" in trap*) reads "" "trap 'rm -vrf \"\$tmp\"' EXIT" ;; *) reads "$UNCLEAR" "${spelling//TARGET/\$unknown}" ;; esac
  done
}
uncertain_table() {
  local spelling target
  for spelling in "${UNCERTAIN_SPELLINGS[@]}"; do
    refused "${spelling//TARGET/$REAL_TARGET}"
    for target in "$TEMP_TARGET" "$TEMP_TARGET $REAL_TARGET" '$unknown'; do reads "$UNCLEAR" "${spelling//TARGET/$target}"; done
  done
}
# beside FUNCTION: a table beside the rest. Its mark says that it came to its end.
tables=()
beside() { ( "$1"; : >"$tmp/$1.done" ) & tables+=("$!:$1"); }
beside spelling_table
beside uncertain_table
# A trap: a path the command itself sets, or one that stands there, is refused; a folder from mktemp is let through.
refused "OUT=$REAL_TARGET; trap 'rm -rf \"\$OUT\"' EXIT; make"
refused "OUT=$REAL_TARGET; trap \"rm -rf \$OUT\" EXIT; make"
refused "trap 'rm -rf \"\$OUT\"' EXIT; OUT=$REAL_TARGET; make"
refused "trap 'rm -rf $REAL_TARGET \"\$tmp\"' EXIT"
refused "trap 'sudo rm -rf $REAL_TARGET' EXIT"
refused "trap 'rm -rf $REAL_TARGET/*' EXIT"
refused "ROOT=$proj; OUT=\"\$ROOT/src\"; trap 'rm -rf \"\$OUT\"' EXIT"
refused "OUT=\"\$PWD/build\"; trap 'rm -rf \"\$OUT\"' EXIT"
refused "OUT=\"\$(pwd)/build\"; trap 'rm -rf \"\$OUT\"' EXIT"
refused "OUT=\"\$(git rev-parse --show-toplevel)/build\"; trap 'rm -rf \"\$OUT\"' EXIT"
refused "D=\"\$(cd \"\$(dirname \"\$0\")\" && pwd)\"; trap 'rm -rf \"\$D/build\"' EXIT"
refused "trap 'rm -rf \"\${PWD}/dist\"' EXIT"
refused "OUT=$REAL_TARGET; trap 'rm -rf \"\${OUT:?}\"' EXIT"
says "OUT=$TEMP_TARGET; trap 'rm -rf \"\$OUT\"' EXIT; make" "$sc $TEMP_TARGET"
# One spelling on a real path takes the exact command away from another on a temp path.
refused "rm -rf $t/a && rm -vrf $proj"
refused "rm -rf $t/a; rm $proj -rf"
# The refusal of a real path names it, and no scratch-clean command with it.
why="$(told "rm -vrf $REAL_TARGET")"
case "$why" in *"$REAL_TARGET"*) ;; *) fail "the refusal does not name the path: $why" ;; esac
case "$why" in *"scratch-clean $REAL_TARGET"*) fail "the refusal offers scratch-clean for a real path: $why" ;; esac

# --- Harmless: no answer. ---
readonly -a HARMLESS=(
  'rm file' 'rm -f file' 'rm -fv file' 'rm -i file' 'rm -d dir' 'rm --force file' 'rm --one-file-system file' 'rm -- -r' 'rm -- -rf' 'rm -f -- --recursive'
  'rm "$file"' 'rm -f $files' 'rm -f "$tmp"/*.log' 'rm notes-r.txt' 'rm "my -r file"' 'rm -f readme-rf' 'rm -f {readme,report}.txt' 'rm *'
  'f=/var/x; rm -f "$f"' 'rm -f a && ls -r .' 'rm a; grep -rn rm .' 'rm a | sort -r' 'rm -f a # rm -rf b' 'rmdir -p a/b' 'rm --help' 'sudo rm file' 'ls | xargs rm -f'
  'git rm -r --cached x' 'git rm -rf x' 'sudo git rm -r x' 'ls | xargs git rm -r --cached' 'ls | xargs -0 git rm -r' 'G=git; $G rm -r x'
  'npm rm x' 'npm rm -r x' 'pnpm rm -r x' 'yarn rm x' 'docker rm -f x' 'docker run --rm -it x' 'docker compose rm -rf x' 'docker volume rm -r x' 'aws s3 rm --recursive s3://b/x'
  "git commit -m 'rm -rf build'" 'git commit -m "fix: refuse rm -vrf x; rm x -rf"' $'git commit -F - <<\'END\'\nrm -rf x\nEND'
  $'git commit -m "$(cat <<\'END\'\nfix: stop rm -rf x\n\nrm x -rf got through\nEND\n)"' $'cat >x.sh <<\'END\'\nrm -rf "$tmp"\nEND' $'cat <<END\nrm -vrf x\nEND'
  "grep -rn 'rm -rf' ." 'grep -rE "rm -r|rm x -rf" .' "rg 'rm\\s+-rf'" "sed -n '/rm -rf/p' x" "awk '/rm -r/ {print}' x" "echo 'rm -rf x'" 'echo rm -rf x' "printf 'rm -rf x'"
  'rm -f $(grep -rl TODO tmp)' 'rm $(ls -tr | head -n '"$WRAP_LINES"')' 'rm -f $(find . -name "*.orig" -print)' 'rm -f "/tmp/x-$(date -r '"$WRAP_EPOCH_S"').log"' 'rm -f `ls -tr`'
  'f="Report -r.pdf"; rm "$f"' 'name="x -redux"; rm -f "/tmp/$name.txt"' 'o="-tr"; rm -f $(ls $o)' 'f=$(ls -tr); rm -f $f'
  '$(which docker) rm -rf x' 'D=$(command -v docker); $D rm -rf x' '${DOCKER:-docker} rm -rf x' 'run() { "$@"; }; run git rm -r x' 'log() { echo "$@"; }; log rm -rf x'
  "tmp=\$(mktemp -d); trap 'rm -rf \"\$tmp\"' EXIT; ls" 'tmp=$(mktemp -d); trap "rm -rf $tmp" EXIT; ls' "tmp=\$(mktemp -d); trap \"rm -rf '\$tmp'\" EXIT; ls"
  "tmp=; trap 'rm -rf \"\$tmp\"' EXIT; tmp=\$(mktemp -d)" "trap 'rm -rf \"\${tmp:?}\"' EXIT"
  "dir=\$(mktemp -d); trap 'rm -rf \"\$dir\"' EXIT; pnpm --dir=web build" "out=\$(mktemp -d); trap 'rm -rf \"\$out\"' EXIT; npx tsc --out=dist"
  "d=\$(mktemp -d); trap 'rm -rf \"\$d\"' EXIT; python3 -c \"import json; d=json.load(open('x')); print(d)\"" "t=\$(mktemp -d); trap 'rm -rf \"\$t\"' EXIT; curl -s 'http://x/a?t=5&b=1'"
  $'tmp=$(mktemp -d); trap \'rm -rf "$tmp"\' EXIT; cat >x <<END\ntmp=foo\nEND' "tmp=\`mktemp -d\`; trap 'rm -rf \"\$tmp\"' EXIT; ls"
  "tmp=\$(mktemp -d); w=\"\$tmp/w\"; trap 'rm -rf \"\$w\"' EXIT" "tmp=\"\${TMPDIR:-/tmp}/x.\$\$\"; trap 'rm -rf \"\$tmp\"' EXIT"
  'PM=$([ -f yarn.lock ] && echo yarn || echo npm); $PM rm -r x' "tmp=\"\$(cd \"\$(mktemp -d)\" && pwd -P)\"; trap 'rm -rf \"\$tmp\"' EXIT"
  "tmp=\$(mktemp -d); tmp=\$(cd \"\$tmp\" && pwd -P); trap 'rm -rf \"\$tmp\"' EXIT"
  "dirs=(); trap 'rm -rf \"\${dirs[@]}\"' EXIT; dirs+=(\"\$(mktemp -d)\")" 'files=("Report -r.pdf" "b.pdf"); rm "${files[@]}"' 'function log { echo "$@"; }; log rm -rf x'
  "jq -n --arg c 'rm -rf x' '\$c'" 'which rm' 'command -v rm' 'man rm' 'type rm' 'ls -r rm' "x='rm -rf y'" "x='rm -rf y'; echo \"\$x\"" "trap 'rm -f x' EXIT"
  'if [[ $x =~ ^(rm -rf)$ ]]; then echo y; fi' "case rm in rm) echo -r;; esac" 'for f in rm -rf; do echo $f; done' "bash -n -c 'echo rm -r'" 'bash x.sh rm -r'
  "ssh host 'rm -rf /srv/x'" "python3 -c 'print(\"rm -rf\")'" 'npm run format -r' 'tar -xf rm.tar -r' "bash tests/run.sh hooks/temp-rm" "$sc $t/a"
)
harmless_table() { local command; for command in "${HARMLESS[@]}"; do reads "" "$command"; done; }
beside harmless_table

# --- Refused without an exact command: a real path, a mix, or a target that is not certain. ---
refused "rm -rf $proj"
refused "rm -rf src" "$proj"
refused 'rm -rf "$HOME"'
refused "rm -rf ~"
refused "rm -rf ~/x"
refused "rm -rf ~other/x"
refused "rm -rf /"
refused "rm -rf /tmp"
refused "rm -rf $t"
refused "rm -rf $t/"
refused "rm -rf $t/."
refused "rm -rf ." "$t/a"
refused "rm -rf $t/out-link"
refused "rm -rf $t/out-link/src"
refused "rm -rf $t/a/../../../..$proj"
up="$(sed 's|/[^/]*|/..|g' <<<"$t")"   # one .. for each folder of the temp path
refused "rm -rf $t$up$out_root/outside"
refused "rm -rf $t/a $proj"
refused "rm -rf $t/a && rm -rf $proj"
refused "rm -rf $t/claude-1/p/x/tasks"

# Not certain.
refused "rm -rf $t/\$X"
refused 'rm -rf "$X"'
refused "rm \$FLAGS $t/a; rm -rf $t/b"
refused "d=$proj; rm -rf \"\$d\""
refused "d=$t/a; d=$proj; rm -rf \"\$d\""
refused "d=$t/a; rm -rf \"\$d\" $proj"
refused "d=$t/a; rm -rf \"\$d\$X\""
refused "d=$t/a; rm -rf \"\$d/../../../../../..$proj\""
refused "d=$t/out-link; rm -rf \$d"
refused "d=$t; rm -rf \$d"
refused "d=$t/\$X; rm -rf \$d"
refused "d=\$(mktemp -d); rm -rf \$d"
refused "d='$t/sp ace'; rm -rf \$d"
refused "d='$t/*'; rm -rf \$d"
refused "d=~/x; rm -rf \$d"
refused "d=a; rm -rf \$d" "$t"
refused "d=$t/a rm -rf \$d"
refused "rm -rf \$d; d=$t/a"
refused "d=$t/a; read d; rm -rf \$d"
refused "d=$t/a; read -r d <list; rm -rf \$d"
refused "d=$t/a; for d in $proj; do rm -rf \$d; done"
refused "(d=$t/a); rm -rf \$d"
refused "true || d=$t/a; rm -rf \$d"
refused "if false; then d=$t/a; fi; rm -rf \$d"
refused "d=$t/a; eval \"\$Y\"; rm -rf \$d"
refused "d=$t/a; . ./env; rm -rf \$d"
refused "d=$t/a; source env; rm -rf \$d"
refused "d=$t/a; bash -c 'rm -rf \$d'"
refused "d=$t/a; printf -v d %s $proj; rm -rf \$d"
refused "d=$t/a; rm -rf \${d%/*}"
refused "d=$t/a; rm -rf \${d:-$proj}"
refused "rm -rf \$(cat list)"
refused "rm -rf $t/\`id\`"
refused 'rm -rf "$TMPDIR/`id`"'
refused 'rm -rf "$TMPDIR/$(id)"'
refused 'rm -rf "$TMPDIR/$X"'
refused 'rm -rf "$TMPDIR"'
refused "rm -rf $t/*"
refused "rm -rf '$t/*'"
refused "rm -rf $t/{a,b}"
refused "rm -rf $t/a?"
refused $'rm -rf "'"$t/a"$'\nb"'
refused 'rm -rf ""'
refused "rm -rf"
refused 'TMPDIR=/srv; rm -rf "$TMPDIR/a"'
refused 'export TMPDIR=/srv && rm -rf "$TMPDIR/a"'
refused "HOME=$proj; rm -rf \$HOME/src; rm -rf $t/a"
refused "cd \"\$X\" && rm -rf y" "$t"
refused "cd .. && rm -rf y" "$t/a/sub"
refused "cd && rm -rf y" "$t"
refused "pushd $t && rm -rf a"
refused "(cd $t); rm -rf a" "$t"
refused "cd $t || rm -rf a" "$t"
refused "cd $t & rm -rf a" "$t"
refused "rm -rf a" ""
refused "rm -rf a" "relative/dir"
refused "sudo rm -rf $t/a"
refused "doas rm -rf $t/a"
refused "sudo bash -c 'rm -rf $t/a'"
refused "ls | xargs rm -rf"
refused "xargs rm -rf $t/a"
refused "env -C $t rm -rf a"
refused "find $proj -exec rm -rf {} + ; rm -rf $t/a"
refused "ssh host rm -rf /srv/x; rm -rf $t/a"
refused "ssh host 'rm -rf /srv/x'; rm -rf $t/a"
refused "docker run img /bin/rm -rf /srv; rm -rf $t/a"
refused $'python3 <<\'END\'\nimport os; os.system("rm -rf /srv")\nEND\nrm -rf '"$t/a"
refused "bash -c \"rm -rf \$X\"; rm -rf $t/a"
refused "eval \"\$X\"; rm -rf $t/a"

# --- No recursive rm that this hook judges. ---
silent "find $t/a -exec rm -rf {} +"
silent "echo 'rm -rf $t/a'"
silent "git commit -m 'rm -rf $t/a'"
silent "echo rm"
silent "grep -r rm $t"
silent "rm $t/a/file"
silent "rm -f $t/a/file"
silent "ls $t"

# --- Worktrees: a finished one in a session folder gets the sweep command. ---
git_() { git -c user.name=t -c user.email=t@example.com "$@"; }
repo="$out_root/repo"; git init -q -b main "$repo"; git_ -C "$repo" commit -q --allow-empty -m one
git -C "$repo" worktree add -q -b "done" "$repo/.worktrees/done" 2>/dev/null
git -C "$repo" worktree add -q -b dirty "$repo/.worktrees/dirty" 2>/dev/null; echo x >"$repo/.worktrees/dirty/new"
git -C "$repo" worktree add -q -b locked "$repo/.worktrees/locked" 2>/dev/null; git -C "$repo" worktree lock "$repo/.worktrees/locked"
git -C "$repo" worktree add -q -b elsewhere "$out_root/elsewhere" 2>/dev/null
says "rm -rf $repo/.worktrees/done" "cd $repo && $sweep --landed"
says "rm -rf .worktrees/done" "cd $repo && $sweep --landed" "$repo"
why="$(told "rm -rf $repo/.worktrees/done")"
case "$why" in *"if it stays, leave it"*) ;; *) fail "the worktree reason lacks what to do when it stays: $why" ;; esac
both="$(told "rm -rf $t/a $repo/.worktrees/done")"
[ "$(sed -n 2p <<<"$both")" = "$sc $t/a" ] && [ "$(sed -n 3p <<<"$both")" = "cd $repo && $sweep --landed" ] || fail "temp and worktree: $both"
refused "rm -rf $repo/.worktrees/dirty"
refused "rm -rf $repo/.worktrees/locked"
refused "rm -rf $out_root/elsewhere"
refused "rm -rf $repo"
refused "rm -rf $repo/.worktrees"
refused "rm -rf $repo/.worktrees/none"

# --- Failures and switches. A check that breaks off refuses; what cannot run here at all leaves it to the deny list. ---
AGENT_KIT_TEMP_RM=off silent "rm -rf $t/a"
[ -z "$(printf 'not json rm -rf' | bash "$hook" 2>/dev/null)" ] || fail "bad JSON: output"
[ -z "$(jq -nc --arg c "rm -rf $t/a" '{tool_name: "Read", cwd: "/", tool_input: {command: $c}}' | bash "$hook" 2>/dev/null)" ] || fail "another tool: output"

# A copy of the parts the hook uses, to break one at a time.
copy_kit() {   # copy_kit NAME: prints the hook of the copy
  local k="$tmp/kits/$1"
  mkdir -p "$k/hooks" "$k/bin"
  cp -R "$kit/hooks/temp-rm" "$kit/hooks/push-guard" "$k/hooks/"
  cp -R "$kit/bin/stages" "$kit/bin/landing" "$k/bin/"
  echo "$k/hooks/temp-rm/run.sh"
}
h="$(copy_kit whole)"
case "$(answer "rm -rf $t/a" "$proj" "$h")" in *"$tmp/kits/whole/bin/stages/scratch-clean $t/a"*) ;; *) fail "the copy does not speak" ;; esac
h="$(copy_kit no-clean)"; rm "$tmp/kits/no-clean/bin/stages/scratch-clean"; refused "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit crash-clean)"; printf '#!/bin/sh\nexit %s\n' "$EXIT_STUB_CRASH" >"$tmp/kits/crash-clean/bin/stages/scratch-clean"; refused "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit no-reader)"; rm "$tmp/kits/no-reader/hooks/temp-rm/targets.pl"; unchecked "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit slow)"; printf '#!/bin/sh\nsleep %s\n' "$SLOW_STUB_S" >"$tmp/kits/slow/bin/stages/scratch-clean"
silent "npm run format" "$proj" "$h"
AGENT_KIT_GUARD_DEADLINE="$SHORT_DEADLINE_S" unchecked "rm -rf $t/a" "$proj" "$h"
# No perl: a PATH with the other programs only.
bin="$tmp/no-perl"; mkdir -p "$bin"
for p in bash sh env jq sed cat dirname basename git awk mktemp rm; do ln -sf "$(command -v "$p")" "$bin/$p"; done
if ! PATH="$bin" command -v perl >/dev/null 2>&1 && [ ! -x /usr/local/bin/perl ] && [ ! -x /opt/homebrew/bin/perl ]; then
  PATH="$bin" silent "rm -rf $t/a"
fi

for table in "${tables[@]}"; do
  wait "${table%%:*}"
  [ -e "$tmp/${table#*:}.done" ] || fail "${table#*:} stopped before its end"
done
fails="$(wc -l <"$failures")" || exit 1
[ "$fails" -eq 0 ] && echo "temp-rm: all tests pass"
exit "$((fails > 0))"
