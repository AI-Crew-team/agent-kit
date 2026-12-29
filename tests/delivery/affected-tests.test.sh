#!/usr/bin/env bash
# kit/bin/gates/affected-tests [--base REF | FILE...]: lists the existing test files a change can break, in a throwaway repo
# with an adapter. File names are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NO_TEST_PATHS=2
readonly PAIR=2 CAP=3 DEFAULT_CAP=30 OVER_DEFAULT=31 TEXT_CAP=40 SUMMARY_LINES=2 FOUR=4 EXIT_BAD_VALUE=2 MANY=12 SMALL_CAP=5 READ_PASSES=2 NO_COUNT=999999
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
at="$src/kit/bin/gates/affected-tests"
repo="$tmp/repo"; mkdir -p "$repo"
git_() { git -C "$repo" -c user.name=t -c user.email=t@example.com "$@"; }
put() { mkdir -p "$(dirname "$repo/$1")"; printf '%s\n' "$2" >"$repo/$1"; }
run() { (cd "$repo" && "$at" "$@" 2>&1); }
TAB=$'\t'

git_ init -q -b main
put agent-kit.json '{"test_paths": ["tests/**"], "scan_tests": ["tests/scan-all.test.sh"]}'
put src/widget.sh '# widget'
put src/gadget.sh '# gadget'
put src/a+b.sh '# plus'
put src/aab.sh '# not plus'
put src/pre.sh '# prefix'
put src/lonely.sh '# nobody uses it'
put tests/direct.test.sh 'source ../src/widget.sh'
put tests/noext.test.sh 'require "src/gadget"'
put tests/fixture.sh 'cp src/widget.sh /tmp/x'
put tests/uses-fixture-1.test.sh 'source ./fixture.sh'
put tests/uses-fixture-2.test.sh 'source tests/fixture.sh'
put tests/two-away.test.sh 'source ./uses-fixture-1.test.sh'
put tests/scan-all.test.sh 'for f in src/*; do :; done'
put tests/regex.test.sh 'source src/a+b.sh'
put tests/longword.test.sh 'source src/prefix-tool.sh'
put tests/unrelated.test.sh 'echo hello'
git_ add -A; git_ commit -q -m base
base="$(git_ rev-parse HEAD)"

out="$(run src/widget.sh)"; rc=$?; check "exit 0" 0 "$rc"
contains "direct import" "tests/direct.test.sh${TAB}names src/widget.sh" "$out"
contains "fixture itself" "tests/fixture.sh${TAB}names src/widget.sh" "$out"
contains "fixture user 1" "tests/uses-fixture-1.test.sh${TAB}uses fixture tests/fixture.sh" "$out"
contains "fixture user 2" "tests/uses-fixture-2.test.sh${TAB}uses fixture tests/fixture.sh" "$out"
lacks "two levels away" "two-away" "$out"
contains "scan test listed" "tests/scan-all.test.sh${TAB}repo-wide scan" "$out"
lacks "unrelated test" "unrelated" "$out"
[ "$(printf '%s\n' "$out" | sort)" = "$out" ] || { echo "  output is not sorted"; fails=$((fails+1)); }

out="$(run src/gadget.sh)"
contains "path without extension" "tests/noext.test.sh${TAB}names src/gadget.sh" "$out"
out="$(run src/lonely.sh)"
contains "scan test for an unrelated change" "tests/scan-all.test.sh${TAB}repo-wide scan" "$out"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { echo "  an unrelated change lists more than the scan test"; fails=$((fails+1)); }

out="$(run src/a+b.sh)"
contains "regex characters match themselves" "tests/regex.test.sh${TAB}names src/a+b.sh" "$out"
out="$(run src/aab.sh)"; lacks "regex characters do not match others" "regex.test" "$out"

out="$(run src/pre.sh)"; lacks "a base name inside a longer word" "longword" "$out"

# One line per test file, reasons joined.
put tests/both.test.sh 'source src/widget.sh; source src/gadget.sh'
git_ add -A; git_ commit -q -m both
out="$(run src/widget.sh src/gadget.sh)"
n="$(printf '%s\n' "$out" | /usr/bin/grep -c 'tests/both.test.sh')"; [ "$n" = 1 ] || { echo "  both.test.sh listed $n times"; fails=$((fails+1)); }
contains "reasons joined" "names src/gadget.sh; names src/widget.sh" "$out"

