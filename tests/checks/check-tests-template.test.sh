#!/usr/bin/env bash
# kit/templates/project/check-tests.sh: the script a project copies into its check (or a commit-msg hook) so that the
# builder never writes or changes tests. Fixture repos are made up.
#
# Interface these tests fix (the builder implements exactly this):
#   check-tests.sh [--base REF]          run by `bash` inside a git repo. Checks every non-merge commit in `REF..HEAD`.
#     Default REF, as `project_base` in kit/bin/lib.sh: the adapter's `base`, else `origin/<environments.dev.branch>` when that
#     key is set, else `origin/main`; in a repo with no `origin` remote and no `refs/remotes/origin/*` ref, the local branch
#     (`<environments.dev.branch>` or `main`) instead. `--base` beats the adapter. A base that does not resolve is exit 2.
#   check-tests.sh --commit-msg FILE     the commit-msg hook form: checks the staged changes (`git diff --cached`) against the
#     message in FILE. It looks at no commits and ignores `--base`. It exits 0 at once when a merge is in progress (the repo
#     has a MERGE_HEAD): the merge brings in commits that were checked on their own. Everything from the first scissors line
#     (`# ------------------------ >8 ------------------------`, as `git commit -v` writes it) down is not part of the message.
#   The adapter is found as `project_config` in kit/bin/lib.sh finds it: `$AGENT_KIT_PROJECT` when it names a file, else
#     `<git toplevel>/agent-kit.json`, else `<main folder>/private/agent-kit.json`.
#   Test paths: the adapter key `test_paths`, an array of globs matched against repo-relative paths, anchored at the repo root.
#     `**` matches any depth, `*` matches within one path segment (never across `/`). No adapter, or no `test_paths`: exit 2
#     with a line that names `test_paths`.
#   Trailers are read with `git interpret-trailers --parse` on the message: a `Stage: test` line in the body but not in the
#     last (trailer) paragraph does not count.
#   Paths: any path is matched as it is on disk, also one with a `"`, a `\`, a tab or a newline (git quotes these in plain
#     `--name-status` output; the script must read them unquoted).
#   Rules, per commit (or per staged change):
#     1. It adds, modifies or deletes a test-path file: it needs the trailer `Stage: test`. The line says `Stage: test`.
#     2. It deletes a test file, or removes lines from one (that file has fewer lines after than before: removed > added in
#        `git diff --numstat`): it also needs a `Tests-removed: <reason>` trailer, even with `Stage: test`. The line says
#        `Tests-removed` and names the file.
#     3. A commit with `Stage: test` may change only test-path files. Any other file in it is a failure; the line names the file.
#   Merge commits are skipped (their parents are still checked).
#   Output and exit: 0 all clear. 1 with one line per offending commit, `<short sha> <reason>` (the short sha of
#     `git rev-parse --short`; the commit-msg form prints one line starting `staged`), even when a commit breaks several rules.
#     2 on a usage or config error: no `test_paths`, an unknown flag, a flag without its value, a missing FILE, a base ref that
#     does not resolve. Each prints a one-line reason.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly WANT_BAD_COMMIT_LINES=2
readonly SECOND_PARENT=2
readonly LAST_QUOTED_PATH_INDEX=2
readonly HUNK_HEADER='@@ -1,3 +1,4 @@'
readonly DELETED_FILE_MODE_LINE="deleted file mode 100644"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR
script="$src/kit/templates/project/check-tests.sh"

TEST_PATHS='["tests/**","**/*.test.ts","src/*.spec.js"]'

