#!/usr/bin/env bash
# Two things in the kit's shell code that work on one system and fail on another:
#  - a basic tool called by its path in /usr/bin. Alpine has grep, sed, stat and others in /bin only. `command -p grep` finds
#    the system's own one everywhere.
#  - `... | grep -q` under pipefail. grep ends at its hit; a command that then still writes runs into the closed pipe, and
#    the hit reads as none. cut of coreutils 9.11, sed on Alpine and bash's own printf write line by line, so a short text
#    is enough. `grep -q TEXT < <(cut ...)` and `grep -q TEXT <<<"$text"` have no such race. In kit/bin a sourced file
#    counts too: the script that sources it sets pipefail.
# Comments and the texts of messages do not count, nor do the tests of the hooks.
# reads: kit agent-kit install.sh packaging bin
source "$(dirname "$0")/../lib/lib.sh"
readonly TOOLS='grep|sed|stat|mktemp|date|ps|cut|sort|cat|ln|cp|mv|rm|mkdir|chmod|sleep|uname|ls|tar|true|false'
# At the start of a command: the line, a pipe, a list, a substitution or a condition comes before it.
readonly BY_PATH="(^[[:space:]]*|[|;&(!][[:space:]]*|(if|then|do|else|while|until|exec)[[:space:]]+)/usr/bin/($TOOLS)([[:space:]]|\$)"
readonly PIPE_RACE='[^|]\|[[:space:]]*(command -p )?grep -[[:alnum:]]*q'
readonly BAD_PATH_LINES=$'1\n2\n3' BAD_PIPE_LINES=$'4\n5'
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

offenders() {   # offenders REGEX FILE...: file:line of each hit that is not in a comment
  local re="$1"; shift
  grep -HnE -- "$re" "$@" 2>/dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' || true
}

cat >"$tmp/bad.sh" <<'BAD'
if entries | /usr/bin/grep -q x; then :; fi
/usr/bin/stat -c %a f
x="$(/usr/bin/mktemp -d)"
cut -f1 f | grep -qxF -- "$1"
printf '%s\n' "$text" | grep -Eiq x
BAD
cat >"$tmp/good.sh" <<'GOOD'
# /usr/bin/grep in a comment; cut -f1 f | grep -q x
echo "use /usr/bin/grep -rS"
command -p grep -q x f
grep -qxF -- "$1" < <(cut -f1 f)
cut -f1 f | sort
grep -q x f || grep -qF y f
GOOD
check "the paths in the bad sample are found" "$BAD_PATH_LINES" "$(offenders "$BY_PATH" "$tmp/bad.sh" | cut -d: -f2)"
check "the race in the bad sample is found" "$BAD_PIPE_LINES" "$(offenders "$PIPE_RACE" "$tmp/bad.sh" | cut -d: -f2)"
check "the good sample is clean" "" "$(offenders "$BY_PATH" "$tmp/good.sh")$(offenders "$PIPE_RACE" "$tmp/good.sh")"

files=() racing=()
while IFS= read -r f; do
  case "$f" in */test.sh) continue ;; esac
  case "$f" in *.sh) files+=("$src/$f") ;; *) ! head -n 1 "$src/$f" 2>/dev/null | grep -E '^#!.*sh$' >/dev/null || files+=("$src/$f") ;; esac
  case "$f" in kit/bin/*.sh) racing+=("$src/$f") ;; *) ! grep -q pipefail "$src/$f" || racing+=("$src/$f") ;; esac
done < <(cd "$src" && find kit bin packaging agent-kit install.sh -type f)
[ "${#files[@]}" -gt 0 ] || { echo "  no shell files found"; fails=$((fails + 1)); }
check "no basic tool is called by its path in /usr/bin" "" "$(offenders "$BY_PATH" "${files[@]}")"
check "nothing is piped into grep -q where pipefail is on" "" "$(offenders "$PIPE_RACE" "${racing[@]}")"
echo "$fails failed"; exit "$fails"
