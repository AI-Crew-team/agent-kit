#!/usr/bin/env bash
# kit/bin/checks/check-ledger: a record of passes in the repo's common git dir. A pass belongs to the contents of a suite's
# inputs (the files it names, tests/run.sh and what it sources, every file those source), not to a commit. Fixture repo and files are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3 RE_SHA256='^[0-9a-f]{64}$'
readonly SECONDS_PER_DAY=86400 SECONDS_PER_HOUR=3600 DAYS_FRESH=6 HOURS_FRESH=23 DAYS_EXPIRED=7 DAYS_STALE=8
readonly LEDGER_GATES=20 LEDGER_FILLERS=300 LEDGER_SUITES=30 LEDGER_FEW=3 MAX_EXTRA_CALLS=10 MAX_SUITE_CALLS=2 MAX_FIXED_CALLS=30   # before: 51 processes per extra suite (255 for 3 suites, 1632 for 30). Now a fixed few: git, mktemp, ls-tree, archive, tar, awk, xargs, shasum, awk, awk, rm
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW
cl="$src/kit/bin/checks/check-ledger"
# The kit must work with macOS bash 3.2 (empty arrays under set -u): make "env bash" mean /bin/bash when it is 3.2.
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo=""
g() { git -C "$repo" "$@"; }
put() { mkdir -p "$(dirname "$repo/$1")"; printf '%s\n' "$2" >"$repo/$1"; }   # put PATH LINE
commit() { g add -A && g commit -q -m "$1"; }
# mkfix DIR: a repo with a runner, a gate, a helper, and five suites that reach their inputs in different ways.
mkfix() {
  repo="$1"; git init -q -b main "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  put bin/gate 'gate v1'; put tests/run.sh 'runner v1'; put tests/lib.sh 'helpers v1'
  put kit/bin/lib.sh 'kit lib v1'
  put kit/docs/zzz.md 'unrelated doc'
  # dep: names tool-a, which sources lib.sh (the suite never says lib.sh)
  put tests/dep.test.sh '"$src/kit/bin/tool-a"'
  put kit/bin/tool-a 'source "$(dirname "$0")/lib.sh"'
  # deep: names tool-d -> helper.sh -> deep.sh -> lib.sh
  put tests/deep.test.sh '"$src/kit/bin/tool-d"'
  put kit/bin/tool-d 'source "$(dirname "$0")/helper.sh"'
  put kit/bin/helper.sh 'source "$(dirname "$0")/deep.sh"'
  put kit/bin/deep.sh 'source "$(dirname "$0")/lib.sh"'
  # dotted: the `.` form with a quoted $here path; does not touch lib.sh
  put tests/dotted.test.sh '"$src/kit/bin/tool-e"'
  put kit/bin/tool-e '. "$here/dotted-lib.sh"'
  put kit/bin/dotted-lib.sh 'dotted v1'
  # node: an import of a sibling module
  put tests/node.test.sh '"$src/kit/bin/node-tool.mjs"'
  put kit/bin/node-tool.mjs "import { y } from './y.mjs';"
  put kit/bin/y.mjs 'export const y = 1;'
  # other: sources nothing
  put tests/other.test.sh '"$src/kit/bin/other"'
  put kit/bin/other 'echo other'
  commit first
}
suites="tests/dep.test.sh tests/deep.test.sh tests/dotted.test.sh tests/node.test.sh tests/other.test.sh"

runo() { ( cd "${DIR:-$repo}" && "$cl" "$@" 2>/dev/null ); }       # stdout only
runb() { ( cd "${DIR:-$repo}" && "$cl" "$@" 2>&1 ); }              # both
rcof() { ( cd "${DIR:-$repo}" && "$cl" "$@" >/dev/null 2>&1 ); echo $?; }
has() { rcof has "$@"; }
rec() { rcof record "$@"; }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
record_all() { local s; for s in $suites; do rec "$s" >/dev/null; done; }
valid() { local s out="" miss; miss="$(runo missing $suites)"; for s in $suites; do grep -qxF "$s" <<<"$miss" || out="$out${out:+ }${s#tests/}"; done; echo "$out"; }   # one call: the suites that missing does not list
mutate() { echo "change $RANDOM" >>"$repo/$1"; commit "change $1"; }   # a content change of one tracked file, committed
undo() { g reset -q --hard HEAD~1; }
ledger() { echo "$repo/.git/agent-kit/ledger.tsv"; }

mkfix "$tmp/repo"
all="dep.test.sh deep.test.sh dotted.test.sh node.test.sh other.test.sh"

# --- help and usage errors ---------------------------------------------------------------------------------------
out="$(runb --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help names the tool" "check-ledger" "$out"
out="$(runb -h)"; rc=$?; check "-h" 0 "$rc"; contains "-h names the tool" "check-ledger" "$out"
check "no arguments" "$EXIT_USAGE" "$(rcof)"
check "unknown subcommand" "$EXIT_USAGE" "$(rcof bogus)"
check "inputs without a suite" "$EXIT_USAGE" "$(rcof inputs)"
check "has without a key" "$EXIT_USAGE" "$(rcof has)"
check "record without a key" "$EXIT_USAGE" "$(rcof record)"
check "key without a key" "$EXIT_USAGE" "$(rcof key)"
check "has: suite not in the repo" "$EXIT_USAGE" "$(rcof has tests/nope.test.sh)"
check "inputs: suite not in the repo" "$EXIT_USAGE" "$(rcof inputs tests/nope.test.sh)"
check "key: --rev is not a commit" "$EXIT_USAGE" "$(rcof key tests/dep.test.sh --rev no-such-ref)"
check "has: --rev is not a commit" "$EXIT_USAGE" "$(rcof has --tree --rev no-such-ref)"
check "record: bad --result" "$EXIT_USAGE" "$(rcof record tests/dep.test.sh --result maybe)"
check "outside a git worktree" "$EXIT_USAGE" "$(DIR="$tmp" rcof has tests/dep.test.sh)"

# --- inputs: the suite, what it names, the guard files, and what those source, to any depth -------------------------
out="$(runo inputs tests/dep.test.sh)"; rc=$?; check "inputs dep" 0 "$rc"
for f in tests/dep.test.sh kit/bin/tool-a tests/run.sh kit/bin/lib.sh; do
  grep -qxF "$f" <<<"$out" || { echo "  inputs dep: lacks $f"; fails=$((fails+1)); }
done
lacks "inputs dep: an unrelated doc" "kit/docs/zzz.md" "$out"
lacks "inputs dep: a gate under bin/ that nothing names" "bin/gate" "$out"
lacks "inputs dep: a helper no suite sources" "tests/lib.sh" "$out"
lacks "inputs dep: another suite's tool" "kit/bin/other" "$out"
lacks "inputs dep: another suite" "tests/other.test.sh" "$out"
same "inputs are sorted" "$(LC_ALL=C sort <<<"$out")" "$out"
same "inputs have no duplicates" "" "$(sort <<<"$out" | uniq -d)"
out="$(runo inputs tests/deep.test.sh)"
for f in kit/bin/tool-d kit/bin/helper.sh kit/bin/deep.sh kit/bin/lib.sh; do
  grep -qxF "$f" <<<"$out" || { echo "  inputs deep: lacks $f (source chain of depth three)"; fails=$((fails+1)); }
