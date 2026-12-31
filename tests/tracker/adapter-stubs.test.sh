#!/usr/bin/env bash
# The two stub adapters a project fills in: kit/templates/project/trackers/template.sh and code-hosts/template.sh.
# Every command of the contract exits 2 and says "not set up" until the project fills it in; an unknown command or none is exit 2.
# The commands are the contract's keys, spelled with a hyphen: tracker new, show, size, create-slice, file-bug, move, statuses,
# and the optional search, check, write-spec; code host open-item, open, merge, revert. Run by `bash`; no command reads stdin or
# calls anything else. `move N STATUS [--close]` and `statuses` replace `set-status` and `release-items` (a project's
# tracker no longer knows the eight status names, and /release takes its list from git). Every adapter in trackers/ (file, github,
# template, and the Linear and Jira ones when they exist) lists the common commands in its header and in its usage line.
# The tracker stub has `new [SIZE]` and the code-host stub `create NAME ACCOUNT VISIBILITY`: both exit 2 "not set up" and
# read no stdin.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 ARGS_SKIP=2 ITEM=12 MIN_ADAPTERS=3
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

stub_tests() {   # stub_tests NAME FILE "CMD ARGS" ...
  local name="$1" f="$2" c rc out; shift "$ARGS_SKIP"
  [ -f "$f" ] || { echo "  $name: $f does not exist"; fails=$((fails+1)); return; }
  for c in "$@"; do
    # shellcheck disable=SC2086
    out="$(cd "$tmp" && bash "$f" $c 2>&1 </dev/null)"; rc=$?
    check "$name $c" "$EXIT_USAGE" "$rc"
    grep -qi 'not set up' <<<"$out" || { echo "  $name $c: output lacks 'not set up': $out"; fails=$((fails+1)); }
  done
  out="$(cd "$tmp" && bash "$f" 2>&1 </dev/null)"; rc=$?; check "$name: no command" "$EXIT_USAGE" "$rc"
  [ -n "$out" ] || { echo "  $name: no command: no message"; fails=$((fails+1)); }
  out="$(cd "$tmp" && bash "$f" frobnicate 2>&1 </dev/null)"; rc=$?; check "$name: unknown command" "$EXIT_USAGE" "$rc"
  [ -n "$out" ] || { echo "  $name: unknown command: no message"; fails=$((fails+1)); }
}

no_stdin() {   # no_stdin NAME FILE "CMD ARGS" ...: the stub exits without reading a byte of stdin
  local name="$1" f="$2" c rest; shift "$ARGS_SKIP"
  [ -f "$f" ] || return 0   # stub_tests has said so
  for c in "$@"; do
    # shellcheck disable=SC2086
    rest="$(printf 'Title\nbody\n' | { (cd "$tmp" && bash "$f" $c >/dev/null 2>&1); cat; })"
    [ "$rest" = "$(printf 'Title\nbody')" ] || { echo "  $name $c: read stdin (left [$rest])"; fails=$((fails+1)); }
  done
}

stub_tests "trackers/template.sh" "$src/kit/templates/project/trackers/template.sh" \
  "show $ITEM" "size $ITEM" "create-slice $ITEM" "create-slice $ITEM item" "move $ITEM review" "move $ITEM dev-testing" "move $ITEM done --close" "move $ITEM In-QA" \
  "statuses" "search dark" "check" "file-bug Bug" "file-bug Critical" "write-spec $ITEM" \
  "show ABC-12" "move ABC-12 done" "new" "new S" "new XL" "children $ITEM" "children ABC-12"
no_stdin "trackers/template.sh" "$src/kit/templates/project/trackers/template.sh" "new" "new S"

# release-items is gone from the stub (it is `kit-bin/landing/release-items` now): an unknown command, not a "not set up" one.
out="$(cd "$tmp" && bash "$src/kit/templates/project/trackers/template.sh" release-items 2>&1 </dev/null)"; rc=$?
check "trackers/template.sh: release-items is gone" "$EXIT_USAGE" "$rc"
grep -qi 'unknown' <<<"$out" || { echo "  trackers/template.sh: release-items is not an unknown command: $out"; fails=$((fails+1)); }