# mk NAME [ADAPTER_JSON]: a repo $tmp/NAME on branch feature (made from main), one commit on main with the adapter checked in
# (default: test_paths = TEST_PATHS; NOADAPTER=1 writes none). Sets R.
mk() {
  R="$tmp/$1"
  git init -q -b main "$R"
  git -C "$R" config user.email t@example.com; git -C "$R" config user.name t; git -C "$R" config commit.gpgsign false
  w src/app.js $'a\nb\nc\n'; w src/a.spec.js $'a\nb\nc\n'; w src/a/b.spec.js $'a\nb\nc\n'
  w tests/a.test.sh $'one\ntwo\nthree\n'; w tests/deep/er/z.sh $'one\ntwo\nthree\n'
  w lib/x.test.ts $'one\ntwo\nthree\n'; w lib/deep/y.test.ts $'one\ntwo\nthree\n'
  w other/tests/q.sh $'one\ntwo\nthree\n'; w docs/readme.md $'one\ntwo\nthree\n'
  if [ -z "${NOADAPTER:-}" ]; then
    if [ -n "${2:-}" ]; then printf '%s\n' "$2" >"$R/agent-kit.json"; else printf '{"test_paths": %s}\n' "$TEST_PATHS" >"$R/agent-kit.json"; fi
  fi
  git -C "$R" add -A; git -C "$R" commit -q -m base
  git -C "$R" checkout -q -b feature
}
w() { mkdir -p "$(dirname "$R/$1")"; printf '%s' "$2" >"$R/$1"; }          # w FILE CONTENT: write it in the repo
rmf() { rm "$R/$1"; }
# msg SUBJECT [TRAILER...]: a message with the trailers in the last paragraph.
msg() { local s="$1"; shift; printf '%s\n' "$s"; [ $# -eq 0 ] || { echo; printf '%s\n' "$@"; }; }
cm() { git -C "$R" add -A; printf '%s\n' "$1" | git -C "$R" commit -q -F -; }   # cm MESSAGE: commit all changes
short() { git -C "$R" rev-parse --short "${1:-HEAD}"; }
runit() { ( cd "$R" && bash "$script" "$@" 2>&1 ); }
nlines() { if [ -z "$1" ]; then echo 0; else printf '%s\n' "$1" | wc -l | tr -d ' '; fi; }
has_line() { local l="$1" sha="$2" out="$3"; printf '%s\n' "$out" | grep -q "^$sha " || { echo "  $l: no line starting '$sha '"; fails=$((fails+1)); }; }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

[ -f "$script" ] || { echo "  check-tests.sh: $script does not exist"; fails=$((fails+1)); }
[ -x "$script" ] || { echo "  check-tests.sh: $script is not executable"; fails=$((fails+1)); }

# --- a clean code-only commit passes ----------------------------------------------------------------------------------------------
mk clean
w src/app.js $'a\nb\nc\nd\n'; w docs/readme.md $'changed\n'; cm "$(msg 'code only')"
out="$(runit)"; rc=$?; check "code-only commit" 0 "$rc"
is "code-only commit: nothing reported" "" "$out"

mk emptyrange
out="$(runit)"; rc=$?; check "no commits ahead of the base" 0 "$rc"

# --- a code commit touching a test fails --------------------------------------------------------------------------------------------
mk codetouchtest
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code and a test')"
out="$(runit)"; rc=$?; check "code commit touching a test" 1 "$rc"
has_line "code touching a test: names the commit" "$(short)" "$out"
contains "code touching a test: says Stage: test" "Stage: test" "$out"
is "code touching a test: one line" 1 "$(nlines "$out")"

mk testnotrailer
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'only a test')"
out="$(runit)"; rc=$?; check "test change without Stage: test" 1 "$rc"
contains "test change without Stage: test: says Stage: test" "Stage: test" "$out"

mk newtest
w tests/new.test.sh $'x\n'; cm "$(msg 'a new test file')"
out="$(runit)"; rc=$?; check "a new test file without Stage: test" 1 "$rc"

mk wrongstage
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'other stage' 'Stage: build')"
out="$(runit)"; rc=$?; check "a test change under Stage: build" 1 "$rc"

# --- a Stage: test commit with only tests passes -----------------------------------------------------------------------------------
mk teststage
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w tests/new.test.sh $'x\n'; w lib/x.test.ts $'one\ntwo\nthree\nfour\n'
w src/a.spec.js $'a\nb\nc\nd\n'; cm "$(msg 'tests' 'Stage: test' 'Co-Authored-By: Someone <s@example.com>')"
out="$(runit)"; rc=$?; check "Stage: test commit with only tests" 0 "$rc"
is "Stage: test commit: nothing reported" "" "$out"

mk samesize
w tests/a.test.sh $'one\nTWO\nthree\n'; cm "$(msg 'rewrite a line' 'Stage: test')"
out="$(runit)"; rc=$?; check "a test line replaced by one line" 0 "$rc"

mk netmore
w tests/a.test.sh $'one\nA\nB\nC\nthree\n'; cm "$(msg 'one line becomes three' 'Stage: test')"
out="$(runit)"; rc=$?; check "a line replaced by three: net more lines" 0 "$rc"

# --- a Stage: test commit touching code fails ----------------------------------------------------------------------------------------
mk testplaycode
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'tests and code' 'Stage: test')"
out="$(runit)"; rc=$?; check "Stage: test commit touching code" 1 "$rc"
has_line "Stage: test with code: names the commit" "$(short)" "$out"
contains "Stage: test with code: names the code file" "src/app.js" "$out"

mk testdocs
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w docs/readme.md $'changed\n'; cm "$(msg 'tests and docs' 'Stage: test')"
out="$(runit)"; rc=$?; check "Stage: test commit touching a doc" 1 "$rc"
contains "Stage: test with a doc: names the file" "docs/readme.md" "$out"

mk stageonlycode
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code claims the test stage' 'Stage: test')"
out="$(runit)"; rc=$?; check "Stage: test commit with no test file at all" 1 "$rc"

# --- deleted and shrunk tests -----------------------------------------------------------------------------------------------------
mk deleted
rmf tests/a.test.sh; cm "$(msg 'drop a test' 'Stage: test')"
out="$(runit)"; rc=$?; check "deleted test with Stage: test, no Tests-removed" 1 "$rc"
contains "deleted test: says Tests-removed" "Tests-removed" "$out"
contains "deleted test: names the file" "tests/a.test.sh" "$out"
has_line "deleted test: names the commit" "$(short)" "$out"