# A changed test file is not listed for itself.
out="$(run tests/direct.test.sh)"; lacks "not listed for itself" "tests/direct.test.sh${TAB}" "$out"

# --base: the files changed in REF...HEAD.
put src/widget.sh '# widget changed'; git_ add -A; git_ commit -q -m change
out="$(run --base "$base")"; rc=$?; check "--base exit" 0 "$rc"
contains "--base lists the importer" "tests/direct.test.sh${TAB}names src/widget.sh" "$out"
lacks "--base ignores unchanged files" "names src/gadget.sh" "$out"

# --base with a non-ASCII file name: git must not C-quote it.
put src/é.sh '# accent'; put tests/accent.test.sh 'source ../src/é.sh'
git_ add -A; git_ commit -q -m accent
put src/é.sh '# accent changed'; git_ add -A; git_ commit -q -m accent2
out="$(run --base HEAD~1)"
contains "--base with a non-ASCII name" "tests/accent.test.sh${TAB}names src/é.sh" "$out"

# The full path matches on any line; the line filter is for the bare base name only.
put foo.sh '# root file'; put tests/rootfull.test.sh 'bash foo.sh'
put src/deep/zed.sh '# zed'; put tests/pathnoext.test.sh 'run src/deep/zed now'
git_ add -A; git_ commit -q -m root
out="$(run foo.sh)"; contains "full path on a line with no quote" "tests/rootfull.test.sh${TAB}names foo.sh" "$out"
out="$(run src/deep/zed.sh)"; contains "path without extension on any line" "tests/pathnoext.test.sh${TAB}names src/deep/zed.sh" "$out"

# The base name counts only as the last segment of a path or module string.
put src/index.ts '// index'
put tests/ix-rel.test.ts "import x from './index'"
put tests/ix-path.test.ts 'import x from "../src/index.ts"'
put tests/ix-bare.test.ts "import x from 'index'"
put tests/ix-source.test.sh 'source lib/index.sh'
put tests/ix-sentence.test.ts "it('renders the index page', () => {})"
put tests/ix-fake-fixture.test.ts "import './ix-sentence.test'"
git_ add -A; git_ commit -q -m ix
out="$(run src/index.ts)"
contains "base name after ./ and before a quote" "tests/ix-rel.test.ts${TAB}names src/index.ts" "$out"
contains "base name in a quoted path with extension" "tests/ix-path.test.ts${TAB}names src/index.ts" "$out"
contains "base name directly after a quote" "tests/ix-bare.test.ts${TAB}names src/index.ts" "$out"
contains "base name after / with extension to line end" "tests/ix-source.test.sh${TAB}names src/index.ts" "$out"
lacks "base name inside a sentence in quotes" "ix-sentence" "$out"
lacks "a false match is no fixture" "ix-fake-fixture" "$out"

# scan_tests: an entry outside test_paths is listed too; an entry that is no tracked file warns on stderr, exit 0.
put agent-kit.json '{"test_paths": ["tests/**"], "scan_tests": ["checks/scan-extra.sh", "checks/missing.sh"]}'
put checks/scan-extra.sh 'echo scan'
git_ add -A; git_ commit -q -m scanextra
out="$(cd "$repo" && "$at" src/lonely.sh 2>/dev/null)"; rc=$?; check "scan entry outside test_paths: exit" 0 "$rc"
contains "scan entry outside test_paths is listed" "checks/scan-extra.sh${TAB}repo-wide scan" "$out"
lacks "an untracked scan entry is not listed" "missing.sh" "$out"
err="$(cd "$repo" && "$at" src/lonely.sh 2>&1 >/dev/null)"
contains "an untracked scan entry warns on stderr" "checks/missing.sh" "$err"
[ "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" = 1 ] || { echo "  more than one warning: $err"; fails=$((fails+1)); }
out="$(run checks/scan-extra.sh)"; lacks "a scan entry that is the only changed file" "scan-extra.sh${TAB}" "$out"