done
out="$(runo inputs tests/dotted.test.sh)"
grep -qxF kit/bin/dotted-lib.sh <<<"$out" || { echo "  inputs dotted: lacks kit/bin/dotted-lib.sh (the . form)"; fails=$((fails+1)); }
out="$(runo inputs tests/node.test.sh)"
grep -qxF kit/bin/y.mjs <<<"$out" || { echo "  inputs node: lacks kit/bin/y.mjs (an import)"; fails=$((fails+1)); }
out="$(runo inputs tests/other.test.sh)"
lacks "inputs other: lib.sh is not reached" "kit/bin/lib.sh" "$out"
grep -qxF kit/bin/other <<<"$out" || { echo "  inputs other: lacks kit/bin/other"; fails=$((fails+1)); }
# --rev reads the files of that commit, not the worktree
printf 'kit/bin/tool-z\n' >>"$repo/tests/other.test.sh"; printf 'echo z\n' >"$repo/kit/bin/tool-z"; commit "other names tool-z too"
out="$(runo inputs tests/other.test.sh)"
grep -qxF kit/bin/tool-z <<<"$out" || { echo "  inputs at HEAD: lacks kit/bin/tool-z"; fails=$((fails+1)); }
out="$(runo inputs tests/other.test.sh --rev HEAD~1)"; rc=$?; check "inputs --rev" 0 "$rc"
lacks "inputs --rev HEAD~1 predates the change" "kit/bin/tool-z" "$out"
undo

# --- key and the has/record roundtrip ------------------------------------------------------------------------------
dep=tests/dep.test.sh
key="$(runo key $dep)"
[[ "$key" =~ $RE_SHA256 ]] || { echo "  key is not a sha256: [$key]"; fails=$((fails+1)); }
same "key is stable" "$key" "$(runo key $dep)"
[ "$key" != "$(runo key tests/other.test.sh)" ] || { echo "  two suites share a key"; fails=$((fails+1)); }
check "has before any record" 1 "$(has $dep)"
out="$(runo has $dep)"; same "has prints nothing to stdout" "" "$out"
now="$(date +%s)"; head="$(g rev-parse HEAD)"
( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record $dep >/dev/null 2>&1 ); rc=$?; check "record" 0 "$rc"
check "has after record" 0 "$(has $dep)"
check "has: another suite has no pass" 1 "$(has tests/other.test.sh)"
row="$(printf '%s\t%s\tpass\t%s\t%s' "$dep" "$key" "$now" "$head")"
grep -qxF -- "$row" "$(ledger)" 2>/dev/null || { echo "  ledger.tsv lacks the row [$row]: $(cat "$(ledger)" 2>/dev/null)"; fails=$((fails+1)); }
out="$(runo list)"; rc=$?; check "list" 0 "$rc"; contains "list prints the row" "$row" "$out"
same "key does not change on record" "$key" "$(runo key $dep)"

# --- a pass follows the contents: an amend, an empty commit, a rebase and a revert keep it -------------------------
g commit -q --amend -m "reworded"
check "amended message keeps the pass" 0 "$(has $dep)"
g commit -q --allow-empty -m "empty"
check "an empty commit keeps the pass" 0 "$(has $dep)"
g branch topic; g checkout -q topic
put kit/docs/topic.md 'topic'; commit "topic work"
check "record other on the topic branch" 0 "$(rec tests/other.test.sh)"
g checkout -q main; put kit/docs/main2.md 'main moved'; commit "main moved"
g checkout -q topic; g rebase -q main
check "rebased: still passes" 0 "$(has tests/other.test.sh)"
g checkout -q main
check "back on main: other has the same inputs" 0 "$(has tests/other.test.sh)"
# a change of a named file moves the key and the pass is gone; undoing the change brings the pass back
mutate kit/bin/tool-a
check "a named file changed: no pass" 1 "$(has $dep)"
[ "$(runo key $dep)" != "$key" ] || { echo "  key did not change with the file"; fails=$((fails+1)); }
check "has --rev of the older commit" 0 "$(has $dep --rev HEAD~1)"
undo
check "change undone: pass again" 0 "$(has $dep)"

# --- which suites a change reaches ------------------------------------------------------------------------------------
record_all
same "everything valid after record_all" "$all" "$(valid)"
mutate kit/bin/lib.sh
same "lib.sh changed: only the suites that source it lose their pass" "dotted.test.sh node.test.sh other.test.sh" "$(valid)"
check "lib.sh changed: has dep" 1 "$(has tests/dep.test.sh)"; check "lib.sh changed: has deep" 1 "$(has tests/deep.test.sh)"; check "lib.sh changed: has other" 0 "$(has tests/other.test.sh)"
out="$(runo missing $suites)"; rc=$?; check "missing" 0 "$rc"
same "missing prints the two dependents, in order" "$(printf 'tests/dep.test.sh\ntests/deep.test.sh')" "$out"
undo
out="$(runo missing $suites)"; rc=$?; check "missing with every pass valid" 0 "$rc"; same "missing prints nothing" "" "$out"
mutate kit/bin/deep.sh;       same "deep.sh (depth two) changed" "dep.test.sh dotted.test.sh node.test.sh other.test.sh" "$(valid)"; undo
mutate kit/bin/helper.sh;     same "helper.sh changed" "dep.test.sh dotted.test.sh node.test.sh other.test.sh" "$(valid)"; undo
mutate kit/bin/tool-a;        same "tool-a changed" "deep.test.sh dotted.test.sh node.test.sh other.test.sh" "$(valid)"; undo
mutate kit/bin/dotted-lib.sh; same "dotted-lib.sh changed" "dep.test.sh deep.test.sh node.test.sh other.test.sh" "$(valid)"; undo
mutate kit/bin/y.mjs;         same "y.mjs changed" "dep.test.sh deep.test.sh dotted.test.sh other.test.sh" "$(valid)"; undo
mutate kit/bin/other;         same "other changed" "dep.test.sh deep.test.sh dotted.test.sh node.test.sh" "$(valid)"; undo
mutate tests/dep.test.sh;     same "a suite's own file changed" "deep.test.sh dotted.test.sh node.test.sh other.test.sh" "$(valid)"; undo
mutate kit/docs/zzz.md;       same "an unrelated doc changed" "$all" "$(valid)"; undo
# a change to the runner moves every key; a change to a gate under bin/ or a helper that no suite names or sources moves none
mutate tests/run.sh;  same "tests/run.sh changed" "" "$(valid)"; undo
mutate tests/lib.sh;  same "tests/lib.sh changed: no suite names or sources it" "$all" "$(valid)"; undo
mutate bin/gate;      same "bin/gate changed: no suite names it" "$all" "$(valid)"; undo
put bin/gate2 'a new gate'; commit "new gate"
same "a new file under bin/ that no suite names" "$all" "$(valid)"; undo
put bin/notes.txt 'a text file under bin/'; commit "a text file"
mutate bin/notes.txt; same "a bin/ text file no suite names" "$all" "$(valid)"; undo; undo
same "everything valid again" "$all" "$(valid)"

# --- record refuses in a dirty worktree and when --rev is not HEAD; nothing is written ---------------------------------
mutate kit/bin/tool-a                      # HEAD now has an unrecorded key for dep
before="$(runo list)"
echo scratch >>"$repo/kit/docs/zzz.md"
out="$(runb record $dep)"; rc=$?; check "record: modified tracked file" 1 "$rc"; contains "refusal is one line from the tool" "check-ledger:" "$out"
g checkout -q -- kit/docs/zzz.md
echo scratch >"$repo/untracked.txt"
out="$(runb record $dep)"; rc=$?; check "record: untracked file counts" 1 "$rc"; contains "untracked refusal names the tool" "check-ledger:" "$out"
rm "$repo/untracked.txt"
same "refusals wrote nothing" "$before" "$(runo list)"
check "still no pass for the new key" 1 "$(has $dep)"
out="$(runb record $dep --rev HEAD~1)"; rc=$?; check "record: --rev is not HEAD" 1 "$rc"; contains "--rev refusal names the tool" "check-ledger:" "$out"
same "the --rev refusal wrote nothing" "$before" "$(runo list)"
check "record: --rev equal to HEAD (full sha)" 0 "$(rec $dep --rev "$(g rev-parse HEAD)")"
check "has after record at HEAD" 0 "$(has $dep)"