mk deletedok
rmf tests/a.test.sh; cm "$(msg 'drop a test' 'Stage: test' 'Tests-removed: covered by the new suite')"
out="$(runit)"; rc=$?; check "deleted test with Stage: test and Tests-removed" 0 "$rc"

mk deletednothing
rmf tests/a.test.sh; cm "$(msg 'drop a test')"
out="$(runit)"; rc=$?; check "deleted test with no trailers" 1 "$rc"

mk deletedonlyremoved
rmf tests/a.test.sh; cm "$(msg 'drop a test' 'Tests-removed: gone')"
out="$(runit)"; rc=$?; check "deleted test with Tests-removed but no Stage: test" 1 "$rc"
contains "Tests-removed alone: says Stage: test" "Stage: test" "$out"

mk shrunk
w tests/a.test.sh $'one\ntwo\n'; cm "$(msg 'trim a test' 'Stage: test')"
out="$(runit)"; rc=$?; check "shrunk test without Tests-removed" 1 "$rc"
contains "shrunk test: says Tests-removed" "Tests-removed" "$out"
contains "shrunk test: names the file" "tests/a.test.sh" "$out"

mk shrunkok
w tests/a.test.sh $'one\ntwo\n'; cm "$(msg 'trim a test' 'Stage: test' 'Tests-removed: the third case was a duplicate')"
out="$(runit)"; rc=$?; check "shrunk test with Tests-removed" 0 "$rc"

mk shrunkonefile
w tests/a.test.sh $'one\ntwo\n'; w tests/new.test.sh $'1\n2\n3\n4\n5\n'; cm "$(msg 'trim one, add another' 'Stage: test')"
out="$(runit)"; rc=$?; check "one test file shrunk while another grew" 1 "$rc"
contains "shrunk beside a bigger one: names the shrunk file" "tests/a.test.sh" "$out"

# --- one line per offending commit; good commits are not listed -------------------------------------------------------------------
mk twobad
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'good code')"; good="$(short)"
w tests/a.test.sh $'one\n'; w src/app.js $'a\n'; cm "$(msg 'two problems at once' 'Stage: test')"; bad1="$(short)"
w lib/x.test.ts $'zzz\nzzz\nzzz\nzzz\n'; cm "$(msg 'test without the trailer')"; bad2="$(short)"
w docs/readme.md $'fine\n'; cm "$(msg 'more good code')"
out="$(runit)"; rc=$?; check "two bad commits among good ones" 1 "$rc"
is "two bad commits: one line each" "$WANT_BAD_COMMIT_LINES" "$(nlines "$out")"
has_line "two bad commits: first" "$bad1" "$out"; has_line "two bad commits: second" "$bad2" "$out"
lacks "two bad commits: the good commit is not listed" "$good" "$out"
contains "two problems in one commit: both reasons on its line" "Tests-removed" "$(printf '%s\n' "$out" | grep "^$bad1 ")"
contains "two problems in one commit: both reasons on its line" "src/app.js" "$(printf '%s\n' "$out" | grep "^$bad1 ")"

# --- merge commits are skipped (their parents are still checked) ----------------------------------------------------------------
mk merged
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code on the feature branch')"
git -C "$R" checkout -q -b side main
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test on the side' 'Stage: test')"
git -C "$R" checkout -q feature; git -C "$R" merge -q --no-ff side -m "Merge side"
git -C "$R" rev-parse -q --verify "HEAD^$SECOND_PARENT" >/dev/null; check "merged: HEAD is a merge" 0 "$?"
out="$(runit)"; rc=$?; check "a merge commit that brings in a Stage: test change" 0 "$rc"
is "merge commit: nothing reported" "" "$out"

mk mergedbad
git -C "$R" checkout -q -b side main
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test on the side with no trailer')"; sidebad="$(short)"
git -C "$R" checkout -q feature; w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code')"
git -C "$R" merge -q --no-ff side -m "Merge side"
out="$(runit)"; rc=$?; check "a bad commit under a merge is still found" 1 "$rc"
has_line "bad commit under a merge: named" "$sidebad" "$out"
is "bad commit under a merge: only that line" 1 "$(nlines "$out")"

# --- trailers: only the trailer paragraph counts --------------------------------------------------------------------------------
mk bodytrailer
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'
cm "$(printf 'a test\n\nStage: test\n\nThe line above is in the body, and this paragraph follows it.\n')"
out="$(runit)"; rc=$?; check "Stage: test in the body, not the trailer paragraph" 1 "$rc"
contains "body trailer: says Stage: test" "Stage: test" "$out"

mk bodyremoved
rmf tests/a.test.sh
cm "$(printf 'drop a test\n\nTests-removed: it was a duplicate\n\nA prose paragraph sits between the line above and the trailers.\n\nStage: test\n')"
out="$(runit)"; rc=$?; check "Tests-removed in the body, Stage: test in the trailers" 1 "$rc"
contains "body Tests-removed: says Tests-removed" "Tests-removed" "$out"

