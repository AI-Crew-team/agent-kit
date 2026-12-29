#!/usr/bin/env bash
# kit/templates/project/check-commits.sh: refuses commit messages that are not Conventional Commits 1.0.0. Fixture repos
# are made up. The script's header is the contract; these cases fix each rule, each exemption and both forms.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly LONG_HEADER_LEN=101
readonly MAX_HEADER_LEN=100
readonly PAST='2001-01-01T00:00:00Z'
readonly LATER='2002-01-01T00:00:00Z'
readonly SINCE='2001-06-01T00:00:00Z'
readonly FIX_PREFIX='fix: '
readonly MSG_FULL=$'feat(api)!: drop v1\n\nWhy it changed.\n\nBREAKING-CHANGE: v1 is gone\nRefs: #3\n'
readonly MSG_SCISSORS=$'docs: notes\n# a comment line\n# ------------------------ >8 ------------------------\nNot: part of it\nBREAKING CHANGE: below the scissors\n'
readonly MSG_HASH_FOOTER=$'fix: issue #12\n\nFixes #12\n'
readonly MSG_BREAKING_HASH=$'feat: x\n\nBREAKING CHANGE #12\n'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR
script="$src/kit/templates/project/check-commits.sh"

# mk NAME [ADAPTER_JSON]: a repo $tmp/NAME, one commit on main, then branch feature. ADAPTER_JSON, when given, is checked
# in as agent-kit.json. Sets R.
mk() {
  R="$tmp/$1"
  git init -q -b main "$R"
  git -C "$R" config user.email t@example.com; git -C "$R" config user.name t; git -C "$R" config commit.gpgsign false
  [ -z "${2:-}" ] || printf '%s\n' "$2" >"$R/agent-kit.json"
  echo base >"$R/base.txt"
  git -C "$R" add -A; git -C "$R" commit -q -m "chore: base"
  git -C "$R" checkout -q -b feature
}
n=0
cm() { n=$((n + 1)); echo "$n" >"$R/f$n.txt"; git -C "$R" add -A; printf '%s\n' "$1" | git -C "$R" commit -q --no-verify -F -; }
short() { git -C "$R" rev-parse --short "${1:-HEAD}"; }
runit() { ( cd "$R" && bash "$script" "$@" 2>&1 ); }
# msgcheck MESSAGE: the --commit-msg form on MESSAGE written to a file.
msgcheck() { printf '%s' "$1" >"$R/.msg"; ( cd "$R" && bash "$script" --commit-msg .msg 2>&1 ); }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

[ -x "$script" ] || { echo "  check-commits.sh: $script is not executable"; fails=$((fails+1)); }

mk msg
# --- accepted ---------------------------------------------------------------------------------------------------------------
for t in build chore ci docs feat fix perf refactor revert style test; do
  out="$(msgcheck "$t: a change")"; rc=$?; check "type $t is accepted" 0 "$rc"