# --- a fail row after a pass takes the pass away, until the next pass ---------------------------------------------------------
mutate kit/bin/tool-a
check "record --result fail" 0 "$(rec $dep --result fail)"
out="$(runo list)"; contains "list shows the fail row" "$(printf '%s\t%s\tfail' "$dep" "$(runo key $dep)")" "$out"
check "a fail row is not a pass" 1 "$(has $dep)"
out="$(runo missing $dep)"; same "missing counts a fail row as missing" "$dep" "$out"
check "record --result pass" 0 "$(rec $dep --result pass)"
check "has after the pass" 0 "$(has $dep)"
check "a later fail row for the same key" 0 "$(rec $dep --result fail)"
check "takes the pass away" 1 "$(has $dep)"
out="$(runo missing $dep)"; same "missing lists the suite whose latest row is a fail" "$dep" "$out"
check "a pass after the repair" 0 "$(rec $dep --result pass)"
check "restores it" 0 "$(has $dep)"
undo; undo

# --- a file's mode belongs to the key: a script that lost its executable bit keeps its blob --------------------------------------
check "record before the mode change" 0 "$(rec $dep)"
key="$(runo key $dep)"
chmod +x "$repo/kit/bin/tool-a"; g add kit/bin/tool-a
[ "$(runo key $dep --index)" != "$key" ] || { echo "  key --index: a staged mode change keeps the key"; fails=$((fails+1)); }
check "has --index after a staged mode change" 1 "$(has $dep --index)"
g commit -qm "mode only"
[ "$(runo key $dep)" != "$key" ] || { echo "  key: a committed mode change keeps the key"; fails=$((fails+1)); }
check "has after a committed mode change" 1 "$(has $dep)"
undo
check "has with the old mode back" 0 "$(has $dep)"

# --- tree mode: the key is the tree, the suite name is `tree` ------------------------------------------------------------------
g checkout -q -f main
tree="$(g rev-parse 'HEAD^{tree}')"
same "key --tree is the tree hash" "$tree" "$(runo key --tree)"
check "has --tree before any record" 1 "$(has --tree)"
check "record --tree" 0 "$(rec --tree)"
check "has --tree after record" 0 "$(has --tree)"
out="$(runo list)"; contains "list has a row named tree" "$(printf 'tree\t%s\tpass' "$tree")" "$out"
check "a suite pass is not a tree pass: another tree has no pass" 1 "$(has --tree --rev HEAD~1)"
g commit -q --amend -m "reworded again"
check "amend keeps the tree pass" 0 "$(has --tree)"
g commit -q --allow-empty -m "empty again"
check "an empty commit keeps the tree pass" 0 "$(has --tree)"
g rebase -q --force-rebase HEAD~1
check "a rebase to a new sha keeps the tree pass" 0 "$(has --tree)"
g branch side; g checkout -q side; g commit -q --allow-empty -m "side"; g checkout -q main
g merge -q --no-ff -m "merge that leaves the tree equal" side
check "a merge that leaves the tree equal keeps the tree pass" 0 "$(has --tree)"
mutate kit/docs/zzz.md
check "a content change loses the tree pass" 1 "$(has --tree)"
check "has --tree --rev of the older tree" 0 "$(has --tree --rev HEAD~1)"
echo scratch >"$repo/untracked.txt"
check "record --tree: dirty worktree" 1 "$(rec --tree)"
rm "$repo/untracked.txt"
check "record --tree --result fail" 0 "$(rec --tree --result fail)"
check "a tree fail row is not a pass" 1 "$(has --tree)"
check "record --tree --rev not HEAD" 1 "$(rec --tree --rev HEAD~1)"
check "record --tree again" 0 "$(rec --tree)"
check "has --tree" 0 "$(has --tree)"

# --- the ledger lives in the common git dir: a linked worktree shares it -------------------------------------------------------------
mutate kit/bin/tool-a
g worktree add -q --detach "$tmp/wtl" HEAD
check "linked worktree: no pass yet" 1 "$(DIR="$tmp/wtl" has $dep)"
check "record from the main folder" 0 "$(rec $dep)"
check "linked worktree sees that pass" 0 "$(DIR="$tmp/wtl" has $dep)"
check "linked worktree: tree key has no pass either" 1 "$(DIR="$tmp/wtl" has --tree)"
check "record --tree from the linked worktree" 0 "$(DIR="$tmp/wtl" rec --tree)"
check "main folder sees the tree pass" 0 "$(has --tree)"
check "record from the linked worktree" 0 "$(DIR="$tmp/wtl" rec tests/other.test.sh)"
[ -f "$(ledger)" ] || { echo "  no ledger.tsv in the common git dir"; fails=$((fails+1)); }
g worktree remove --force "$tmp/wtl"

# --- 7 days: an older entry never counts and the next record drops it --------------------------------------------------------------
mkfix "$tmp/repo2"
now="$(date +%s)"
( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record tests/other.test.sh >/dev/null 2>&1 ); rc=$?; check "record at T" 0 "$rc"
at() { ( cd "$repo" && AGENT_KIT_LEDGER_NOW="$1" "$cl" has tests/other.test.sh >/dev/null 2>&1 ); echo $?; }
check "6 days 23 hours later" 0 "$(at $((now + DAYS_FRESH * SECONDS_PER_DAY + HOURS_FRESH * SECONDS_PER_HOUR)))"
check "7 days 1 hour later" 1 "$(at $((now + DAYS_EXPIRED * SECONDS_PER_DAY + SECONDS_PER_HOUR)))"
check "8 days later" 1 "$(at $((now + DAYS_STALE * SECONDS_PER_DAY)))"
( cd "$repo" && AGENT_KIT_LEDGER_NOW=$((now + DAYS_STALE * SECONDS_PER_DAY)) "$cl" record tests/dep.test.sh >/dev/null 2>&1 ); rc=$?; check "record 8 days later" 0 "$rc"
out="$(runo list)"
lacks "the next record dropped the old entry" "tests/other.test.sh" "$out"
contains "and kept the new one" "tests/dep.test.sh" "$out"
out="$( cd "$repo" && AGENT_KIT_LEDGER_NOW=$((now + DAYS_STALE * SECONDS_PER_DAY)) "$cl" missing tests/dep.test.sh tests/other.test.sh 2>/dev/null )"
same "missing: the old pass is missing, the new one is not" "tests/other.test.sh" "$out"

