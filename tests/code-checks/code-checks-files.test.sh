#!/usr/bin/env bash
# code-checks.mjs literals: which files are read, settings in agent-kit.json and --config, the Python text mode, the shell
# scan, and the ways it cannot run without a JavaScript linter in play.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly TWO=2 THREE=3 FOUR=4 FIVE=5 SIX=6

# the Go file of the shell-scan repository needs `go`
go_root="$(PATH="$HOST_PATH" go env GOROOT 2>/dev/null)" || go_root=""
[ -x "$go_root/bin/go" ] || { echo "  go is not available"; exit 1; }
ln -s "$go_root/bin/go" "$tmp/bin/go"
readonly GO_PROCS=2
export GOMAXPROCS="$GO_PROCS" GOTOOLCHAIN=local GOPROXY=off
unset GOFLAGS GOWORK

new_repo files
put .gitignore 'ignored/'
for path in tracked.py untracked.py ignored/x.py node_modules/p/x.py gen/x.py; do calls "$path" open 1; done
git -C "$R" add .gitignore tracked.py
run
finds "a tracked file" "tracked.py:1"
finds "an untracked file" "untracked.py:1"
finds "gen/ is read until excluded" "gen/x.py:1"
for path in ignored/x.py node_modules/p/x.py; do no_path "left out: $path" "$path"; done
settings '{"code_checks":{"literals":{"exclude":["gen/**"]}}}'
run
no_path "excluded by the settings" gen/x.py
finds "the rest stays" "tracked.py:1"

# a folder with the name of build output or checked-in code: what git tracks there is read, also under an ignore rule
readonly OUTPUT_FOLDERS=(build dist coverage vendor .output .nuxt deep/build deep/vendor)
new_repo output
put .gitignore 'dist/'
for folder in "${OUTPUT_FOLDERS[@]}"; do calls "$folder/x.py" open 1; done
git -C "$R" add -f .
run
for folder in "${OUTPUT_FOLDERS[@]}"; do finds "tracked in $folder/" "$folder/x.py:1"; done
total "tracked files in output folders" "${#OUTPUT_FOLDERS[@]}"
lacks "nothing skipped, no note" "$NOTE_PREFIX" "$out"
settings '{"code_checks":{"literals":{"exclude":["{build,dist,coverage,vendor,.output,.nuxt}/**","deep/**"]}}}'
run
clean "exclude leaves them out"
lacks "an exclusion is no note" "$NOTE_PREFIX" "$out"
rm -f "${R:?}/$CONFIG_NAME"
git -C "$R" rm -rq --cached build vendor
put build/notes.txt 'no code'
run
no_path "untracked in build/" build/x.py
no_path "untracked in vendor/" vendor/x.py
finds "the same name elsewhere" "deep/build/x.py:1"
contains "the output names what it skipped" "2 file(s) that git does not track in build, vendor" "$out"

# what a package manager wrote is not the project's code, tracked or not; the run says so
new_repo dependencies
calls node_modules/p/x.py open 1
calls web/node_modules/p/x.py open 1
calls server/vendor/m/x.py open 1
calls web/vendor/m/x.py open 1
put server/vendor/modules.txt '# example.com/m v1.0.0'
stage
run
finds "a vendor folder without modules.txt" "web/vendor/m/x.py:1"
total "dependencies are left out" 1
contains "the output names the dependency folders" "3 dependency file(s) in node_modules, server/vendor, web/node_modules" "$out"
run --update-baseline
contains "the note stands beside a written baseline" "3 dependency file(s)" "$out"

new_repo minified
put a.min.js 'send("open")'
put a.py 'LIMIT = 1'
stage
run
clean "a minified file"
contains "the output names it" "1 minified file(s) were not checked: a.min.js" "$out"

# files that were skipped before now bring cases: the old baseline refuses them, one under a new name takes them
new_repo upgrade
put a.py 'send("open")' 'send("first")' 'send("second")' 'send("third")'
stage
run --update-baseline
calls build/b.py shut 1
base_commit
run
finds "upgrade: the new case" "build/b.py:1"
total "upgrade: only the new case" 1
run --update-baseline
exits "upgrade: the old baseline does not grow" "$EXIT_FINDINGS"
readonly NEXT_BASELINE=literals-baseline-2.json
git -C "$R" rm -q --cached "$LITERALS_BASELINE"; rm -f "${R:?}/$LITERALS_BASELINE"
run --update-baseline --baseline "$R/$NEXT_BASELINE"
exits "upgrade: written under a new name" "$EXIT_CLEAN"
commit upgrade
run --baseline "$R/$NEXT_BASELINE"; clean "upgrade: the check passes"
is "upgrade: a reviewer sees a renamed file" "$LITERALS_BASELINE $NEXT_BASELINE" "$(git -C "$R" diff --name-status main | awk '$1 ~ /^R/ { print $2, $3 }')"
is "upgrade: with one added case" 1 "$(git -C "$R" diff main | grep -c '^+{.*shut')"
git -C "$R" checkout -q main; git -C "$R" merge -q work; git -C "$R" checkout -q -b later
calls build/c.py shut 1
stage
run --baseline "$R/$NEXT_BASELINE"
exits "upgrade: later growth still fails" "$EXIT_FINDINGS"