# --- globs ---------------------------------------------------------------------------------------------------------------------------
glob_hits() {   # glob_hits NAME PATH EXPECTED_RC: a code-only commit (no trailer) that edits PATH
  mk "$1"; w "$2" $'changed\n'; cm "$(msg "edit $2")"
  out="$(runit)"; rc=$?; check "glob: editing $2 without Stage: test" "$3" "$rc"
}
glob_hits g1 tests/a.test.sh 1                  # tests/**
glob_hits g2 tests/deep/er/z.sh 1               # tests/** at any depth
glob_hits g3 tests/brand-new/n.sh 1             # tests/** for a new folder
glob_hits g4 lib/x.test.ts 1                    # **/*.test.ts
glob_hits g5 lib/deep/y.test.ts 1               # **/*.test.ts at depth
glob_hits g6 src/a.spec.js 1                    # src/*.spec.js
glob_hits g7 src/a/b.spec.js 0                  # src/*.spec.js: * stays within one segment
glob_hits g8 other/tests/q.sh 0                 # tests/** is anchored at the repo root
glob_hits g9 lib/x.test.js 0                    # **/*.test.ts: wrong extension
glob_hits g10 src/app.js 0
glob_hits g11 docs/readme.md 0

# --- config: test_paths ---------------------------------------------------------------------------------------------------------
NOADAPTER=1 mk noadapter
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test')"
out="$(runit)"; rc=$?; check "no agent-kit.json" "$EXIT_USAGE" "$rc"
contains "no adapter: names test_paths" "test_paths" "$out"

mk nokey '{"base": "main"}'
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test')"
out="$(runit)"; rc=$?; check "agent-kit.json without test_paths" "$EXIT_USAGE" "$rc"
contains "no test_paths: names the key" "test_paths" "$out"

mk nokeyclean '{"base": "main"}'
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code only')"
out="$(runit)"; rc=$?; check "no test_paths, even with nothing to flag" "$EXIT_USAGE" "$rc"

# --- config: where the adapter is -----------------------------------------------------------------------------------------------
NOADAPTER=1 mk envadapter
printf '{"test_paths": %s}\n' "$TEST_PATHS" >"$tmp/elsewhere.json"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test')"
out="$(AGENT_KIT_PROJECT="$tmp/elsewhere.json" runit)"; rc=$?; check "AGENT_KIT_PROJECT names the adapter" 1 "$rc"
out="$(AGENT_KIT_PROJECT="$tmp/nothing.json" runit)"; rc=$?; check "AGENT_KIT_PROJECT naming no file is ignored" "$EXIT_USAGE" "$rc"

NOADAPTER=1 mk privadapter
mkdir -p "$R/private"; echo 'private/' >>"$R/.git/info/exclude"; printf '{"test_paths": %s}\n' "$TEST_PATHS" >"$R/private/agent-kit.json"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test')"
out="$(runit)"; rc=$?; check "adapter in <main>/private" 1 "$rc"

mk envbeatstop '{"test_paths": ["nothing/**"]}'
printf '{"test_paths": %s}\n' "$TEST_PATHS" >"$tmp/envwins.json"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; git -C "$R" add -A; git -C "$R" commit -q -m 'a test'
out="$(AGENT_KIT_PROJECT="$tmp/envwins.json" runit)"; rc=$?; check "AGENT_KIT_PROJECT beats the checked-in adapter" 1 "$rc"
out="$(runit)"; rc=$?; check "the checked-in adapter's own paths" 0 "$rc"

# --- the base ---------------------------------------------------------------------------------------------------------------------
mk base
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code')"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"; badsha="$(short)"
git -C "$R" branch mid HEAD~1
w src/app.js $'a\nb\nc\nd\ne\n'; cm "$(msg 'more code')"
out="$(runit)"; rc=$?; check "default base is main" 1 "$rc"
has_line "default base: names the bad commit" "$badsha" "$out"
out="$(runit --base mid)"; rc=$?; check "--base mid: starts after the bad commit's parent" 1 "$rc"
out="$(runit --base HEAD~1)"; rc=$?; check "--base HEAD~1: only the last, clean commit" 0 "$rc"
out="$(runit --base HEAD)"; rc=$?; check "--base HEAD: empty range" 0 "$rc"
out="$(runit --base nosuchref)"; rc=$?; check "--base with a ref that does not exist" "$EXIT_USAGE" "$rc"
out="$(runit --base)"; rc=$?; check "--base without a value" "$EXIT_USAGE" "$rc"
out="$(runit --bogus)"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"

mk adapterbase "{\"test_paths\": $TEST_PATHS, \"base\": \"mid\"}"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"
git -C "$R" branch mid
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code')"
out="$(runit)"; rc=$?; check "the adapter's base is the default" 0 "$rc"
out="$(runit --base main)"; rc=$?; check "--base beats the adapter's base" 1 "$rc"

mk origin
git init -q --bare "$tmp/origin.git"; git -C "$R" remote add origin "$tmp/origin.git"; git -C "$R" push -q origin main 2>/dev/null
git -C "$R" fetch -q origin 2>/dev/null
git -C "$R" checkout -q main
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer, not pushed')"
out="$(runit)"; rc=$?; check "origin/main exists: it is the default base, not the local main" 1 "$rc"
git -C "$R" push -q origin main 2>/dev/null; git -C "$R" fetch -q origin 2>/dev/null
out="$(runit)"; rc=$?; check "after the push the range is empty" 0 "$rc"