# --- Round 1 fixes -------------------------------------------------------------------------------------------------------------------
# A script a tool runs without sourcing it counts as an input: the chain chain-a -> chain-b -> chain-c runs each next
# tool as "$here/NAME". A word is a whole word; only files in the script's own directory count.
mkfix "$tmp/repo3"
put tests/chain.test.sh '"$src/kit/bin/chain-a"'
put kit/bin/chain-a 'exec "$here/chain-b" "$@"'
put kit/bin/chain-b 'exec "$here/chain-c" "$@"'
put kit/bin/chain-c 'echo c; # chain-xx is only a word here'
put kit/bin/chain-bb 'echo a file that only looks like chain-b'
put kit/bin/chain-x 'echo a file that only looks like chain-xx'
put kit/bin/chain-zz 'echo nobody mentions this one'
commit "a chain of tools that run each other"
chain=tests/chain.test.sh
out="$(runo inputs $chain)"; rc=$?; check "inputs chain" 0 "$rc"
for f in tests/chain.test.sh kit/bin/chain-a kit/bin/chain-b kit/bin/chain-c; do
  grep -qxF "$f" <<<"$out" || { echo "  inputs chain: lacks $f (a script a tool runs without sourcing it)"; fails=$((fails+1)); }
done
lacks "inputs chain: chain-bb is not matched by the word chain-b" "kit/bin/chain-bb" "$out"
! grep -qxF kit/bin/chain-x <<<"$out" || { echo "  inputs chain: chain-x is matched by the word chain-xx"; fails=$((fails+1)); }
lacks "inputs chain: a file no input mentions" "kit/bin/chain-zz" "$out"
check "record chain" 0 "$(rec $chain)"
check "chain has a pass" 0 "$(has $chain)"
mutate kit/bin/chain-c;  check "the last tool of the chain changed: no pass" 1 "$(has $chain)"; undo
mutate kit/bin/chain-b;  check "the middle tool of the chain changed: no pass" 1 "$(has $chain)"; undo
check "chain: pass again after the undo" 0 "$(has $chain)"
mutate kit/bin/chain-zz; check "a file in the same directory that no input mentions keeps the pass" 0 "$(has $chain)"; undo
mutate kit/bin/chain-bb; check "chain-bb is not an input: the pass stays" 0 "$(has $chain)"; undo
mutate kit/bin/chain-x;  check "chain-x is not an input: the pass stays" 0 "$(has $chain)"; undo

# --- missing over thirty suites in one repo stays fast ---------------------------------------------------------------------------------
# A repo of real size: 20 gates under bin/ (guard files), 300 other tracked files, and tools that source a chain of four libraries.
mkfix "$tmp/repo30"
list=""
for i in $(seq 1 "$LEDGER_GATES"); do put "bin/gate$i" "gate $i"; done
for i in $(seq 1 "$LEDGER_FILLERS"); do put "kit/docs/filler$i.md" "filler $i"; done
put kit/bin/lib.sh 'source "$(dirname "$0")/lib2.sh"'; put kit/bin/lib2.sh 'source "$(dirname "$0")/lib3.sh"'
put kit/bin/lib3.sh 'source "$(dirname "$0")/lib4.sh"'; put kit/bin/lib4.sh 'lib four'
for i in $(seq 1 "$LEDGER_SUITES"); do
  put "kit/bin/t$i-a" 'source "$(dirname "$0")/lib.sh"'; put "kit/bin/t$i-b" 'source "$(dirname "$0")/lib.sh"'
  put "tests/s$i.test.sh" "\"\$src/kit/bin/t$i-a\" \"\$src/kit/bin/t$i-b\""
  list="$list tests/s$i.test.sh"
done
commit "thirty suites with two tools each, and a repo of real size"
# What the limit guards: one slow step per suite (a git call, a hash, a sort). A clock cannot tell that from a loaded machine,
# so count every external process a lookup starts, through one shim per command on PATH: a lookup for all suites may start only
# a few more than a lookup for a few, however loaded the machine is. USED_COMMANDS are the external commands kit/bin/checks/check-ledger
# starts (it sources no lib.sh function); SPARE_COMMANDS are ones a later change might add. Shell builtins (echo, printf, read,
# test, cd) start no process and cannot be counted this way.
readonly USED_COMMANDS="git awk sort cut comm cat xargs grep shasum date mktemp mkdir cp rm sed tar"
readonly SPARE_COMMANDS="tr head tail wc uniq paste jq perl python3 find ls basename dirname diff stat expr tee"
count_dir="$tmp/count"; mkdir -p "$count_dir"
for tool in $USED_COMMANDS $SPARE_COMMANDS; do
  real="$(command -v "$tool")" || continue   # looked up on the PATH without the shim folder: the shims do not exist yet
  printf '#!/bin/bash\necho %s >>"$COUNT_FILE"\nexec %s "$@"\n' "$tool" "$real" >"$count_dir/$tool"; chmod +x "$count_dir/$tool"
done
# counted_missing N: runs `missing` for the first N suites; sets $out (the listing), $rc and $n_calls (external processes started)
counted_missing() {
  local n="$1" l="" i
  for i in $(seq 1 "$n"); do l="$l tests/s$i.test.sh"; done
  : >"$tmp/count.log"; out="$( cd "$repo" && COUNT_FILE="$tmp/count.log" PATH="$count_dir:$PATH" "$cl" missing $l 2>/dev/null )"; rc=$?
  n_calls="$(grep -c . "$tmp/count.log")"
}
counted_missing "$LEDGER_FEW"; few_calls="$n_calls"; out_few="$out"
counted_missing "$LEDGER_SUITES"; calls="$n_calls"
check "missing over $LEDGER_SUITES suites" 0 "$rc"
same "missing lists all thirty, none has a pass" "$LEDGER_SUITES" "$(grep -c . <<<"$out")"
same "missing lists the first few, none has a pass" "$LEDGER_FEW" "$(grep -c . <<<"$out_few")"
# a fixed number of processes: 27 more suites add at most MAX_SUITE_CALLS, and the whole run stays under MAX_FIXED_CALLS
limit=$((few_calls + MAX_SUITE_CALLS))
[ "$calls" -le "$limit" ] || { echo "  missing over $LEDGER_SUITES suites started $calls processes, over $LEDGER_FEW suites $few_calls; want at most $limit"; fails=$((fails+1)); }
[ "$calls" -le "$MAX_FIXED_CALLS" ] || { echo "  missing over $LEDGER_SUITES suites started $calls processes; want at most $MAX_FIXED_CALLS"; fails=$((fails+1)); }
[ -z "${LEDGER_SHOW_COUNTS:-}" ] || echo "  processes: missing over $LEDGER_FEW suites $few_calls, over $LEDGER_SUITES suites $calls"

# --- record takes many suites in one call: the rows of single calls, one cache, all or nothing ---------------------------------------
# the same repo: one record call for thirty suites starts about the processes missing starts, not one set per suite
: >"$tmp/count.log"; ( cd "$repo" && COUNT_FILE="$tmp/count.log" PATH="$count_dir:$PATH" "$cl" record $list >/dev/null 2>&1 ); rc=$?
record_calls="$(grep -c . "$tmp/count.log")"
check "record over $LEDGER_SUITES suites in one call" 0 "$rc"
same "missing lists none after the batch" "" "$(runo missing $list)"
limit=$((calls + MAX_EXTRA_CALLS))
[ "$record_calls" -le "$limit" ] || { echo "  record over $LEDGER_SUITES suites started $record_calls processes, missing started $calls; want at most $limit"; fails=$((fails+1)); }
same "one row per suite" "$LEDGER_SUITES" "$(grep -c . "$(ledger)")"

# a batch writes the rows that single calls write, byte for byte, in the order given
mkfix "$tmp/repob"
now="$(date +%s)"
for s in $suites; do ( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record "$s" >/dev/null 2>&1 ); done
singles="$(runo list)"; rm -f "$(ledger)"
( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record $suites >/dev/null 2>&1 ); rc=$?
check "record: a batch of five" 0 "$rc"
same "a batch writes the rows of single calls" "$singles" "$(runo list)"
same "everything valid after the batch" "$all" "$(valid)"
rm -f "$(ledger)"
( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record $suites --result fail >/dev/null 2>&1 ); rc=$?
check "record: a batch with --result fail" 0 "$rc"
same "--result fail marks every row of the batch" "$(wc -w <<<"$suites" | tr -d " ")" "$(awk -F'\t' '$3 == "fail"' "$(ledger)" | grep -c .)"
rm -f "$(ledger)"