# ROOT defaults to the current folder
R="$tmp/repo-files"
out="$(cd "$R" && node "$CHECK" literals 2>"$tmp/stderr")"; rc=$?; all="$out$(<"$tmp/stderr")"
exits "no ROOT" "$EXIT_FINDINGS"
finds "no ROOT: paths from there" "tracked.py:1"

# --config replaces the agent-kit.json key
mkdir -p "$R/conf"
echo '{"literals":{"exclude":["*.py","**/*.py"]}}' >"$R/conf/checks.json"
run --config "$R/conf/checks.json"
clean "--config"
run --config "$R/conf/none.json"
broken "--config that is not there" none.json

# the Python text mode
new_repo text
put text.py '"""A module docstring."""' \
  'def f(name):' \
  '    """A function docstring."""' \
  '    show("Sample data reset")' \
  '    show(f"Hello {name}")' \
  '    split("\n")' \
  '    return {"first name": 0, "second name": -1, "third name": 1, "last name": ""}' \
  'LABEL = "A named text"' \
  'if __name__ == "__main__":' \
  '    pass'
stage
run
finds "text with whitespace" "text.py:$FOUR"
finds "f-string text" "text.py:$FIVE"
finds "a separator" "text.py:$SIX"
total "docstrings, dict keys, constants, the main guard, 0, 1, -1 and the empty string are allowed" "$THREE"
settings '{"code_checks":{"literals":{"text":false}}}'
run
no_path "text false: no sentence" "text.py:$FOUR"
no_path "text false: no f-string text" "text.py:$FIVE"
finds "text false: a separator stays" "text.py:$SIX"

# the shell scan: numbers only
new_repo shell
mkdir -p "$R"
cat >"$R/a.sh" <<'SHELL'
echo "a sentence with words"
sleep 42
readonly WAIT_SECONDS=30
x=$((1 + 0))
SHELL
cat >"$R/tool" <<'SHELL'
#!/usr/bin/env bash
retry 17
SHELL
cat >"$R/main.go" <<'GO'
package main
var x = 99
GO
stage
run
finds "a number in a .sh file" "a.sh:$TWO"
finds "a shell shebang without extension" "tool:$TWO"
finds "a Go file" "main.go:$TWO"
total "numbers only in shell, and the Go value" "$THREE"

# settings the command cannot use
new_repo bad
calls a.py open 1
stage
# refused LABEL JSON TEXT
refused() { settings "$2"; run; broken "$1" "$3"; }
refused "an unknown check" '{"code_checks":{"literalz":{}}}' literalz
refused "an unknown key" '{"code_checks":{"literals":{"excludes":[]}}}' excludes
refused "an unknown vue_template key" '{"code_checks":{"vue_template":{"text":true}}}' text
refused "code_checks is not an object" '{"code_checks":"literals"}' code_checks
refused "exclude is not a list" '{"code_checks":{"literals":{"exclude":"gen"}}}' exclude
refused "exclude holds a number" "{\"code_checks\":{\"literals\":{\"exclude\":[$FIVE]}}}" exclude
refused "text is not a boolean" '{"code_checks":{"literals":{"text":"no"}}}' text
refused "keyFunctions is not a list" '{"code_checks":{"literals":{"keyFunctions":"t"}}}' keyFunctions
refused "linter is not a list" '{"code_checks":{"literals":{"linter":"eslint"}}}' linter
refused "linter is empty" '{"code_checks":{"literals":{"linter":[]}}}' linter
refused "agent-kit.json is not JSON" '{"code_checks":' "$CONFIG_NAME"
run --list; broken "--list with bad settings"
settings '{"check":"true","base":"main"}'
run; exits "other keys of agent-kit.json are not this command's" "$EXIT_FINDINGS"
rm -f "${R:?}/${CONFIG_NAME:?}"
run --nope; broken "an unknown option" --nope
run_check nonsense; broken "an unknown check name" nonsense