# Nothing affected: no output, exit 0 (a repo with no scan test).
put agent-kit.json '{"test_paths": ["tests/**"]}'
out="$(run src/lonely.sh)"; rc=$?; check "nothing affected" 0 "$rc"; [ -z "$out" ] || { echo "  nothing affected printed: $out"; fails=$((fails+1)); }

# No test_paths: exit 2 naming the key.
put agent-kit.json '{}'
out="$(run src/widget.sh)"; rc=$?; check "no test_paths" "$EXIT_NO_TEST_PATHS" "$rc"; contains "names the key" "test_paths" "$out"

# affected_tests_max: a changed file that more than N test files name is one summary line. A second repo with N = 3.
# The reference is the script as it was before the key, kept in a throwaway copy beside lib.sh.
old="$tmp/old"; mkdir -p "$old"; cp "$src/kit/bin/lib.sh" "$old/lib.sh"
cp "$src/tests/fixtures/affected-tests-before-max.sh" "$old/affected-tests"; chmod +x "$old/affected-tests"
r2="$tmp/repo2"; mkdir -p "$r2"
g2() { git -C "$r2" -c user.name=t -c user.email=t@example.com "$@"; }
put2() { mkdir -p "$(dirname "$r2/$1")"; printf '%s\n' "$2" >"$r2/$1"; }
run2() { (cd "$r2" && "$at" "$@" 2>&1); }
g2 init -q -b main
put2 agent-kit.json "{\"test_paths\": [\"tests/**\"], \"scan_tests\": [\"tests/scan-all.test.sh\"], \"affected_tests_max\": $CAP}"
for n in sa sb sc co sd se; do put2 "src/$n.ts" "// $n"; done
for i in $(seq 1 $FOUR); do put2 "tests/a$i.test.ts" "import '../src/sa'"; done
put2 tests/scan-all.test.sh 'for f in src/sa.ts; do :; done'
for i in $(seq 1 $CAP); do put2 "tests/b$i.test.ts" "import '../src/sb'"; done
for i in $(seq 1 $CAP); do put2 "tests/c$i.test.ts" "import '../src/sc'"; done
put2 tests/c4.test.ts "import '../src/sc'; import '../src/co'"
put2 tests/fxd.ts "import '../src/sd'"
for i in $(seq 1 $CAP); do put2 "tests/d$i.test.ts" "import '../src/sd'"; done
for i in $(seq 1 $FOUR); do put2 "tests/ud$i.test.ts" "import './fxd.ts'"; done
put2 tests/fxe.ts "import '../src/se'"
for i in $(seq 1 $CAP); do put2 "tests/e$i.test.ts" "import '../src/se'"; done
for i in $(seq 1 $PAIR); do put2 "tests/ue$i.test.ts" "import './fxe.ts'"; done
g2 add -A; g2 commit -q -m base

out="$(run2 src/sa.ts)"; rc=$?; check "shared file: exit" 0 "$rc"
contains "shared file: one summary line" "src/sa.ts${TAB}named by 5 test files" "$out"
lacks "shared file: its tests are not listed" "tests/a1.test.ts" "$out"
contains "scan test stays listed, without the shared file" "tests/scan-all.test.sh${TAB}repo-wide scan" "$out"
lacks "scan test reason leaves out the shared file" "names src/sa.ts" "$out"
[ "$(printf '%s\n' "$out" | head -1)" = "src/sa.ts${TAB}named by 5 test files" ] || { echo "  summary line is not first: $out"; fails=$((fails+1)); }

out="$(run2 src/sb.ts)"
contains "exactly N tests: listed as before" "tests/b3.test.ts${TAB}names src/sb.ts" "$out"
lacks "exactly N tests: no summary" "named by" "$out"

out="$(run2 src/sc.ts src/co.ts)"
contains "shared and other changed file: summary" "src/sc.ts${TAB}named by 4 test files" "$out"
contains "test keeps its line for the non-shared file" "tests/c4.test.ts${TAB}names src/co.ts" "$out"
lacks "test reason leaves out the shared file" "tests/c4.test.ts${TAB}names src/co.ts; " "$out"
lacks "other tests of the shared file are not listed" "tests/c1.test.ts" "$out"

