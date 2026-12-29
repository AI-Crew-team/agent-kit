#!/usr/bin/env bash
# kit/bin/landing/next-version prints the next release tag vX.Y.Z from the commits since the last tag.
#   next-version --last vA.B.C        commit subjects, one per line, on stdin (a missing --last means v0.0.0)
#   next-version --repo DIR           the highest v<digits>.<digits>.<digits> tag in DIR (none: v0.0.0), the commit messages TAG..HEAD
# Rule: `!` before the colon of a subject, or a `BREAKING CHANGE:` footer in a message, raises X and zeroes Y and Z; else any
# `feat` raises Y and zeroes Z; else any other commit raises Z. A subject that is not a Conventional Commit counts as Z.
# No commits since the tag: exit 1, `nothing to release` on stderr, nothing on stdout. Bad --last, an unknown flag, both modes
# together: exit 2. The footer rule is only testable with --repo (stdin carries subjects only).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOTHING=1
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
nv="$src/kit/bin/landing/next-version"
[ -x "$nv" ] || { echo "  kit/bin/landing/next-version: $nv is missing or not executable"; exit 1; }

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# run_last LAST SUBJECT...: sets OUT, ERR, RC (the subjects go on stdin, one per line; LAST empty: no --last)
run_last() {
  local last="$1"; shift
  if [ -n "$last" ]; then OUT="$(printf '%s\n' "$@" | "$nv" --last "$last" 2>"$tmp/err")"; RC=$?
  else OUT="$(printf '%s\n' "$@" | "$nv" 2>"$tmp/err")"; RC=$?; fi
  ERR="$(cat "$tmp/err")"
}
want() { run_last "$2" "${@:4}"; is "$1" "$3" "$OUT"; is "$1: exit" 0 "$RC"; }   # want LABEL LAST EXPECTED SUBJECT...

# --- the three bump kinds, and the mix ---------------------------------------------------------------------------------
want "fix raises Z" v1.2.3 v1.2.4 "fix: a crash"
want "other types raise Z" v1.2.3 v1.2.4 "chore: tidy" "docs: words"
want "perf, refactor, test, ci raise Z" v1.2.3 v1.2.4 "perf(db): faster" "refactor: move" "test: add" "ci: runner"
want "feat raises Y and zeroes Z" v1.2.3 v1.3.0 "feat: a thing"
want "feat with a scope" v1.2.3 v1.3.0 "feat(ui): a button"
want "! raises X and zeroes Y and Z" v1.2.3 v2.0.0 "feat(api)!: drop v1"
want "! on a fix" v1.2.3 v2.0.0 "fix!: change the answer"
want "! with a scope on a fix" v1.2.3 v2.0.0 "fix(core)!: change the answer"
want "mix: feat beats fix" v1.2.3 v1.3.0 "fix: a" "feat: b" "chore: c"
want "mix: ! beats feat" v1.2.3 v2.0.0 "fix: a" "feat(x)!: b" "feat: c"
want "mix: order does not matter" v1.2.3 v2.0.0 "feat(x)!: b" "fix: a"
want "a text that is not a Conventional Commit counts as Z" v1.2.3 v1.2.4 "updated some stuff"
want "not a Conventional Commit does not beat a feat" v1.2.3 v1.3.0 "updated some stuff" "feat: b"
want "a ! after a colon is not a breaking mark" v1.2.3 v1.2.4 "fix: remove the old flag!"
want "ten is not text order" v0.9.9 v0.10.0 "feat: b"
want "two digit parts" v10.20.30 v10.20.31 "fix: a"

# --- the first release --------------------------------------------------------------------------------------------------
want "first release, feat" "" v0.1.0 "feat: first thing"
want "first release, !" "" v1.0.0 "feat!: first thing"
want "first release, fix" "" v0.0.1 "fix: first thing"

# --- nothing to release ----------------------------------------------------------------------------------------------------
run_last v1.2.3
is "no commits: exit" "$EXIT_NOTHING" "$RC"; is "no commits: stdout" "" "$OUT"
contains "no commits: stderr says so" "nothing to release" "$ERR"
OUT="$(printf '' | "$nv" --last v1.2.3 2>/dev/null)"; RC=$?
is "empty stdin: exit" "$EXIT_NOTHING" "$RC"; is "empty stdin: stdout" "" "$OUT"