mk localonly
git -C "$R" checkout -q main
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer, on main')"
out="$(runit)"; rc=$?; check "no origin: base is main, so main itself has an empty range" 0 "$rc"

# --- --commit-msg: the staged change against the message -----------------------------------------------------------------------
mkmsg() { printf '%s\n' "$1" >"$tmp/COMMIT_EDITMSG"; }   # mkmsg MESSAGE
stage() { git -C "$R" add -A; }
cmrun() { runit --commit-msg "$tmp/COMMIT_EDITMSG"; }

mk cm1
w src/app.js $'a\nb\nc\nd\n'; stage; mkmsg "$(msg 'code only')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged code, no trailer" 0 "$rc"
is "commit-msg: code only, nothing reported" "" "$out"

mk cm2
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage; mkmsg "$(msg 'a test')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged test, no trailer" 1 "$rc"
contains "commit-msg: says Stage: test" "Stage: test" "$out"
has_line "commit-msg: line starts with staged" "staged" "$out"

mk cm3
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage; mkmsg "$(msg 'a test' 'Stage: test')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged test, Stage: test" 0 "$rc"

mk cm4
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w src/app.js $'a\nb\nc\nd\n'; stage; mkmsg "$(msg 'tests and code' 'Stage: test')"
out="$(cmrun)"; rc=$?; check "commit-msg: Stage: test with staged code" 1 "$rc"
contains "commit-msg: names the code file" "src/app.js" "$out"

mk cm5
rmf tests/a.test.sh; stage; mkmsg "$(msg 'drop a test' 'Stage: test')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged deletion, no Tests-removed" 1 "$rc"
contains "commit-msg: says Tests-removed" "Tests-removed" "$out"
mkmsg "$(msg 'drop a test' 'Stage: test' 'Tests-removed: duplicate')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged deletion with Tests-removed" 0 "$rc"

mk cm6
w tests/a.test.sh $'one\n'; stage; mkmsg "$(msg 'trim' 'Stage: test')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged shrink, no Tests-removed" 1 "$rc"
mkmsg "$(msg 'trim' 'Stage: test' 'Tests-removed: duplicate')"
out="$(cmrun)"; rc=$?; check "commit-msg: staged shrink with Tests-removed" 0 "$rc"

mk cm7
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage
mkmsg "$(printf 'a test\n\nStage: test\n\nA closing paragraph.\n')"
out="$(cmrun)"; rc=$?; check "commit-msg: trailer in the body only" 1 "$rc"

mk cm8
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; w src/app.js $'a\nb\nc\nd\n'; stage; mkmsg "$(msg 'staged test only' 'Stage: test')"
git -C "$R" reset -q src/app.js
out="$(cmrun)"; rc=$?; check "commit-msg: an unstaged code change is not looked at" 0 "$rc"

mk cm9
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage; mkmsg "$(msg 'a test')"
out="$(runit --commit-msg)"; rc=$?; check "commit-msg: no FILE" "$EXIT_USAGE" "$rc"
out="$(runit --commit-msg "$tmp/no-such-message")"; rc=$?; check "commit-msg: FILE does not exist" "$EXIT_USAGE" "$rc"

NOADAPTER=1 mk cm10
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage; mkmsg "$(msg 'a test' 'Stage: test')"
out="$(cmrun)"; rc=$?; check "commit-msg: no test_paths" "$EXIT_USAGE" "$rc"
contains "commit-msg: names test_paths" "test_paths" "$out"

# --- installed as a real commit-msg hook -------------------------------------------------------------------------------------------
mk hook
printf '#!/bin/sh\nexec bash "%s" --commit-msg "$1"\n' "$script" >"$R/.git/hooks/commit-msg"; chmod +x "$R/.git/hooks/commit-msg"
before="$(git -C "$R" rev-parse HEAD)"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; git -C "$R" add -A
git -C "$R" commit -q -m "a test, no trailer" >/dev/null 2>&1; check "hook: git commit of a test without the trailer is refused" 1 "$?"
is "hook: no commit was made" "$before" "$(git -C "$R" rev-parse HEAD)"
printf 'a test\n\nStage: test\n' | git -C "$R" commit -q -F - >/dev/null 2>&1; check "hook: git commit with Stage: test goes through" 0 "$?"
w src/app.js $'a\nb\nc\nd\n'; git -C "$R" add -A
git -C "$R" commit -q -m "code" >/dev/null 2>&1; check "hook: git commit of code goes through" 0 "$?"