done
out="$(msgcheck "$MSG_FULL")"; rc=$?
check "scope, !, body and footers" 0 "$rc"
is "accepted: nothing printed" "" "$out"
out="$(msgcheck $'test: cover the parser\n\nStage: test\nCo-Authored-By: A <a@example.com>\n')"; rc=$?
check "Stage: test on a test commit" 0 "$rc"
out="$(msgcheck "fix(web/ui-kit.v2_x): a scope with every allowed character")"; rc=$?; check "scope characters" 0 "$rc"
out="$(msgcheck "$FIX_PREFIX$(printf 'x%.0s' $(seq 1 $((MAX_HEADER_LEN - ${#FIX_PREFIX}))))")"; rc=$?; check "a header of exactly 100 characters" 0 "$rc"
out="$(msgcheck "$MSG_SCISSORS")"; rc=$?
check "comments and everything below the scissors are ignored" 0 "$rc"
out="$(msgcheck "$MSG_HASH_FOOTER")"; rc=$?; check "a footer with the ' #' separator" 0 "$rc"

# --- refused --------------------------------------------------------------------------------------------------------------
refused() {   # refused LABEL MESSAGE TEXT: exit 1, one line starting `message`, naming TEXT, and the hint on stderr
  out="$(msgcheck "$2")"; rc=$?
  check "$1" "$EXIT_FOUND" "$rc"
  contains "$1: names the problem" "$3" "$out"
  contains "$1: labels the message" "message " "$out"
  contains "$1: links the spec" "conventionalcommits.org/en/v1.0.0" "$out"
}
refused "no type" "add the login page" "is not 'type(scope)!: description'"
refused "unknown type" "feature: add x" "type 'feature' is not one of"
refused "uppercase type" "Feat: add x" "must be lowercase"
refused "no space after the colon" "fix:x" "is not 'type(scope)!: description'"
refused "two spaces after the colon" "fix:  x" "one space after the colon"
refused "empty description" "fix: " "is not 'type(scope)!: description'"
refused "empty scope" "fix(): x" "scope '' must be"
refused "uppercase scope" "fix(API): x" "scope 'API' must be"
refused "a trailing period" "fix: x." "ends with a period"
refused "header over 100 characters" "$FIX_PREFIX$(printf 'x%.0s' $(seq 1 $((LONG_HEADER_LEN - ${#FIX_PREFIX}))))" "more than $MAX_HEADER_LEN"
refused "second line not blank" $'fix: x\nbody right away\n' "second line must be blank"
refused "BREAKING CHANGE with a space" $'feat: x\n\nBREAKING CHANGE: gone\n' "BREAKING-CHANGE: <text>"
refused "lowercase breaking-change token" $'feat: x\n\nbreaking-change: gone\n' "BREAKING-CHANGE: <text>"
refused "breaking change with the # separator" "$MSG_BREAKING_HASH" "BREAKING-CHANGE: <text>"
refused "Stage: test on a feat commit" $'feat: x\n\nStage: test\n' "has the type 'test'"
refused "a fixup commit" "fixup! feat: x" "is not 'type(scope)!: description'"
refused "an empty message" "# only a comment" "the message is empty"
out="$(msgcheck $'Feat(API): x.\n')"; rc=$?
is "several problems: one line" 1 "$(printf '%s\n' "$out" | grep -c '^message ')"

# --- git's reverts are exempt ---------------------------------------------------------------------------------------------
sha="$(git -C "$R" rev-parse HEAD)"
out="$(msgcheck "Revert \"feat: x\""$'\n\n'"This reverts commit $sha."$'\n')"; rc=$?; check "git revert of a commit" 0 "$rc"
out="$(msgcheck "Revert \"Merge a into b (item 7)\""$'\n\n'"This reverts commit $sha, reversing"$'\n'"changes made to $sha."$'\n')"; rc=$?
check "git revert -m 1 of a merge (comma form)" 0 "$rc"
out="$(msgcheck $'Revert "feat: x"\n\nno sha line\n')"; rc=$?; check "a Revert header without git's line" "$EXIT_FOUND" "$rc"

# --- a merge in progress passes at once -----------------------------------------------------------------------------------
mk merging
git -C "$R" checkout -q main; echo m >"$R/m.txt"; git -C "$R" add -A; git -C "$R" commit -q -m "chore: m"
git -C "$R" checkout -q feature; echo s >"$R/s.txt"; git -C "$R" add -A; git -C "$R" commit -q -m "chore: s"
git -C "$R" merge -q --no-commit --no-ff main >/dev/null 2>&1
out="$(msgcheck "Merge branch 'main' into feature")"; rc=$?; check "merge in progress" 0 "$rc"

# --- commit_scopes --------------------------------------------------------------------------------------------------------
mk scopes '{"commit_scopes": ["api", "web"]}'
out="$(msgcheck "fix(api): x")"; rc=$?; check "a listed scope" 0 "$rc"
out="$(msgcheck "fix: x")"; rc=$?; check "no scope with commit_scopes set" 0 "$rc"
out="$(msgcheck "fix(db): x")"; rc=$?; check "an unlisted scope" "$EXIT_FOUND" "$rc"
contains "unlisted scope: names the list" "not in commit_scopes: api web" "$out"
mk badscopes '{"commit_scopes": "api"}'
out="$(msgcheck "fix(api): x")"; rc=$?; check "commit_scopes that is not an array" "$EXIT_USAGE" "$rc"
contains "commit_scopes not an array: names the key" "commit_scopes" "$out"
mk badjson '{"commit_scopes": ['
out="$(msgcheck "fix: x")"; rc=$?; check "an adapter jq cannot read" "$EXIT_USAGE" "$rc"
mk privscopes
mkdir -p "$R/private"; printf '{"commit_scopes": ["api"]}\n' >"$R/private/agent-kit.json"
out="$(msgcheck "fix(db): x")"; rc=$?; check "private/agent-kit.json is read" "$EXIT_FOUND" "$rc"
git -C "$R" worktree add -q "$tmp/privscopes-wt" -b wt >/dev/null 2>&1
out="$( cd "$tmp/privscopes-wt" && printf 'fix(db): x' >.msg && bash "$script" --commit-msg .msg 2>&1 )"; rc=$?
check "private/agent-kit.json is found from a linked worktree" "$EXIT_FOUND" "$rc"

# --- the range form -------------------------------------------------------------------------------------------------------
mk range
cm "feat: one"; cm "bad two"; bad="$(short)"; cm "fix: three"
out="$(runit --base main)"; rc=$?; check "range with one bad commit" "$EXIT_FOUND" "$rc"
is "range: one line" 1 "$(printf '%s\n' "$out" | grep -c "^[0-9a-f]* ")"
contains "range: names the bad commit" "$bad the header" "$out"
out="$(runit --base "$bad")"; rc=$?; check "range after the bad commit" 0 "$rc"
out="$(runit)"; rc=$?; check "no origin: the base is the local main" "$EXIT_FOUND" "$rc"
out="$(runit --base nosuchref)"; rc=$?; check "a base that does not resolve" "$EXIT_USAGE" "$rc"
out="$(runit --what)"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"
out="$( cd "$R" && bash "$script" --commit-msg 2>&1 )"; rc=$?; check "--commit-msg without a file" "$EXIT_USAGE" "$rc"
out="$( cd "$R" && bash "$script" --commit-msg nofile 2>&1 )"; rc=$?; check "--commit-msg with a missing file" "$EXIT_USAGE" "$rc"
out="$( cd "$tmp" && bash "$script" 2>&1 )"; rc=$?; check "outside a git repo" "$EXIT_USAGE" "$rc"

mk rangemerge
git -C "$R" checkout -q -b side; cm "fix: side"; git -C "$R" checkout -q feature
git -C "$R" merge -q --no-ff -m "Merge side into feature (item 7)" side
out="$(runit --base main)"; rc=$?; check "merge commits are skipped in the range" 0 "$rc"

mk rangebase '{"base": "start", "environments": {"dev": {"branch": "develop"}}}'
git -C "$R" branch start; cm "bad after start"
out="$(runit)"; rc=$?; check "the adapter's base" "$EXIT_FOUND" "$rc"
mk rangedev '{"environments": {"dev": {"branch": "develop"}}}'
git -C "$R" branch develop; cm "bad on feature"
out="$(runit)"; rc=$?; check "environments.dev.branch as the base" "$EXIT_FOUND" "$rc"

# --- commits_since: history before the time is never checked --------------------------------------------------------------
mk since "{\"commits_since\": \"$SINCE\"}"
GIT_COMMITTER_DATE="$PAST" cm "old style message"
GIT_COMMITTER_DATE="$LATER" cm "feat: new"
out="$(runit --base main)"; rc=$?; check "an old commit before commits_since" 0 "$rc"
GIT_COMMITTER_DATE="$LATER" cm "new bad"
out="$(runit --base main)"; rc=$?; check "a new bad commit after commits_since" "$EXIT_FOUND" "$rc"
is "commits_since: only the new commit" 1 "$(printf '%s\n' "$out" | grep -c "^[0-9a-f]* ")"
mk sinceflag
GIT_COMMITTER_DATE="$PAST" cm "old style message"
GIT_COMMITTER_DATE="$LATER" cm "feat: new"
out="$(runit --base main --since "$SINCE")"; rc=$?; check "--since with no adapter" 0 "$rc"
out="$(runit --base main)"; rc=$?; check "without --since the old commit is checked" "$EXIT_FOUND" "$rc"
out="$(runit --base main --since "yesterday-ish")"; rc=$?; check "--since that is not an ISO time" "$EXIT_USAGE" "$rc"
out="$(runit --since)"; rc=$?; check "--since without a value" "$EXIT_USAGE" "$rc"
mk sinceflagbeats "{\"commits_since\": \"$PAST\"}"
GIT_COMMITTER_DATE="$LATER" cm "bad but before the flag"
out="$(runit --base main --since "$LATER")"; rc=$?; check "--since beats commits_since (the time itself counts)" "$EXIT_FOUND" "$rc"
out="$(runit --base main --since "2003-01-01T00:00:00Z")"; rc=$?; check "--since beats commits_since" 0 "$rc"
mk badsince '{"commits_since": "not a time at all"}'
cm "feat: x"
out="$(runit --base main)"; rc=$?; check "a commits_since that is not an ISO time" "$EXIT_USAGE" "$rc"

# --- jq is needed only with an adapter ------------------------------------------------------------------------------------
nojq_bin "$tmp/nojq"
mk nojq
out="$( cd "$R" && printf 'fix: x' >.msg && PATH="$tmp/nojq" bash "$script" --commit-msg .msg 2>&1 )"; rc=$?
check "no adapter, no jq" 0 "$rc"
mk nojqadapter '{"commit_scopes": ["api"]}'
out="$( cd "$R" && printf 'fix: x' >.msg && PATH="$tmp/nojq" bash "$script" --commit-msg .msg 2>&1 )"; rc=$?
check "an adapter and no jq" "$EXIT_USAGE" "$rc"

exit "$fails"
