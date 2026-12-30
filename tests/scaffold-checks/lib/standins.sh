# shellcheck shell=bash
# Stand-ins for the tools the checks run, put first on PATH for one call: each fails or is killed for the run it names and
# hands every other run to the real tool. Also: PATH without a tool, and cases run at the same time.
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# the real tools, asked for before HOME moves to a temporary folder
real_node="$(node -p process.execPath)"
real_python="$(python3 -c 'import sys; print(sys.executable)')"
real_go_root="$(go env GOROOT 2>/dev/null)" || real_go_root=""
[ -x "$real_go_root/bin/go" ] || { echo "  go is not available"; exit 1; }
real_go_cache="$(go env GOCACHE)"

# shellcheck source=tests/scaffold-checks/lib/adapt.sh
source "$(dirname "${BASH_SOURCE[0]}")/adapt.sh"
export GOCACHE="$real_go_cache" GOTOOLCHAIN=local GOPROXY=off
unset GOFLAGS GOWORK
# a suite may have sourced it already, and its names are readonly
# shellcheck source=tests/lib/cases.sh
declare -F case_slot >/dev/null || source "$src/tests/lib/cases.sh"

readonly EXIT_STOPPED=1 EXIT_KILLED=137 SLOW_SECONDS=2
readonly MARK='stand-in: this run failed'
readonly LEFT_OUT_WORDS='is not in `check`'
# the runs of the checks, as patterns of the arguments node is given
readonly TRIAL_LITERALS='*templates/project/lint/code-checks.mjs literals *'
readonly FIRST_LITERALS='*scripts/lint/code-checks.mjs literals . --baseline*'
readonly FIRST_STRUCTURE='*check-structure.mjs*--update-baseline*'
readonly OPEN_LITERALS='*scripts/lint/code-checks.mjs literals .'
readonly LISTED_STRUCTURE='*check-structure.mjs*--list*'

# script FILE: the shell script on stdin, executable
script() { mkdir -p "$(dirname "$1")"; { echo '#!/bin/sh'; cat; } >"$1"; chmod +x "$1"; }
# node_dies NAME PATTERN: prints a folder whose node is killed for the arguments that fit PATTERN
node_dies() {
  script "$tmp/standin/$1/node" <<EOF2
case "\$*" in $(printf '%q' "$2" | sed 's/\\\*/*/g')) echo "$MARK" >&2; exit $EXIT_KILLED ;; esac
exec "$real_node" "\$@"
EOF2
  printf '%s' "$tmp/standin/$1"
}
# python_killed: a python3 that is killed when it is given the literals scan
python_killed() {
  script "$tmp/standin/python/python3" <<EOF2
case "\$*" in *literals.py*) echo "$MARK" >&2; kill -9 \$\$ ;; esac
exec "$real_python" "\$@"
EOF2
  printf '%s' "$tmp/standin/python"
}
# go_run_fails: a go that says where it is, and fails when it runs the scanner
go_run_fails() {
  script "$tmp/standin/go-run/go" <<EOF2
echo "$tmp/standin/go-root"
EOF2
  script "$tmp/standin/go-root/bin/go" <<EOF2
echo "$MARK" >&2
exit 1
EOF2
  printf '%s' "$tmp/standin/go-run"
}
# go_env_fails: a go that is there and fails at `go env GOROOT`
go_env_fails() {
  script "$tmp/standin/go-env/go" <<EOF2
[ "\$1" != version ] || exit 0
echo "$MARK" >&2
exit 1
EOF2
  printf '%s' "$tmp/standin/go-env"
}
# go_slow: the real go, late
go_slow() {
  script "$tmp/standin/go-slow/go" <<EOF2
sleep $SLOW_SECONDS
exec "$real_go_root/bin/go" "\$@"
EOF2
  printf '%s' "$tmp/standin/go-slow"
}

# path_without NAME...: PATH in which no folder holds a NAME; such a folder is replaced by links to all else in it
path_without() {
  local folder entry name shadow path="" folders n=0 found
  IFS=: read -r -a folders <<<"$PATH"
  for folder in "${folders[@]}"; do
    found=0
    for name in "$@"; do [ ! -x "$folder/$name" ] || found=1; done
    if [ "$found" = 1 ]; then
      n=$((n + 1)); shadow="$(mktemp -d "$tmp/shadow.XXXXXX")"
      for entry in "$folder"/*; do
        case " $* " in *" ${entry##*/} "*) ;; *) ln -s "$entry" "$shadow/${entry##*/}" ;; esac
      done
      folder="$shadow"
    fi
    path="$path${path:+:}$folder"
  done
  printf '%s' "$path"
}

# later NAME FUNCTION ARGS...: the case runs beside the others, a few at a time (tests/lib/cases.sh); gather prints what each said and counts its failures
jobs_started=()
later() {
  local name="$1"; shift
  case_slot
  ( fails=0; "$@"; exit "$fails" ) >"$tmp/case-$name.out" 2>&1 &
  jobs_started+=("$!:$name"); case_pids="$case_pids $!"
}
gather() {
  local job rc
  for job in "${jobs_started[@]}"; do
    rc=0; wait "${job%%:*}" || rc=$?
    cat "$tmp/case-${job#*:}.out"
    fails=$((fails + rc))
  done
  jobs_started=()
}

# snapshot: the files and links outside .git and private/, the refs, the branch, the index and the status
snapshot() {
  (cd "$P" && find . \( -path ./.git -o -path ./private \) -prune -o -type f -exec cksum {} + -o -print) | LC_ALL=C sort
  git -C "$P" for-each-ref
  git -C "$P" symbolic-ref HEAD
  git -C "$P" ls-files -s
  git -C "$P" status --porcelain 2>&1
}
# node_then NAME PATTERN COMMANDS: prints a folder whose node runs the shell COMMANDS, once, before the run that fits PATTERN
node_then() {
  script "$tmp/standin/$1/node" <<EOF2
case "\$*" in $(printf '%q' "$2" | sed 's/\\\*/*/g'))
  if [ ! -e "$tmp/standin/$1/ran" ]; then : >"$tmp/standin/$1/ran"; $3; fi ;;
esac
exec "$real_node" "\$@"
EOF2
  printf '%s' "$tmp/standin/$1"
}
# listed PATH: the output names PATH on a line of its own
listed() { grep -qE -- "^[[:space:]]*([-*][[:space:]]+)?${1//./\\.}[[:space:]]*\$" <<<"$out"; }