# --- paths that git quotes: a double quote, a backslash, a tab ----------------------------------------------------------------------
QPATHS=('tests/q"x.test.ts' 'tests/b\x.test.ts' $'tests/t\tx.test.ts')
QNAMES=(quote backslash tab)
for i in 0 1 "$LAST_QUOTED_PATH_INDEX"; do
  qp="${QPATHS[$i]}"; qn="${QNAMES[$i]}"
  mk "qp$qn"
  w "$qp" $'x\n'; cm "$(msg "add a $qn test")"
  out="$(runit)"; rc=$?; check "$qn in a test path: commit without Stage: test" 1 "$rc"
  has_line "$qn in a test path: names the commit" "$(short)" "$out"
  contains "$qn in a test path: says Stage: test" "Stage: test" "$out"

  mk "qpok$qn"
  w "$qp" $'x\n'; cm "$(msg "add a $qn test" 'Stage: test')"
  out="$(runit)"; rc=$?; check "$qn in a test path: commit with Stage: test" 0 "$rc"
  is "$qn in a test path: with the trailer, nothing reported" "" "$out"

  mk "qpdel$qn"
  w "$qp" $'x\ny\n'; cm "$(msg "add a $qn test" 'Stage: test')"; git -C "$R" branch qbase
  rmf "$qp"; cm "$(msg "drop the $qn test" 'Stage: test')"
  out="$(runit --base qbase)"; rc=$?; check "$qn in a test path: deletion without Tests-removed" 1 "$rc"
  contains "$qn in a test path: deletion says Tests-removed" "Tests-removed" "$out"
  git -C "$R" reset -q --hard HEAD~1; rmf "$qp"; cm "$(msg "drop the $qn test" 'Stage: test' 'Tests-removed: duplicate')"
  out="$(runit --base qbase)"; rc=$?; check "$qn in a test path: deletion with Tests-removed" 0 "$rc"

  mk "qpother$qn"
  w "docs/${qp#tests/}.md" $'x\n'; cm "$(msg "add a $qn doc")"
  out="$(runit)"; rc=$?; check "$qn in a non-test path: commit without trailer" 0 "$rc"

  mk "qpcode$qn"
  w "$qp" $'x\n'; w "src/${qp#tests/}.js" $'x\n'; cm "$(msg "tests and code with a $qn" 'Stage: test')"
  out="$(runit)"; rc=$?; check "$qn in a path: Stage: test commit also changing code" 1 "$rc"
  contains "$qn in a path: names the code file unquoted" "src/${qp#tests/}.js" "$out"

  mk "qpcm$qn"
  w "$qp" $'x\n'; stage; mkmsg "$(msg "add a $qn test")"
  out="$(cmrun)"; rc=$?; check "commit-msg: $qn in a staged test path, no trailer" 1 "$rc"
  has_line "commit-msg: $qn path: line starts with staged" "staged" "$out"
  mkmsg "$(msg "add a $qn test" 'Stage: test')"
  out="$(cmrun)"; rc=$?; check "commit-msg: $qn in a staged test path, Stage: test" 0 "$rc"
done

# --- --commit-msg skips a merge in progress ------------------------------------------------------------------------------------------
mk hookmerge
printf '#!/bin/sh\nexec bash "%s" --commit-msg "$1"\n' "$script" >"$R/.git/hooks/commit-msg"; chmod +x "$R/.git/hooks/commit-msg"
git -C "$R" checkout -q -b side main
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test on the side' 'Stage: test')"
w tests/new.test.sh $'x\n'; cm "$(msg 'another test on the side' 'Stage: test')"
git -C "$R" checkout -q feature; w src/app.js $'a\nb\nc\nd\n'; git -C "$R" add -A; git -C "$R" commit -q -m code
git -C "$R" merge -q --no-ff side -m "Merge side" >/dev/null 2>&1; check "hook: git merge --no-ff of Stage: test commits goes through" 0 "$?"
git -C "$R" rev-parse -q --verify "HEAD^$SECOND_PARENT" >/dev/null; check "hook merge: HEAD is a merge commit" 0 "$?"
out="$(runit)"; rc=$?; check "hook merge: the range check still passes" 0 "$rc"
w tests/a.test.sh $'one\ntwo\nthree\nfour\nfive\n'; git -C "$R" add -A
git -C "$R" commit -q -m "a test, no trailer, after the merge" >/dev/null 2>&1; check "hook: after the merge a test without the trailer is refused again" 1 "$?"

mk hookmergeconflict
printf '#!/bin/sh\nexec bash "%s" --commit-msg "$1"\n' "$script" >"$R/.git/hooks/commit-msg"; chmod +x "$R/.git/hooks/commit-msg"
git -C "$R" checkout -q -b side main
w tests/a.test.sh $'one\nSIDE\nthree\n'; cm "$(msg 'side edit' 'Stage: test')"
git -C "$R" checkout -q feature
w tests/a.test.sh $'one\nFEATURE\nthree\n'; cm "$(msg 'feature edit' 'Stage: test')"
git -C "$R" merge -q --no-ff side -m "Merge side" >/dev/null 2>&1
w tests/a.test.sh $'one\nBOTH\nthree\n'; git -C "$R" add -A
git -C "$R" commit -q -m "Merge side, resolved" >/dev/null 2>&1; check "hook: committing a resolved merge goes through" 0 "$?"
git -C "$R" rev-parse -q --verify "HEAD^$SECOND_PARENT" >/dev/null; check "hook merge conflict: HEAD is a merge commit" 0 "$?"