out="$(run2 src/sd.ts)"
contains "fixture of a shared file keeps its line" "tests/fxd.ts${TAB}names src/sd.ts" "$out"
contains "fixture used by more than N: one line" "tests/fxd.ts${TAB}used by 4 test files" "$out"
lacks "fixture users are not listed" "tests/ud1.test.ts" "$out"
contains "fixture case: shared summary" "src/sd.ts${TAB}named by 4 test files" "$out"
[ "$(printf '%s\n' "$out" | sed -n '1,2p' | /usr/bin/grep -c "${TAB}\(named by\|used by\) ")" = "$SUMMARY_LINES" ] || { echo "  summary lines are not first: $out"; fails=$((fails+1)); }

out="$(run2 src/se.ts)"
contains "fixture of a shared file: still a line" "tests/fxe.ts${TAB}names src/se.ts" "$out"
contains "fixture used by N or fewer: users listed" "tests/ue2.test.ts${TAB}uses fixture tests/fxe.ts" "$out"
lacks "fixture used by N or fewer: no summary" "used by" "$out"

# Without the key the cap is 30.
r3="$tmp/repo3"; mkdir -p "$r3"
g3() { git -C "$r3" -c user.name=t -c user.email=t@example.com "$@"; }
g3 init -q -b main
printf '%s\n' '{"test_paths": ["tests/**"]}' >"$r3/agent-kit.json"
mkdir -p "$r3/src" "$r3/tests"; echo '// big' >"$r3/src/big.ts"; echo '// small' >"$r3/src/small.ts"
for i in $(seq 1 $OVER_DEFAULT); do echo "import '../src/big'" >"$r3/tests/t$i.test.ts"; done
for i in $(seq 1 $DEFAULT_CAP); do echo "import '../src/small'" >"$r3/tests/s$i.test.ts"; done
g3 add -A; g3 commit -q -m base
out="$(cd "$r3" && "$at" src/big.ts 2>&1)"
[ "$out" = "src/big.ts${TAB}named by $OVER_DEFAULT test files" ] || { echo "  default cap, 31 tests: $out"; fails=$((fails+1)); }
out="$(cd "$r3" && "$at" src/small.ts 2>&1)"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = "$DEFAULT_CAP" ] || { echo "  default cap, 30 tests: not the default cap"; fails=$((fails+1)); }
lacks "default cap, 30 tests: no summary" "named by" "$out"

BAD_FRACTION=2.5   # not a whole number
# A bad value: exit 2 naming the key.
for bad in 0 -1 $BAD_FRACTION '"abc"' false; do
  printf '{"test_paths": ["tests/**"], "affected_tests_max": %s}\n' "$bad" >"$r3/agent-kit.json"
  out="$(cd "$r3" && "$at" src/big.ts 2>&1)"; rc=$?
  check "bad affected_tests_max $bad" "$EXIT_BAD_VALUE" "$rc"; contains "bad value $bad names the key" "affected_tests_max" "$out"
done
printf '{"test_paths": ["tests/**"], "affected_tests_max": "%s"}\n' "$TEXT_CAP" >"$r3/agent-kit.json"
out="$(cd "$r3" && "$at" src/big.ts 2>&1)"; rc=$?
check "a whole number written as text is fine" 0 "$rc"; lacks "text number 40 applies" "named by" "$out"

# No shared file: the output is the one the script printed before the key (r2 with a high cap, repo with the default).
put2 agent-kit.json "{\"test_paths\": [\"tests/**\"], \"scan_tests\": [\"tests/scan-all.test.sh\"], \"affected_tests_max\": $CAP}"
for args in "src/sb.ts" "src/co.ts" "src/sb.ts src/co.ts"; do
  new_out="$(cd "$r2" && "$at" $args 2>&1)"; old_out="$(cd "$r2" && "$old/affected-tests" $args 2>&1)"
  [ "$new_out" = "$old_out" ] || { echo "  output differs from before for: $args"; fails=$((fails+1)); }
