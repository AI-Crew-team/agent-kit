#!/usr/bin/env bash
# bin/check-formula [COMMIT]: the Homebrew formula may name an older release as long as the launcher at its revision is the
# file COMMIT holds. Exit codes, reasons and remedies on a fixture repository; the last case checks this repository's own.
source "$(dirname "$0")/../lib/lib.sh"
readonly RC_DONE=0 RC_STOP=1 RC_USAGE=2
readonly LAUNCHER=homebrew/agent-kit.sh FORMULA=Formula/agent-kit.rb CHECK=bin/check-formula
readonly TAG=v0.1.0 ANNOTATED_TAG=v0.1.1 NO_TAG=v0.9.9
readonly SHORT_LENGTH=12 SHA_LENGTH=40
readonly ABSENT_SHA=0123456789012345678901234567890123456789
# what a computer without the kit's other programs has: no gh, jq, ruby or python
readonly TOOLS="bash git dirname basename cat grep sed awk head cut tr"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
commit() { g add -A; g commit -qm "$1"; g rev-parse HEAD; }
formula() {   # formula REVISION [TAG]: an empty REVISION leaves the line out; with no TAG the formula has a version
  mkdir -p "$repo/Formula"
  {
    printf '# `revision` is the commit that holds the launcher.\nclass AgentKit < Formula\n'
    printf '  url "https://github.com/AI-Crew-team/agent-kit.git"'
    [ -z "${2:-}" ] || printf ',\n      tag:      "%s"' "$2"
    [ -z "$1" ] || printf ',\n      revision: "%s"' "$1"
    printf '\n'
    [ -n "${2:-}" ] || printf '  version "%s"\n' "${TAG#v}"
    printf 'end\n'
  } >"$repo/$FORMULA"
}
run() {   # run ARGS...: the fixture's check-formula; sets out and rc
  out="$(cd "$repo" && bash "$CHECK" "$@" 2>&1)"
  rc=$?
}
says() { grep -qiE -- "$2" <<<"$out" || { echo "  $1: output lacks /$2/: $out"; fails=$((fails + 1)); }; }
fine() {   # fine LABEL [COMMIT]: exit 0 and one line
  local label="$1"; shift
  run "$@"
  check "$label" "$RC_DONE" "$rc"
  [ -n "$out" ] && [ "$(grep -c '' <<<"$out")" -eq 1 ] || { echo "  $label: not one line: $out"; fails=$((fails + 1)); }
}
stops() {   # stops LABEL REASON-REGEX: HEAD is refused, with the reason and a remedy that names the revision
  run
  check "$1" "$RC_STOP" "$rc"
  says "$1: reason" "$2"
  says "$1: remedy" 'revision'
}
case_formula() {   # case_formula REVISION [TAG]: a commit on top of the first launcher with this formula
  g checkout -qf main; g reset -q --hard "$base"
  formula "$@"; commit "chore: the formula" >/dev/null
}

git init -q -b main "$repo"; g config commit.gpgsign false; g config tag.gpgsign false
mkdir -p "$repo/bin" "$repo/homebrew" "$repo/Formula"
cp "$src/$CHECK" "$repo/$CHECK" 2>/dev/null || { echo "  no $CHECK"; fails=$((fails + 1)); }
cp "$src/$LAUNCHER" "$repo/$LAUNCHER"
first="$(commit "feat: the launcher")"
g tag "$TAG"; g tag -a -m "$ANNOTATED_TAG" "$ANNOTATED_TAG"
echo other >"$repo/other.txt"
base="$(commit "docs: something else")"
g checkout -qb side "$first"; echo side >"$repo/side.txt"; side="$(commit "docs: on a side branch")"

# --- fine
case_formula "$first"; fine "a version and no tag, launcher unchanged"
good="$(g rev-parse HEAD)"
case_formula "$first" "$TAG"; fine "a tag on the revision"
case_formula "$first" "$ANNOTATED_TAG"; fine "an annotated tag on the revision"

# --- the launcher differs
case_formula "$first"; echo "# changed" >>"$repo/$LAUNCHER"; new="$(commit "fix: the launcher")"
stops "the launcher differs" 'launcher|agent-kit\.sh'
says "the launcher differs: the remedy is a commit on main" 'main'
formula "$new"; commit "chore: point the formula at it" >/dev/null
fine "after the revision moved"

# --- the revision
case_formula ""; stops "no revision" 'revision'
case_formula "${first:0:SHORT_LENGTH}"; stops "a short revision" "$SHA_LENGTH|full"
case_formula "$TAG"; stops "a name as the revision" "$SHA_LENGTH|full|SHA"
case_formula "$ABSENT_SHA"; stops "a revision that is no commit here" 'commit'
case_formula "$(g rev-parse "$first^{tree}")"; stops "a tree as the revision" 'commit'
case_formula "$side"; stops "a revision that COMMIT does not contain" 'contain|ancestor|not in|not on'

# --- the tag
case_formula "$base" "$TAG"; stops "a tag on another commit" "$TAG"
case_formula "$first" "$NO_TAG"; stops "a tag that does not exist" "$NO_TAG"

# --- the commit that is asked about, never the working tree
case_formula "$first"; echo "# changed" >>"$repo/$LAUNCHER"; commit "fix: the launcher" >/dev/null
fine "an older commit, named" "$good"
formula "$(g rev-parse HEAD)"
stops "a formula that is fixed only in the working tree" 'launcher|agent-kit\.sh'
case_formula "$first"
formula ""; echo "# not committed" >>"$repo/$LAUNCHER"
fine "a working tree that is broken"

# --- a git hook's variables
git init -q "$tmp/elsewhere"
case_formula "$first"
out="$(cd "$repo" && GIT_DIR="$tmp/elsewhere/.git" GIT_WORK_TREE="$tmp/elsewhere" GIT_INDEX_FILE="$tmp/elsewhere/index" \
  bash "$CHECK" 2>&1)"; rc=$?
check "with a hook's GIT_DIR" "$RC_DONE" "$rc"

# --- only bash and git, with the usual text tools
mkdir -p "$tmp/tools"
for tool in $TOOLS; do ln -s "$(command -v "$tool")" "$tmp/tools/$tool"; done
out="$(cd "$repo" && PATH="$tmp/tools" bash "$CHECK" 2>&1)"; rc=$?
check "without the kit's other programs" "$RC_DONE" "$rc"

# --- bad calls
run HEAD HEAD; check "two arguments" "$RC_USAGE" "$rc"
run no-such-commit; check "not a commit" "$RC_USAGE" "$rc"
run "$(g rev-parse "HEAD^{tree}")"; check "a tree as COMMIT" "$RC_USAGE" "$rc"

# --- the comment in the real formula says when it changes
grep -E '^#' "$src/$FORMULA" | grep -qiE 'launcher|homebrew/agent-kit\.sh' \
  || { echo "  $FORMULA: the comment does not say that it changes with the launcher"; fails=$((fails + 1)); }

# --- this repository's own formula, at HEAD
if [ "$(git -C "$src" rev-parse --is-shallow-repository 2>/dev/null)" != false ] || [ -z "$(git -C "$src" tag --list 'v*')" ]; then
  echo "  skipped: the real formula needs the history and the tags, which this clone does not have"
else
  out="$(bash "$src/$CHECK" HEAD 2>&1)"; rc=$?
  check "the real formula at HEAD: $out" "$RC_DONE" "$rc"
fi

exit "$fails"