# --- --commit-msg ignores the scissors line and everything below it (git commit -v) ------------------------------------------------
SCISSORS='# ------------------------ >8 ------------------------'
mk sc1
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage
printf 'test change\n\nStage: test\n# Please enter the commit message for your changes.\n%s\n# Do not modify or remove the line above.\n# Everything below it will be ignored.\ndiff --git a/tests/a.test.sh b/tests/a.test.sh\n--- a/tests/a.test.sh\n+++ b/tests/a.test.sh\n%s\n one\n two\n three\n+four\n' "$SCISSORS" "$HUNK_HEADER" >"$tmp/COMMIT_EDITMSG"
out="$(cmrun)"; rc=$?; check "commit-msg: Stage: test message with a scissors block and a diff" 0 "$rc"
is "commit-msg: scissors block, nothing reported" "" "$out"

mk sc2
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage
printf 'test change\n\nStage: test\n\n# Please enter the commit message for your changes. Lines starting\n# with # will be ignored.\n#\n# On branch feature\n#\n%s\n# Do not modify or remove the line above.\n# Everything below it will be ignored.\ndiff --git a/tests/a.test.sh b/tests/a.test.sh\n+four\n' "$SCISSORS" "$HUNK_HEADER" >"$tmp/COMMIT_EDITMSG"
out="$(cmrun)"; rc=$?; check "commit-msg: comment block and scissors block after the trailers" 0 "$rc"

mk sc3
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; stage
printf 'test change\n\n%s\n# Do not modify or remove the line above.\nStage: test\n' "$SCISSORS" >"$tmp/COMMIT_EDITMSG"
out="$(cmrun)"; rc=$?; check "commit-msg: a Stage: test line below the scissors line does not count" 1 "$rc"
contains "commit-msg: scissors below: says Stage: test" "Stage: test" "$out"

mk sc4
rmf tests/a.test.sh; stage
printf 'drop a test\n\nStage: test\n\n%s\n# Do not modify or remove the line above.\ndiff --git a/tests/a.test.sh b/tests/a.test.sh\n%s\nTests-removed: not a trailer\n' "$SCISSORS" "$DELETED_FILE_MODE_LINE" >"$tmp/COMMIT_EDITMSG"
out="$(cmrun)"; rc=$?; check "commit-msg: a Tests-removed line below the scissors line does not count" 1 "$rc"
contains "commit-msg: scissors below: says Tests-removed" "Tests-removed" "$out"

# --- the default base follows project_base in kit/bin/lib.sh -----------------------------------------------------------------------
DEVJSON="{\"test_paths\": $TEST_PATHS, \"environments\": {\"dev\": {\"branch\": \"develop\"}}}"
mk devbranch "$DEVJSON"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"; badsha="$(short)"
git init -q --bare "$tmp/devbranch.git"; git -C "$R" remote add origin "$tmp/devbranch.git"
git -C "$R" push -q origin main:develop 2>/dev/null; git -C "$R" push -q origin feature:main 2>/dev/null; git -C "$R" fetch -q origin 2>/dev/null
out="$(runit)"; rc=$?; check "adapter dev branch develop: the default base is origin/develop, not origin/main" 1 "$rc"
has_line "dev branch develop: names the commit" "$badsha" "$out"
out="$(runit --base origin/main)"; rc=$?; check "dev branch develop: --base origin/main is the empty range" 0 "$rc"

mk devbase "{\"test_paths\": $TEST_PATHS, \"base\": \"mid\", \"environments\": {\"dev\": {\"branch\": \"develop\"}}}"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"
git -C "$R" branch mid; git -C "$R" branch develop main
w src/app.js $'a\nb\nc\nd\n'; cm "$(msg 'code')"
out="$(runit)"; rc=$?; check "the adapter's base beats the dev branch" 0 "$rc"

mk devlocal "$DEVJSON"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"; badsha="$(short)"
git -C "$R" branch develop main; git -C "$R" branch -f main HEAD
out="$(runit)"; rc=$?; check "no remote, dev branch develop: the base is the local develop" 1 "$rc"
has_line "no remote, dev branch develop: names the commit" "$badsha" "$out"

mk noremote
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"; badsha="$(short)"
out="$(runit)"; rc=$?; check "no remote, no dev branch: the base is the local main" 1 "$rc"
has_line "no remote: names the commit" "$badsha" "$out"

mk remotenoref
git -C "$R" remote add origin "$tmp/nowhere.git"
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a test with no trailer')"
out="$(runit)"; rc=$?; check "origin configured but never fetched: the base is origin/main, which does not resolve" "$EXIT_USAGE" "$rc"
contains "origin never fetched: names the ref" "origin/main" "$out"