done
put agent-kit.json '{"test_paths": ["tests/**"], "scan_tests": ["checks/scan-extra.sh", "checks/missing.sh"]}'
for args in "src/widget.sh src/gadget.sh" "src/index.ts" "foo.sh" "src/deep/zed.sh" "src/é.sh" "src/pre.sh" "src/a+b.sh" "tests/direct.test.sh"; do
  new_out="$(cd "$repo" && "$at" $args 2>&1)"; old_out="$(cd "$repo" && "$old/affected-tests" $args 2>&1)"
  [ -n "$new_out" ] || [ "$args" = "src/pre.sh" ] || [ "$args" = "tests/direct.test.sh" ] || { echo "  nothing printed for: $args"; fails=$((fails+1)); }
  [ "$new_out" = "$old_out" ] || { echo "  output differs from before in the first repo for: $args"; fails=$((fails+1)); }
done

# A fixture used by N or fewer test files, and no shared file: the same output as before the key.
put2 src/sf.ts '// sf'; put2 tests/fxf.ts "import '../src/sf'"; put2 tests/f1.test.ts "import '../src/sf'"
for i in $(seq 1 $CAP); do put2 "tests/uf$i.test.ts" "import './fxf.ts'"; done
g2 add -A; g2 commit -q -m under
new_out="$(cd "$r2" && "$at" src/sf.ts 2>&1)"; old_out="$(cd "$r2" && "$old/affected-tests" src/sf.ts 2>&1)"
[ "$new_out" = "$old_out" ] || { echo "  fixture under the cap differs from before"; fails=$((fails+1)); }
contains "fixture under the cap: users listed" "tests/uf3.test.ts${TAB}uses fixture tests/fxf.ts" "$new_out"

# A fixture used by more than N, no shared file: the fixture line replaces its users, there is no `named by` line.
put2 src/sx.ts '// sx'; put2 tests/fx.ts "import '../src/sx'"; put2 tests/x1.test.ts "import '../src/sx'"
for i in $(seq 1 $FOUR); do put2 "tests/ux$i.test.ts" "import './fx.ts'"; done
g2 add -A; g2 commit -q -m over
out="$(run2 src/sx.ts)"
[ "$(printf '%s\n' "$out" | head -1)" = "tests/fx.ts${TAB}used by 4 test files" ] || { echo "  fixture over the cap: no summary first: $out"; fails=$((fails+1)); }
contains "fixture over the cap keeps its names line" "tests/fx.ts${TAB}names src/sx.ts" "$out"
lacks "fixture over the cap: users not listed" "ux1" "$out"
lacks "fixture over the cap: no named by line" "named by" "$out"

# Work count: each test file is read at most twice, so nothing rereads the files once per name. This guards the read count only;
# it does not measure the per-name search cost inside a read.
r4="$tmp/repo4"; mkdir -p "$r4/src" "$r4/tests"
g4() { git -C "$r4" -c user.name=t -c user.email=t@example.com "$@"; }
g4 init -q -b main
printf '{"test_paths": ["tests/**"], "affected_tests_max": %s}\n' "$SMALL_CAP" >"$r4/agent-kit.json"
echo '// core' >"$r4/src/core.ts"
for i in $(seq 1 $MANY); do echo "import '../src/core'" >"$r4/tests/n$i.test.ts"; done
for i in $(seq 1 $MANY); do echo "import './n$i.test.ts'" >"$r4/tests/m$i.test.ts"; done
g4 add -A; g4 commit -q -m many
files_n=$((PAIR * MANY))
err="$(cd "$r4" && AFFECTED_TESTS_COUNT_READS=1 "$at" src/core.ts 2>&1 >/dev/null)"
reads="$(printf '%s\n' "$err" | sed -n 's/^affected-tests: reads \([0-9][0-9]*\)$/\1/p')"
[ -n "$reads" ] || { echo "  no read count on stderr: $err"; fails=$((fails+1)); reads=$NO_COUNT; }
[ "$reads" -le $((READ_PASSES * files_n)) ] || { echo "  $reads reads for $files_n test files (at most $((READ_PASSES * files_n)); a test file is read more than twice, so something rereads files once per name. This count does not cover the per-name search cost)"; fails=$((fails+1)); }
out="$(cd "$r4" && "$at" src/core.ts 2>&1)"
lacks "no counter without the switch" "reads" "$out"

[ "$fails" = 0 ] && echo "affected-tests: all tests pass"
exit "$fails"