# --- usage errors ----------------------------------------------------------------------------------------------------------
for bad in 1.2.3 v1.2 v1.2.3.4 v1.2.3-rc1 vX.Y.Z "" release-2026-12-01.1; do
  printf 'fix: a\n' | "$nv" --last "$bad" >"$tmp/out" 2>"$tmp/err"; is "bad --last '$bad': exit" "$EXIT_USAGE" "$?"
  is "bad --last '$bad': stdout" "" "$(cat "$tmp/out")"
done
printf 'fix: a\n' | "$nv" --bogus >"$tmp/out" 2>"$tmp/err"; is "unknown flag: exit" "$EXIT_USAGE" "$?"
printf 'fix: a\n' | "$nv" --last v1.0.0 --repo "$tmp" >"$tmp/out" 2>"$tmp/err"; is "both modes: exit" "$EXIT_USAGE" "$?"
is "both modes: stdout" "" "$(cat "$tmp/out")"
"$nv" --last >"$tmp/out" 2>"$tmp/err" </dev/null; is "--last with no value: exit" "$EXIT_USAGE" "$?"
"$nv" --repo >"$tmp/out" 2>"$tmp/err" </dev/null; is "--repo with no value: exit" "$EXIT_USAGE" "$?"

# --- --repo -------------------------------------------------------------------------------------------------------------------
newrepo() { R="$tmp/$1"; git init -q -b main "$R"; git -C "$R" config user.email t@example.com; git -C "$R" config user.name t; }
commit() { git -C "$R" commit -q --allow-empty -m "$1"; }   # commit MESSAGE
repo_next() { OUT="$("$nv" --repo "$R" 2>"$tmp/err")"; RC=$?; ERR="$(cat "$tmp/err")"; }

# Tags v0.9.0 and v0.10.0 (semver order is not text order), a tag that does not match, and a breaking commit between the two
# semver tags: only the commits after v0.10.0 count.
newrepo ordered
commit "feat: one"; git -C "$R" tag v0.9.0
commit "feat!: break something"
commit "feat: two"; git -C "$R" tag v0.10.0
commit "fix: after the highest tag"
commit "docs: and a note"; git -C "$R" tag release-2026-12-01.1
repo_next
is "repo: highest tag by version, commits after it" v0.10.1 "$OUT"; is "repo: exit" 0 "$RC"
commit "feat: new after both tags"
repo_next; is "repo: a feat after the tag" v0.11.0 "$OUT"
commit "feat(api)!: a break after the tag"
repo_next; is "repo: a ! after the tag" v1.0.0 "$OUT"

# A tag at HEAD: nothing to release.
newrepo atHead
commit "feat: one"; git -C "$R" tag v1.4.0
repo_next
is "repo: tag at HEAD: exit" "$EXIT_NOTHING" "$RC"; is "repo: tag at HEAD: stdout" "" "$OUT"
contains "repo: tag at HEAD: stderr" "nothing to release" "$ERR"

# No tag at all: v0.0.0 and every commit counts.
newrepo untagged
commit "chore: start"; commit "feat: a thing"
repo_next; is "repo: no tag, a feat" v0.1.0 "$OUT"
newrepo untaggedfix
commit "fix: a thing"
repo_next; is "repo: no tag, a fix" v0.0.1 "$OUT"
newrepo onlyother
commit "feat: a thing"; git -C "$R" tag release-2026-12-01.1
repo_next; is "repo: only a non-matching tag counts as no tag" v0.1.0 "$OUT"

# The footer: a BREAKING CHANGE line in the body of a message raises X, even on a fix.
newrepo footer
commit "feat: one"; git -C "$R" tag v0.10.0
git -C "$R" commit -q --allow-empty -m "fix: change the answer" -m "The old answer was wrong." -m "BREAKING CHANGE: callers must read the new field."
repo_next; is "repo: BREAKING CHANGE footer" v1.0.0 "$OUT"
newrepo notfooter
commit "feat: one"; git -C "$R" tag v2.3.4
git -C "$R" commit -q --allow-empty -m "fix: a thing" -m "This is not a breaking change."
repo_next; is "repo: text about a breaking change is not a footer" v2.3.5 "$OUT"

# Not a repository, or a missing folder: exit 2.
"$nv" --repo "$tmp/does-not-exist" >"$tmp/out" 2>"$tmp/err"; is "repo: missing folder: exit" "$EXIT_USAGE" "$?"
exit "$fails"