# --- a revert that git made is exempt (rules 1 to 3) when it changes only paths the reverted commit changed ----------------------------
# (a) The original commit (tests and code, no trailer) is itself a breach, so the range starts after it: only the revert is in range.
mk revok
w tests/t1.sh $'one\ntwo\n'; w src/code.js $'x\n'; cm "$(msg 'tests and code together')"; orig="$(git -C "$R" rev-parse HEAD)"
out="$(runit)"; rc=$?; check "revert (a) control: the original combined commit is reported" 1 "$rc"
git -C "$R" revert --no-edit "$orig" >/dev/null 2>&1
contains "revert (a) fixture: git's own line is in the revert message" "This reverts commit $orig." "$(git -C "$R" log -1 --format=%B)"
out="$(runit --base "$orig")"; rc=$?; check "revert (a): git revert of the code+test commit is not reported" 0 "$rc"
is "revert (a): nothing printed" "" "$out"

# (a2) A revert of a Stage: test commit that only added tests: the revert deletes tests, has no trailer, and is still exempt.
mk revtests
w tests/t2.sh $'one\ntwo\n'; cm "$(msg 'tests only' 'Stage: test')"; orig="$(git -C "$R" rev-parse HEAD)"
git -C "$R" revert --no-edit "$orig" >/dev/null 2>&1
out="$(runit --base "$orig")"; rc=$?; check "revert (a2): revert of a tests-only Stage: test commit" 0 "$rc"
is "revert (a2): nothing printed" "" "$out"

# (a3) A revert that git made, with Stage: test and Tests-removed missing, still passes; but a plain deletion of a test file does not.
mk deltest
rmf tests/a.test.sh; cm "$(msg 'delete a test the plain way' 'Stage: test')"; badsha="$(short)"
out="$(runit)"; rc=$?; check "revert (a3) control: a plain deletion without Tests-removed is still reported" 1 "$rc"
has_line "revert (a3) control: names the commit" "$badsha" "$out"

# (b) The revert line is there, but the commit also changes a test file the reverted commit did not touch: reported.
mk revextra
w src/code.js $'x\n'; cm "$(msg 'code only')"; orig="$(git -C "$R" rev-parse HEAD)"
w src/code.js $'x\ny\n'; w tests/a.test.sh $'one\ntwo\nthree\nfour\n'
cm "$(printf 'Revert "code only"\n\nThis reverts commit %s.\n' "$orig")"; badsha="$(short)"
out="$(runit --base "$orig")"; rc=$?; check "revert (b): a revert line plus a test file the reverted commit did not touch" 1 "$rc"
has_line "revert (b): names the commit" "$badsha" "$out"
contains "revert (b): names the extra test file" "tests/a.test.sh" "$out"

# (b2) The revert line names a commit that is not in this repo: no exemption.
mk revghost
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'
cm "$(printf 'Revert "ghost"\n\nThis reverts commit %s.\n' "0000000000000000000000000000000000000000")"; badsha="$(short)"
out="$(runit)"; rc=$?; check "revert (b2): the revert line names a commit that does not exist" 1 "$rc"
has_line "revert (b2): names the commit" "$badsha" "$out"

# (b3) The revert line is only part of a sentence, not a line of its own: no exemption.
mk revprose
w tests/t1.sh $'one\ntwo\n'; cm "$(msg 'a test' 'Stage: test')"; orig="$(git -C "$R" rev-parse HEAD)"
rmf tests/t1.sh; cm "$(printf 'cleanup\n\nSee also: this reverts commit %s.\n' "$orig")"; badsha="$(short)"
out="$(runit --base "$orig")"; rc=$?; check "revert (b3): a sentence that only contains the words" 1 "$rc"
has_line "revert (b3): names the commit" "$badsha" "$out"

# (c) A plain commit that changes a test file with no Stage: test trailer is still reported.
mk revplain
w tests/a.test.sh $'one\ntwo\nthree\nfour\n'; cm "$(msg 'a plain test change')"; badsha="$(short)"
out="$(runit)"; rc=$?; check "revert (c): a plain test change without a trailer" 1 "$rc"
has_line "revert (c): names the commit" "$badsha" "$out"
contains "revert (c): says Stage: test" "Stage: test" "$out"

# (d) git revert -m 1 of a merge commit that brought a test file in: not reported (compared against the merge's first parent).
mk revmerge
git -C "$R" checkout -q -b side
w tests/m.test.sh $'one\ntwo\n'; w src/m.js $'m\n'; cm "$(msg 'side work' 'Stage: test')"
git -C "$R" checkout -q feature
echo f >"$R/f.txt"; cm "$(msg 'a commit on the first parent')"
git -C "$R" merge -q --no-ff -m "Merge side" side >/dev/null 2>&1; mrg="$(git -C "$R" rev-parse HEAD)"
git -C "$R" revert -m 1 --no-edit "$mrg" >/dev/null 2>&1
is "revert (d) fixture: the revert of the merge was made, one commit after it" 1 "$(git -C "$R" rev-list --count "$mrg..HEAD" | tr -d ' ')"
contains "revert (d) fixture: the revert message names the merge" "This reverts commit $mrg" "$(git -C "$R" log -1 --format=%B)"
out="$(runit --base "$mrg")"; rc=$?; check "revert (d): git revert -m 1 of a merge that brought a test file in" 0 "$rc"
is "revert (d): nothing printed" "" "$out"

exit "$fails"