# Every adapter in trackers/ answers the common command list: its header lists each command (an indented line that starts with the
# word), its usage line names move and statuses, and an unknown command is exit 2. The list: new, show, size, create-slice, file-bug,
# move, statuses (search, check and write-spec are optional).
cmd_listed() {   # cmd_listed FILE WORD: the header comment of FILE lists WORD as a command
  local header
  header="$(awk '/^#/ { print; next } { exit }' "$1")"   # captured first: grep -q exits early and would SIGPIPE awk under pipefail
  grep -Eq "^#[[:space:]]+$2([[:space:]]|\$)" <<<"$header"
}
adapters=0
for f in "$src"/kit/templates/project/trackers/*.sh; do
  [ -f "$f" ] || continue
  adapters=$((adapters+1)); n="trackers/${f##*/}"
  for c in new show size create-slice file-bug move statuses; do
    cmd_listed "$f" "$c" || { echo "  $n: the header does not list the common command '$c'"; fails=$((fails+1)); }
  done
  header="$(awk '/^#/ { print; next } { exit }' "$f")"
  if grep -Eq '^#[[:space:]]+release-items([[:space:]]|$)' <<<"$header"; then
    echo "  $n: the header still lists release-items (it is kit-bin/landing/release-items now)"; fails=$((fails+1))
  fi
  cmd_listed "$f" children || { echo "  $n: the header does not list the command 'children'"; fails=$((fails+1)); }
  out="$(cd "$tmp" && bash "$f" 2>&1 </dev/null)"; rc=$?; check "$n: no command" "$EXIT_USAGE" "$rc"
  grep -q 'children' <<<"$out" || { echo "  $n: the usage line does not name children: $out"; fails=$((fails+1)); }
  for w in move statuses; do grep -q "$w" <<<"$out" || { echo "  $n: the usage line does not name $w: $out"; fails=$((fails+1)); }; done
  out="$(cd "$tmp" && bash "$f" frobnicate 2>&1 </dev/null)"; rc=$?; check "$n: unknown command" "$EXIT_USAGE" "$rc"
  out="$(cd "$tmp" && bash "$f" release-items 2>&1 </dev/null)"; rc=$?; check "$n: release-items is an unknown command" "$EXIT_USAGE" "$rc"
  grep -q 'release-items' <<<"$out" && { echo "  $n: the usage line still lists release-items: $out"; fails=$((fails+1)); }
  # set-status, the one-release alias of move, is gone from every adapter: an unknown command, never listed
  out="$(cd "$tmp" && bash "$f" set-status $ITEM "done" 2>&1 </dev/null)"; rc=$?; check "$n: set-status is an unknown command" "$EXIT_USAGE" "$rc"
  grep -qi 'unknown' <<<"$out" || { echo "  $n: set-status is not reported as an unknown command: $out"; fails=$((fails+1)); }
  out="$(cd "$tmp" && bash "$f" frobnicate 2>&1 </dev/null)"
  grep -q 'set-status' <<<"$out" && { echo "  $n: the usage line still lists set-status: $out"; fails=$((fails+1)); }
  ! grep -q 'set-status' "$f" || { echo "  $n: the script still names set-status"; fails=$((fails+1)); }
done
[ "$adapters" -ge "$MIN_ADAPTERS" ] || { echo "  expected at least three adapters in trackers/ (file, github, template), found $adapters"; fails=$((fails+1)); }

# the stub header names the optional commands too
th="$(awk '/^#/ { print; next } { exit }' "$src/kit/templates/project/trackers/template.sh")"
for c in search check write-spec; do
  cmd_listed "$src/kit/templates/project/trackers/template.sh" "$c" || { echo "  trackers/template.sh: the header does not list the optional command '$c'"; fails=$((fails+1)); }
done
grep -q -- '--close' <<<"$th" || { echo "  trackers/template.sh: the header does not describe move's --close"; fails=$((fails+1)); }
if grep -Eq 'set-status|release_items' <<<"$th"; then echo "  trackers/template.sh: the header still names set-status or release-items"; fails=$((fails+1)); fi
stub_tests "code-hosts/template.sh" "$src/kit/templates/project/code-hosts/template.sh" \
  "open-item" "open" "merge" "revert abc1234" "create" "create demo me private" "create demo acme public"
no_stdin "code-hosts/template.sh" "$src/kit/templates/project/code-hosts/template.sh" "create" "create demo me private"

[ "$fails" -eq 0 ] || exit 1
exit 0