# one dirty file, --rev not HEAD, or one unknown suite refuses the whole batch, and nothing is written
echo scratch >>"$repo/kit/docs/zzz.md"
out="$(runb record $suites)"; rc=$?; check "record batch: dirty worktree" 1 "$rc"; contains "batch refusal names the tool" "check-ledger:" "$out"
g checkout -q -- kit/docs/zzz.md
echo scratch >"$repo/untracked.txt"
check "record batch: untracked file counts" 1 "$(rec $suites)"; rm "$repo/untracked.txt"
mutate kit/docs/zzz.md
check "record batch: --rev is not HEAD" 1 "$(rec $suites --rev HEAD~1)"
check "record batch: one suite not in the repo" "$EXIT_USAGE" "$(rec $dep tests/nope.test.sh tests/other.test.sh)"
[ ! -s "$(ledger)" ] || { echo "  a refused batch wrote rows: $(cat "$(ledger)")"; fails=$((fails+1)); }
same "nothing valid after the refusals" "" "$(valid)"
check "record batch: --tree with suites" "$EXIT_USAGE" "$(rec --tree $dep)"

# --- --index: keys of the staged content, for a commit hook where the commit does not exist yet ---------------------------------------
mkfix "$tmp/repoi"
put kit/bin/tool-a 'source "$(dirname "$0")/lib.sh"; staged change'
g add kit/bin/tool-a
idx_key="$(runo key $dep --index)"; rc=$?; check "key --index" 0 "$rc"
[[ "$idx_key" =~ $RE_SHA256 ]] || { echo "  key --index is not a sha256: [$idx_key]"; fails=$((fails+1)); }
[ "$idx_key" != "$(runo key $dep)" ] || { echo "  key --index equals the key of HEAD although tool-a is staged"; fails=$((fails+1)); }
same "key --index twice" "$idx_key" "$(runo key $dep --index)"
same "key --tree --index is the tree of the index" "$(g write-tree)" "$(runo key --tree --index)"
check "has --index before any record" 1 "$(has $dep --index)"
same "missing --index lists the suite" "$dep" "$(runo missing --index $dep)"
now="$(date +%s)"
( cd "$repo" && AGENT_KIT_LEDGER_NOW="$now" "$cl" record $dep --index >/dev/null 2>&1 ); rc=$?; check "record --index" 0 "$rc"
check "has --index after record" 0 "$(has $dep --index)"
same "missing --index lists nothing" "" "$(runo missing --index $dep)"
row="$(printf '%s\t%s\tpass\t%s\tindex' "$dep" "$idx_key" "$now")"
grep -qxF -- "$row" "$(ledger)" 2>/dev/null || { echo "  ledger.tsv lacks the index row [$row]: $(cat "$(ledger)" 2>/dev/null)"; fails=$((fails+1)); }
commit "the staged change"
same "key of the commit made from the index equals key --index" "$idx_key" "$(runo key $dep)"
check "a pass recorded at commit time counts for the commit" 0 "$(has $dep)"
g commit -q --allow-empty -m "a later commit with the same inputs"
check "and for a later commit with the same inputs" 0 "$(has $dep)"
# record --index writes only when the worktree holds exactly the index
put kit/bin/tool-a 'source "$(dirname "$0")/lib.sh"; second change'; g add kit/bin/tool-a
before="$(runo list)"
echo unstaged >>"$repo/kit/docs/zzz.md"
out="$(runb record $dep --index)"; rc=$?; check "record --index: an unstaged change" 1 "$rc"; contains "unstaged refusal names the tool" "check-ledger:" "$out"
same "the unstaged refusal wrote nothing" "$before" "$(runo list)"
g checkout -q -- kit/docs/zzz.md
echo scratch >"$repo/untracked.txt"
out="$(runb record $dep --index)"; rc=$?; check "record --index: an untracked file" 1 "$rc"; contains "untracked refusal names the tool" "check-ledger:" "$out"
same "the untracked refusal wrote nothing" "$before" "$(runo list)"
rm "$repo/untracked.txt"
echo more >>"$repo/kit/bin/tool-a"
check "record --index: a staged file that changed again" 1 "$(rec $dep --index)"
same "that refusal wrote nothing" "$before" "$(runo list)"
g add kit/bin/tool-a
check "record --index with the worktree equal to the index" 0 "$(rec $dep --index)"
check "record --index --tree" 0 "$(rec --tree --index)"
check "has --tree --index" 0 "$(has --tree --index)"
check "--index with --rev" "$EXIT_USAGE" "$(rcof key $dep --index --rev HEAD)"
g reset -q --hard HEAD

# --- guard: tests/run.sh and what it sources ---------------------------------------------------------------------------------------------
mkfix "$tmp/repog"
put tests/run.sh 'source "$(dirname "$0")/../kit/bin/lib.sh"'
put kit/bin/lib.sh 'echo lib'; put kit/bin/neighbour 'a tool beside lib.sh that nothing sources'
commit "a runner that sources a library"
out="$(runo guard)"; rc=$?; check "guard" 0 "$rc"
same "guard lists the runner and what it sources" "$(printf 'kit/bin/lib.sh\ntests/run.sh')" "$out"
same "guard --index lists the same" "$out" "$(runo guard --index)"

# --- a bare source name is the file in the sourcing file's own folder, as bash resolves "$(dirname "$0")/X" ---------------------
# Every suite sources "$(dirname "$0")/lib.sh". Matching the bare name lib.sh against every tracked lib.sh made kit/bin/lib.sh,
# and through its words and globs the whole kit, an input of every suite. A name with no file beside the sourcing file
# still matches any tracked file with that name.
mkfix "$tmp/repo5"
put tests/plain.test.sh 'source "$(dirname "$0")/lib.sh"'
put tests/far.test.sh 'source "$(dirname "$0")/far-lib.sh"'; put kit/bin/far-lib.sh 'far v1'
commit "a suite that sources its own lib.sh, and one whose helper lives elsewhere"
out="$(runo inputs tests/plain.test.sh)"; rc=$?; check "inputs tests/plain.test.sh" 0 "$rc"
notin_s() { ! grep -qxF "$2" <<<"$3" || { echo "  $1: $2 is an input"; fails=$((fails+1)); }; }
notin_s "the suite's own lib.sh, not kit/bin/lib.sh" kit/bin/lib.sh "$out"
grep -qxF tests/lib.sh <<<"$out" || { echo "  tests/lib.sh is not an input of plain"; fails=$((fails+1)); }
out="$(runo inputs tests/dep.test.sh)"
grep -qxF kit/bin/lib.sh <<<"$out" || { echo "  a tool in kit/bin that sources lib.sh still reaches kit/bin/lib.sh"; fails=$((fails+1)); }
out="$(runo inputs tests/far.test.sh)"
grep -qxF kit/bin/far-lib.sh <<<"$out" || { echo "  no far-lib.sh beside the suite: the name still matches kit/bin/far-lib.sh"; fails=$((fails+1)); }
check "record plain" 0 "$(rec tests/plain.test.sh)"
mutate kit/bin/lib.sh; check "kit/bin/lib.sh changed: the suite that never reaches it keeps its pass" 0 "$(has tests/plain.test.sh)"; undo