# never a silent pass
new_repo broken-py
put a.py 'def ('
stage
run; broken "a Python file that does not parse" a.py
run --update-baseline; broken "no baseline from a file that does not parse" a.py
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "a baseline was written from a run that could not check"

new_repo no-python
calls a.py open 1
stage
nojq_bin "$tmp/no-python"; ln -s "$node_bin" "$tmp/no-python/node"
PATH="$tmp/no-python" run
broken "without python3" python

R="$tmp/no-git"; mkdir -p "$R"; calls a.py open 1
GIT_CEILING_DIRECTORIES="$tmp" run; broken "a folder without git"

# f-strings: with text on, any literal part is a value, as in a JavaScript template literal
new_repo fstrings
put f.py 'def f(a, b, n):' \
  '    send(f"open")' \
  '    send(f"{a}:closed")' \
  '    send(f"https://x/{a}")' \
  '    send(f"{a}{b}")' \
  '    send(f"{n:.2f}")' \
  'URL = f"https://x/{HOST}"'
stage
run
finds "an f-string with no placeholder" "f.py:$TWO"
finds "an f-string with a short literal part" "f.py:$THREE"
finds "an f-string URL" "f.py:$FOUR"
total "no literal part, a format spec and a constant are allowed" "$THREE"
settings '{"code_checks":{"literals":{"text":false}}}'
run
clean "text false: f-strings as before"

# a lambda body is not covered by a capitalised name
readonly PAUSE=5000 CAP=30 MADE=40 COUNT=7
new_repo lambdas
put l.py "Handler = lambda x: retry(x, $PAUSE, 'boom')" "LIMIT = $CAP" "Make = lambda: $MADE"
stage
run
says "a number in a lambda" literal "l.py:1:" "$PAUSE"
says "a string in a lambda" literal "l.py:1:" boom
finds "a lambda that returns a value" "l.py:$THREE"
total "the constant stays allowed" "$THREE"

# names that would break code or be wrong
new_repo names
put n.py 'from typing import Literal' \
  '__all__ = ["first_name", "second_name"]' \
  '__all__ += ["third_name"]' \
  'def f(mode: Literal["read", "write"], other: "Node") -> "Tree":' \
  '    value: "Node" = other' \
  '    items: list["Leaf"] = []' \
  '    _("Sample data reset")' \
  '    gettext("Sample data reset")' \
  '    ngettext("one file", "many files", value)'
stage
run
clean "__all__, Literal, string annotations and gettext calls"

new_repo literal-types
readonly OK_STATUS=200 MISSING_STATUS=404
put t.py 'import typing' 'from typing import Literal' \
  "def f(code: Literal[$OK_STATUS, $MISSING_STATUS], raw: Literal[b\"x\"]) -> Literal[$OK_STATUS]:" \
  "    other: typing.Literal[$MISSING_STATUS] = code" \
  "    mode = Literal[$OK_STATUS, b\"y\"]"
stage
run
clean "numbers and bytes in Literal[...]"

new_repo gettext-rest
put g.py '_("Sample data reset", "extra_one")' 'gettext("a b", "extra_two")' "ngettext('one file', 'many files', $COUNT)"
stage
run
says "only the first argument of _" literal "g.py:1:" extra_one
says "only the first argument of gettext" literal "g.py:$TWO:" extra_two
says "the count of ngettext" literal "g.py:$THREE:" "$COUNT"
total "the messages are exempt" "$THREE"

new_repo py-keys
put k.py 'tr("menu.title")' 'tr("menu.title", "fallback_name")'
stage
run
total "an unknown function is no key function" "$THREE"
settings '{"code_checks":{"literals":{"keyFunctions":["tr"]}}}'
run
says "keyFunctions reach Python: the rest is reported" literal "k.py:$TWO:" fallback_name
total "keyFunctions reach Python: the key is exempt" 1

# a constant statement exempts itself, not the rest of its line
new_repo statements
mkdir -p "$R"
cat >"$R/s.sh" <<'SHELL'
readonly A=1; sleep 5000
f() { local -r x="$1"; retry 37; }
declare -r B=1 && sleep 5000
C=1;sleep 5000
readonly D=30; readonly E=40
readonly F=50 G=60
readonly -a SIZES=(12 14)
readonly H="a;b 5"; echo done # then 7
readonly I=$((60 * 60))
SHELL
stage
run
finds "after readonly" "s.sh:1"
finds "after local -r" "s.sh:$TWO"
finds "after declare -r and &&" "s.sh:$THREE"
finds "after an assignment with no space" "s.sh:$FOUR"
total "constant statements stay allowed" "$FOUR"
exit $((fails > 0))
