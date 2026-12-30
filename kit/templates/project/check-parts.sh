#!/usr/bin/env bash
# check-parts.sh: run the `check` of the parts a change touches, in a project whose agent-kit.json has a `parts` map
# (each part: path, check, test_paths, runtime_paths). It needs bash, git and jq. Run it with `bash`, inside the repo.
#
# Usage: check-parts.sh [--all] [--base REF]
#   The changed files are the git diff names against REF, plus staged, unstaged and untracked files. REF defaults to the
#   merge-base with `develop` when that branch exists and is not HEAD, else HEAD~1 (the empty tree when the repo has one commit).
#   A part runs when a changed file is its path or lies under it. A changed file outside every part path runs all parts.
#   --all runs every part. Each check runs with `sh -c` in the part's path folder.
#
# Output and exit codes
#   First line: `parts to check: <names>` (empty list when nothing changed).
#   A chosen part whose `check` is missing, empty or blank is a setup error, never a skipped part, unless it has a
#   `no_check_reason` (printed when the part is skipped). A part with no `path`, or a path that is not a folder inside the
#   repository, is a setup error. A REF that is not a commit, or a diff that cannot be read, is a setup error too: a change
#   is never examined as empty by accident. Nothing runs until every definition is valid.
#   0  every part check passed, or nothing needed a check.
#   1  one or more part checks failed; one line `check-parts: part <name> failed (exit <N>)` for each. Every chosen part still runs.
#   2  usage or setup error: bad flag, no jq, not a git repo, no `parts` in agent-kit.json, a bad base ref, a diff that fails,
#      a chosen part whose `check` or `path` is missing or blank, or a part path that is not a folder.

readonly EXIT_FAIL=1
readonly EXIT_USAGE=2
readonly ADAPTER_NAME="agent-kit.json"
readonly DEVELOP_BRANCH="develop"
readonly FLAG_ALL="--all"
readonly FLAG_BASE="--base"
readonly FLAG_ARGS=2
readonly FIELD_NO_CHECK_REASON="no_check_reason"

die() { echo "check-parts: $*" >&2; exit "$EXIT_USAGE"; }

all=0 base=""
while [ $# -gt 0 ]; do
  case "$1" in
    "$FLAG_ALL") all=1; shift ;;
    "$FLAG_BASE") [ $# -ge "$FLAG_ARGS" ] || die "$FLAG_BASE needs a ref"; base="$2"; shift "$FLAG_ARGS" ;;
    *) die "unknown argument: $1 (use $FLAG_ALL or $FLAG_BASE REF)" ;;
  esac
done

command -v jq >/dev/null 2>&1 || die "jq is needed"
top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo"
adapter="$top/$ADAPTER_NAME"
[ -f "$adapter" ] || die "no $ADAPTER_NAME at $top"
jq -e -s 'length == 1 and (.[0] | .parts | type == "object" and length > 0)' "$adapter" >/dev/null 2>&1 || die "$ADAPTER_NAME has no parts"
cd "$top" || die "cannot enter $top"

names="$(jq -r '.parts | keys_unsorted[]' "$adapter")"
[ -z "$base" ] || git rev-parse --verify --quiet "$base^{commit}" >/dev/null || die "base ref $base is not a commit here"

# changed_files: prints the changed paths. Every git call must work: a failure is a setup error, never an empty change.
changed_files() {
  local ref="$base" list
  if [ -z "$ref" ]; then
    if git rev-parse --verify -q "$DEVELOP_BRANCH" >/dev/null; then ref="$(git merge-base "$DEVELOP_BRANCH" HEAD)" || die "cannot find the merge-base with $DEVELOP_BRANCH"; fi
    # no develop, or on develop itself (the merge-base is HEAD): look at the last commit, or at every file in a one-commit repo
    if [ -z "$ref" ] || [ "$ref" = "$(git rev-parse HEAD)" ]; then
      if git rev-parse --verify -q HEAD~1 >/dev/null; then ref="HEAD~1"
      else ref="$(git hash-object -t tree /dev/null)"
      fi
    fi
  fi
  list="$(
    git diff --name-only "$ref" HEAD || exit "$EXIT_USAGE"
    git diff --name-only --cached || exit "$EXIT_USAGE"
    git diff --name-only || exit "$EXIT_USAGE"
    git ls-files --others --exclude-standard || exit "$EXIT_USAGE"
  )" || die "cannot read the changed files against $ref"
  printf '%s\n' "$list" | sort -u | grep . || true
}

chosen=""
if [ "$all" -eq 1 ]; then
  chosen="$names"
else
  files="$(changed_files)" || exit "$EXIT_USAGE"
  outside=0 hit=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    found=0
    while IFS= read -r n; do
      p="$(jq -r --arg n "$n" '.parts[$n].path // empty' "$adapter")"
      p="${p%/}"
      if [ -n "$p" ] && { [ "$f" = "$p" ] || [ "${f#"$p"/}" != "$f" ]; }; then found=1; hit="$hit $n"; fi
    done <<<"$names"
    [ "$found" -eq 1 ] || outside=1
  done <<<"$files"
  if [ "$outside" -eq 1 ]; then chosen="$names"
  else
    while IFS= read -r n; do
      case " $hit " in *" $n "*) chosen="${chosen:+$chosen$'\n'}$n" ;; esac
    done <<<"$names"
  fi
fi

echo "parts to check: $(tr '\n' ' ' <<<"$chosen" | sed 's/ $//')"

# part_field NAME FIELD: the field as a trimmed string, empty when it is missing, blank or not a string.
part_field() {
  jq -r --arg n "$1" --arg f "$2" '.parts[$n][$f] | if type == "string" then gsub("^\\s+|\\s+$"; "") else "" end' "$adapter"
}

# Every part needs a folder; every chosen part needs a command, or the reason it has none. Nothing runs before all pass.
invalid=0
while IFS= read -r n; do
  [ -n "$n" ] || continue
  p="$(part_field "$n" path)"
  case "$p" in
    "") echo "check-parts: part $n has no path"; invalid=1 ;;
    /*|..|../*|*/..|*/../*) echo "check-parts: part $n has a path outside the repository: $p"; invalid=1 ;;
    *) [ -d "$top/$p" ] || { echo "check-parts: part $n path $p is not a folder"; invalid=1; } ;;
  esac
done <<<"$names"
while IFS= read -r n; do
  [ -n "$n" ] || continue
  [ -n "$(part_field "$n" check)" ] || [ -n "$(part_field "$n" "$FIELD_NO_CHECK_REASON")" ] ||
    { echo "check-parts: part $n has no check; give it a \`check\` command, or a \`$FIELD_NO_CHECK_REASON\` that says why it needs none"; invalid=1; }
done <<<"$chosen"
[ "$invalid" -eq 0 ] || exit "$EXIT_USAGE"

bad=0
while IFS= read -r n; do
  [ -n "$n" ] || continue
  cmd="$(part_field "$n" check)"
  if [ -z "$cmd" ]; then echo "check-parts: part $n skipped: $(part_field "$n" "$FIELD_NO_CHECK_REASON")"; continue; fi
  p="$(part_field "$n" path)"
  rc=0
  (cd "$top/$p" && sh -c "$cmd") || rc=$?
  if [ "$rc" -ne 0 ]; then echo "check-parts: part $n failed (exit $rc)"; bad=1; fi
done <<<"$chosen"
[ "$bad" -eq 0 ] || exit "$EXIT_FAIL"
exit 0