# --- suites in area folders: a helper in tests/lib/ is an input of the suites that source it, and "$(dirname "$0")/../lib/X" reaches tests/lib/X ----
mkfix "$tmp/repo6"
put tests/lib/lib.sh 'source "$(dirname "${BASH_SOURCE[0]}")/nested-lib.sh"'   # beside mkfix's tests/lib.sh
put tests/lib/nested-lib.sh 'nested v1'; put tests/lib/extra-lib.sh 'extra v1'; put tests/lib/unused-lib.sh 'unused v1'
put tests/area/one.test.sh 'source "$(dirname "$0")/../lib/lib.sh"'
put tests/area/two.test.sh 'source "$(dirname "$0")/../lib/extra-lib.sh"'
put bin/named-gate 'a gate that a suite names'; put bin/other-gate 'a gate that no suite names'
put tests/area/gate.test.sh '"$src/bin/named-gate"'
commit "suites one folder down"
out="$(runo inputs tests/area/one.test.sh)"
isin_s() { grep -qxF "$2" <<<"$3" || { echo "  $1: $2 is not an input"; fails=$((fails+1)); }; }
isin_s "a helper the suite sources" tests/lib/lib.sh "$out"
isin_s "a helper that a sourced helper sources in turn" tests/lib/nested-lib.sh "$out"
notin_s "a helper the suite never sources" tests/lib/extra-lib.sh "$out"
notin_s "a helper nobody sources" tests/lib/unused-lib.sh "$out"
notin_s "a gate no suite names" bin/other-gate "$out"
out="$(runo inputs tests/dep.test.sh)"; notin_s "the guard does not reach a top-level suite's helper" tests/lib/lib.sh "$out"
out="$(runo inputs tests/area/two.test.sh)"; isin_s "../lib/extra-lib.sh resolves" tests/lib/extra-lib.sh "$out"
out="$(runo inputs tests/area/gate.test.sh)"; isin_s "a bin/ script the suite names" bin/named-gate "$out"; notin_s "a bin/ script it does not name" bin/other-gate "$out"
out="$(runo inputs tests/area/one.test.sh)"; isin_s "tests/run.sh is an input of every suite" tests/run.sh "$out"
rec_all6() { rec tests/area/one.test.sh >/dev/null; rec tests/area/two.test.sh >/dev/null; rec tests/area/gate.test.sh >/dev/null; rec tests/dep.test.sh >/dev/null; }
rec_all6
valid6() { local s out="" miss; miss="$(runo missing tests/area/one.test.sh tests/area/two.test.sh tests/area/gate.test.sh tests/dep.test.sh)"; for s in one two gate; do grep -qxF "tests/area/$s.test.sh" <<<"$miss" || out="$out${out:+ }$s"; done; grep -qxF tests/dep.test.sh <<<"$miss" || out="$out${out:+ }dep"; echo "$out"; }
same "everything valid after record" "one two gate dep" "$(valid6)"
mutate tests/lib/lib.sh;        same "a helper the suite sources changed" "two gate dep" "$(valid6)"; undo
mutate tests/lib/nested-lib.sh; same "a helper a sourced helper sources changed" "two gate dep" "$(valid6)"; undo
mutate tests/lib/extra-lib.sh;  same "extra-lib.sh changed: only the suite that sources it loses the pass" "one gate dep" "$(valid6)"; undo
mutate tests/lib/unused-lib.sh; same "a helper nobody sources changed: no pass is lost" "one two gate dep" "$(valid6)"; undo
mutate bin/named-gate;          same "a bin/ script the suite names changed" "one two dep" "$(valid6)"; undo
mutate bin/other-gate;          same "a bin/ script no suite names changed: no pass is lost" "one two gate dep" "$(valid6)"; undo
mutate tests/run.sh;            same "tests/run.sh changed: every pass is lost" "" "$(valid6)"; undo
# a tool that sources ../lib/name: the suffix after the ../ still finds it
put kit/bin/up-tool 'source "$(dirname "$0")/../share/up-lib.sh"'; put kit/share/up-lib.sh 'up v1'
put tests/area/three.test.sh '"$src/kit/bin/up-tool"'; commit "a tool that sources one folder up"
out="$(runo inputs tests/area/three.test.sh)"; isin_s "../share/up-lib.sh resolves" kit/share/up-lib.sh "$out"

# --- the real suites that scan whole folders have every suite as an input ---------------
for scan in tests/delivery/rename-build-tour.test.sh tests/checks/fold-blast-radius-docs.test.sh; do
  n="$( ( cd "$src" && "$cl" inputs "$scan" ) | grep -c '^tests/.*\.test\.sh$')"
  total="$( ( cd "$src" && git ls-tree -r --name-only HEAD -- tests ) | grep -c '\.test\.sh$')"   # the committed tree, as check-ledger reads it
  same "$scan has every suite as an input" "$total" "$n"
done

# --- a suite that searches a whole top folder by its bare name (`kit` or `kit/`) declares it: `# reads: kit`. Its text cannot show the folder otherwise ---
while IFS= read -r s; do
  want="$(grep -vE '^[[:space:]]*#' "$src/$s" | grep -E '(grep +(-[A-Za-z]+ +)*-[A-Za-z]*r|git (-C [^ ]+ )?(grep|ls-files) )' | tr -s ' )' '\n\n' | grep -xE '(kit|bin|tests)/?' | tr -d / | sort -u)"
  for d in $want; do grep -qE "^# reads:.* $d( |\$)" "$src/$s" || { echo "  $s searches $d/ and has no '# reads: $d' line"; fails=$((fails+1)); }; done
done < <(cd "$src" && git ls-files 'tests/*.test.sh' | grep -vE '^tests/repo/(check-ledger|tests-affected)\.')
for s in tests/delivery/landing-title.test.sh tests/delivery/auto-merge-docs.test.sh tests/skills/kill-guard-docs.test.sh tests/install/standalone-agents.test.sh; do
  (cd "$src" && "$cl" inputs "$s") | grep -xF kit/docs/budgets.md >/dev/null || { echo "  $s reads kit/docs, and budgets.md is not an input"; fails=$((fails+1)); }
done

# --- Round 2 fixes -------------------------------------------------------------------------------------------------------------------
# A suite that reaches its inputs through a glob (kit/hooks/*/test.sh, kit/skills/*/SKILL.md, tests/*.test.sh): the tracked
# files that match a glob path the suite text contains are inputs. `*` stands for one path component (it does not cross a `/`);
# a glob that ends in `/` takes every tracked file below it.
mkfix "$tmp/repo4"
put kit/hooks/a/test.sh 'hook a'; put kit/hooks/b/test.sh 'hook b'
put kit/hooks/a/other.sh 'hook a other'; put kit/hooks/c.md 'hook notes'
put kit/hooks/a/deep/test.sh 'hook a deep'
put kit/other/a/test.sh 'not a hook'; put kit/other/file.txt 'not a hook either'
put kit/skills/x/SKILL.md 'skill x'; put kit/skills/y/SKILL.md 'skill y'
put kit/skills/x/README.md 'skill x readme'; put kit/skills/SKILL.md 'skills index'
put tests/notes.txt 'plain notes'; put tests/sub/z.test.sh 'a suite in a subfolder'
put tests/hooks1.test.sh 'for t in "$src"/kit/hooks/*/test.sh; do bash "$t"; done'
put tests/hooks2.test.sh 'bash kit/hooks/*/test.sh'
put tests/hooks3.test.sh 'for d in "$src"/kit/hooks/*/; do bash "$d/test.sh"; done'
put tests/skills.test.sh 'ls "$src"/kit/skills/*/SKILL.md'
put tests/sibs.test.sh 'for t in "$src"/tests/*.test.sh; do echo "$t"; done'
put tests/viatool.test.sh '"$src/kit/bin/runall"'
put kit/bin/runall 'for t in "$src"/kit/hooks/*/test.sh; do bash "$t"; done'
commit "suites that reach their inputs through globs"
isin() { grep -qxF "$2" <<<"$3" || { echo "  $1: $2 is not an input"; fails=$((fails+1)); }; }
notin() { ! grep -qxF "$2" <<<"$3" || { echo "  $1: $2 is an input"; fails=$((fails+1)); }; }

for gs in tests/hooks1.test.sh tests/hooks2.test.sh; do
  out="$(runo inputs $gs)"; rc=$?; check "inputs $gs" 0 "$rc"
  isin "glob kit/hooks/*/test.sh ($gs)" kit/hooks/a/test.sh "$out"
  isin "glob kit/hooks/*/test.sh ($gs)" kit/hooks/b/test.sh "$out"
  notin "glob kit/hooks/*/test.sh ($gs): another file name" kit/hooks/a/other.sh "$out"
  notin "glob kit/hooks/*/test.sh ($gs): a file one level up" kit/hooks/c.md "$out"
  notin "glob kit/hooks/*/test.sh ($gs): * does not cross a /" kit/hooks/a/deep/test.sh "$out"
  notin "glob kit/hooks/*/test.sh ($gs): another directory" kit/other/a/test.sh "$out"
  notin "glob kit/hooks/*/test.sh ($gs): another directory" kit/other/file.txt "$out"
done
gs=tests/hooks1.test.sh
check "record $gs" 0 "$(rec $gs)"; check "$gs has a pass" 0 "$(has $gs)"
mutate kit/hooks/a/test.sh;  check "a hook test changed: the glob suite loses the pass" 1 "$(has $gs)"; undo
mutate kit/hooks/b/test.sh;  check "another hook test changed: the glob suite loses the pass" 1 "$(has $gs)"; undo
mutate kit/hooks/a/other.sh; check "a file that does not match the glob keeps the pass" 0 "$(has $gs)"; undo
mutate kit/hooks/c.md;       check "a file one level up keeps the pass" 0 "$(has $gs)"; undo
mutate kit/other/a/test.sh;  check "a file in an unrelated directory keeps the pass" 0 "$(has $gs)"; undo
check "$gs: pass again after the undos" 0 "$(has $gs)"

# a glob ending in `/`: every tracked file below it
gs=tests/hooks3.test.sh
out="$(runo inputs $gs)"; rc=$?; check "inputs $gs" 0 "$rc"
for f in kit/hooks/a/test.sh kit/hooks/b/test.sh kit/hooks/a/other.sh kit/hooks/a/deep/test.sh; do isin "glob kit/hooks/*/ ($gs)" "$f" "$out"; done
notin "glob kit/hooks/*/ ($gs): another directory" kit/other/a/test.sh "$out"
notin "glob kit/hooks/*/ ($gs): another directory" kit/skills/x/SKILL.md "$out"
check "record $gs" 0 "$(rec $gs)"
mutate kit/hooks/a/other.sh; check "a file below the directory glob changed: no pass" 1 "$(has $gs)"; undo
mutate kit/hooks/b/test.sh;  check "a test below the directory glob changed: no pass" 1 "$(has $gs)"; undo
mutate kit/other/file.txt;   check "the directory glob does not drag in kit/other: the pass stays" 0 "$(has $gs)"; undo

# the same rule for a fixed name after the star, and for a star in the file name
gs=tests/skills.test.sh
out="$(runo inputs $gs)"; rc=$?; check "inputs $gs" 0 "$rc"
isin "glob kit/skills/*/SKILL.md" kit/skills/x/SKILL.md "$out"; isin "glob kit/skills/*/SKILL.md" kit/skills/y/SKILL.md "$out"
notin "glob kit/skills/*/SKILL.md: another file name" kit/skills/x/README.md "$out"
notin "glob kit/skills/*/SKILL.md: * is one path component, so not kit/skills/SKILL.md" kit/skills/SKILL.md "$out"
check "record $gs" 0 "$(rec $gs)"
mutate kit/skills/y/SKILL.md;  check "a skill file changed: no pass" 1 "$(has $gs)"; undo
mutate kit/skills/x/README.md; check "a skill readme changed: the pass stays" 0 "$(has $gs)"; undo
gs=tests/sibs.test.sh
out="$(runo inputs $gs)"; rc=$?; check "inputs $gs" 0 "$rc"
isin "glob tests/*.test.sh" tests/dep.test.sh "$out"; isin "glob tests/*.test.sh" tests/other.test.sh "$out"
notin "glob tests/*.test.sh: another extension" tests/notes.txt "$out"
notin "glob tests/*.test.sh: * does not cross a /" tests/sub/z.test.sh "$out"
check "record $gs" 0 "$(rec $gs)"
mutate tests/other.test.sh; check "a suite the glob names changed: no pass" 1 "$(has $gs)"; undo
mutate tests/notes.txt;     check "a file the glob does not match keeps the pass" 0 "$(has $gs)"; undo
mutate tests/sub/z.test.sh; check "a file in a subfolder keeps the pass" 0 "$(has $gs)"; undo

# through a tool the suite runs: the glob is in the tool's text (a guess at the owner's wish; the brief marks it optional)
gs=tests/viatool.test.sh
out="$(runo inputs $gs)"; rc=$?; check "inputs $gs" 0 "$rc"
isin "glob in a tool the suite runs" kit/bin/runall "$out"
isin "glob in a tool the suite runs" kit/hooks/a/test.sh "$out"
notin "glob in a tool the suite runs: a file that does not match" kit/hooks/a/other.sh "$out"
check "record $gs" 0 "$(rec $gs)"
mutate kit/hooks/b/test.sh; check "a hook test changed: the suite that runs the tool loses the pass" 1 "$(has $gs)"; undo

# --- a suite that names a tracked folder reads what is in it (`find "$src/kit/notes"`, `add_tree "$src/kit/notes"`) ----------------
put kit/notes/one.md 'one'; put kit/notes/deep/two.md 'two'; put kit/notes-old/three.md 'three'
put tests/folder.test.sh 'find "$src/kit/notes" -type f'
put tests/folder-slash.test.sh 'for n in one; do cat "$src/kit/notes/$n.md"; done'
put tests/folder-word.test.sh 'for d in kit/notes; do ls "$src/$d"; done'
printf '#!/bin/sh\n# kit/notes is not read here\necho ok\n' >"$repo/tests/folder-comment.test.sh"
put tests/folder-dot.test.sh 'cp -R "$src"/kit/notes/. "$tmp/"'
put tests/folder-reads.test.sh '# reads: docs-x kit/notes'
put tests/lib/copies.sh 'cp -R "$src/kit/notes" "$tmp/"'; put tests/folder-lib.test.sh 'source "$(dirname "$0")/lib/copies.sh"'
put tests/folder-top.test.sh 'cp -R "$src/kit/." "$tmp/"'
put tests/folder-top-reads.test.sh '# reads: kit'
put tests/folder-top-bare.test.sh 'mkdir -p "$tmp/kit"; echo kit'
commit "suites that name a folder"
for t in folder folder-slash folder-word folder-dot folder-reads folder-lib; do
  out="$(runo inputs tests/$t.test.sh)"
  isin "$t: a file in the folder" kit/notes/one.md "$out"
  isin "$t: a file in a folder below it" kit/notes/deep/two.md "$out"
  notin "$t: a folder whose name only starts the same" kit/notes-old/three.md "$out"
done
out="$(runo inputs tests/folder-comment.test.sh)"; notin "a folder named in a comment only" kit/notes/one.md "$out"
for t in folder-top folder-top-reads; do out="$(runo inputs tests/$t.test.sh)"; isin "$t: the whole top folder" kit/notes/deep/two.md "$out"; done
out="$(runo inputs tests/folder-top-bare.test.sh)"; notin "a top folder that is not the repo's own names no file" kit/notes/one.md "$out"
check "record the folder suite" 0 "$(rec tests/folder.test.sh)"
mutate kit/notes/deep/two.md; check "a file in the folder changed: the suite loses its pass" 1 "$(has tests/folder.test.sh)"; undo
mutate kit/notes-old/three.md; check "a file in another folder changed: the suite keeps its pass" 0 "$(has tests/folder.test.sh)"; undo
put kit/notes/four.md 'four'; commit "a new file in the folder"; check "a file added to the folder: the suite loses its pass" 1 "$(has tests/folder.test.sh)"; undo

# a suite whose helper builds the path of a program: `# reads:` in the suite makes the program an input, and the helper is one too
put kit/templates/sample/check.mjs 'program v1'; put tests/shape/lib/project.sh 'readonly CHECK="$src/kit/templates/$KIND/check.mjs"'
printf '# reads: kit/templates/sample\nsource "$(dirname "$0")/lib/project.sh"\n' >"$repo/tests/shape/one.test.sh"
commit "suites with a helper of their own"; shape=tests/shape/one.test.sh
check "record $shape" 0 "$(rec $shape)"
mutate tests/shape/lib/project.sh; check "only the helper changed: the suite loses its pass" 1 "$(has $shape)"; undo
mutate kit/templates/sample/check.mjs; check "the program its helper names changed: the suite loses its pass" 1 "$(has $shape)"; undo
mutate kit/docs/zzz.md; check "an unrelated file changed: the suite keeps its pass" 0 "$(has $shape)"; undo

# --- a tool's glob over every file under bin/ loads none of them; a suite's own glob and a name still do ------------------------------
# A hook config or a layout scanner that says `bin/*` is a filter, not a load: a text file under bin/ that only such a tool reaches
# does not move the suite's key. The suite's own `bin/*`, a name in the suite, and a script the tool names still do.
mkfix "$tmp/repo4"
put kit/bin/filter-tool 'for f in bin/*; do echo "$f"; done; exec "$here/tool-named"'
put kit/bin/tool-named 'echo named'
put bin/words.txt 'a text file under bin/'
put tests/filter.test.sh '"$src/kit/bin/filter-tool"'
put tests/own-glob.test.sh 'ls bin/*'
put tests/names.test.sh 'cat bin/words.txt'
commit "a tool with a bin/ glob, a suite with its own"
for t in filter own-glob names; do
  check "record $t" 0 "$(rec tests/$t.test.sh)"
done
out="$(runo inputs tests/filter.test.sh)"
notin "tool glob over bin/: the text file is not an input" bin/words.txt "$out"
isin "tool glob over bin/: the script the tool names still is" kit/bin/tool-named "$out"
out="$(runo inputs tests/own-glob.test.sh)"; isin "a suite's own bin/ glob loads the text file" bin/words.txt "$out"
out="$(runo inputs tests/names.test.sh)"; isin "a suite that names the text file loads it" bin/words.txt "$out"
mutate bin/words.txt
check "bin/words.txt changed: the tool-glob suite keeps its pass" 0 "$(has tests/filter.test.sh)"
check "bin/words.txt changed: the suite with its own glob loses its pass" 1 "$(has tests/own-glob.test.sh)"
check "bin/words.txt changed: the suite that names it loses its pass" 1 "$(has tests/names.test.sh)"; undo
mutate kit/bin/tool-named
check "the script the tool names changed: the tool-glob suite loses its pass" 1 "$(has tests/filter.test.sh)"; undo

# --- a tool under bin/ reached by its name, and the scripts a fixture copies ------------------------
# kit/bin/doctor runs "$kit/../bin/$NAME" with NAME=tool: the word `tool` names bin/tool, which is no file beside doctor. And a suite
# that calls `fixture` runs doctor in a repo holding a copy of every script under bin/.
mkfix "$tmp/repo5"
put kit/bin/doctor 'NAME=tool
"$kit/../bin/$NAME"'
put bin/tool 'tool v1'
put tests/names-tool.test.sh '"$src/kit/bin/doctor"'
put tests/fix.test.sh 'fixture; "$repo/bin/anything"'
put tests/nofix.test.sh '"$src/kit/bin/other"'
put bin/script-sh '#!/bin/sh
echo script v1'
put bin/notes.txt 'a text file no script names'
commit "a doctor that names bin/tool, a fixture suite"
put bin/exec-bit 'no shebang'; chmod +x "$repo/bin/exec-bit"; commit "an executable without a shebang"
for t in names-tool fix nofix; do check "record $t" 0 "$(rec tests/$t.test.sh)"; done
out="$(runo inputs tests/names-tool.test.sh)"
isin "a word naming bin/tool brings it in" bin/tool "$out"
mutate bin/tool
check "bin/tool changed: the suite that runs doctor loses its pass" 1 "$(has tests/names-tool.test.sh)"
check "bin/tool changed: a suite that never names it keeps its pass" 0 "$(has tests/nofix.test.sh)"; undo
out="$(runo inputs tests/fix.test.sh)"
isin "a fixture suite has a script with a shebang" bin/script-sh "$out"
isin "a fixture suite has an executable file" bin/exec-bit "$out"
notin "a fixture suite has no text file nobody names" bin/notes.txt "$out"
out="$(runo inputs tests/nofix.test.sh)"; notin "a suite without fixture has no bin/ script" bin/script-sh "$out"
for f in bin/script-sh bin/exec-bit; do
  mutate "$f"; check "$f changed: the fixture suite loses its pass" 1 "$(has tests/fix.test.sh)"
  check "$f changed: the suite without fixture keeps its pass" 0 "$(has tests/nofix.test.sh)"; undo
done
mutate bin/notes.txt; check "a bin/ text file no script names changed: the fixture suite keeps its pass" 0 "$(has tests/fix.test.sh)"; undo

# --- git still writes after tar has read the end of the archive ------------------------------------------------------------------
# A slow `git archive`: the archive, a pause, then more padding. tar stops at the end marker, so through a pipe git dies of
# SIGPIPE and pipefail made that "cannot extract". check-ledger unpacks a file, where a late write harms nothing.
mkfix "$tmp/repot"
slow="$tmp/slowgit"; mkdir -p "$slow"
readonly LATE_SECONDS=1 LATE_BYTES=1048576
printf '#!/bin/bash\n"%s" "$@" || exit\nfor a in "$@"; do if [ "$a" = archive ]; then sleep %s; exec head -c %s /dev/zero; fi; done\n' \
  "$(command -v git)" "$LATE_SECONDS" "$LATE_BYTES" >"$slow/git"; chmod +x "$slow/git"
out="$(PATH="$slow:$PATH" runb key tests/dep.test.sh)"; rc=$?; check "a late write after the archive: key" 0 "$rc"
same "a late write after the archive changes no key" "$(runo key tests/dep.test.sh)" "$out"

exit "$fails"
