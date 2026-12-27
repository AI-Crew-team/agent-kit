#!/usr/bin/env bash
# One diff for an issue whose slices landed as separate commits, with other work in between.
# Usage: issue-diff.sh OUT_FILE SHA [SHA ...] [BASE...BRANCH]
#   SHAs: the issue's landed commits, oldest first. BASE...BRANCH: the open slice, last.
# Diffs the parent of the first commit against the last commit (or BRANCH), limited to
# the files the issue touched. Other commits that changed the same files show up too;
# the script lists them.
set -euo pipefail
readonly EXIT_USAGE=2
readonly MIN_ARGS=2
readonly RANGE_SEP="..."
readonly COMMIT_PEEL="^{commit}"
readonly PARENT_SUFFIX="~1"
readonly LOG_FORMAT="%H %h %s"
[ $# -ge "$MIN_ARGS" ] || { echo "usage: issue-diff.sh OUT_FILE SHA [SHA ...] [BASE...BRANCH]" >&2; exit "$EXIT_USAGE"; }
out="$1"; shift
case "$1" in *"$RANGE_SEP"*) echo "issue-diff: the first argument must be a landed commit; for one open branch use overview.mjs --git" >&2; exit "$EXIT_USAGE" ;; esac
files=(); own=(); last=""
for a in "$@"; do
  case "$a" in
    *"$RANGE_SEP"*)
      [ "$a" = "${!#}" ] || { echo "issue-diff: BASE...BRANCH must come last" >&2; exit "$EXIT_USAGE"; }
      last="${a#*"$RANGE_SEP"}"
      git cat-file -e "$last$COMMIT_PEEL" 2>/dev/null || { echo "issue-diff: not a commit: $last" >&2; exit "$EXIT_USAGE"; }
      while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(git diff --name-only "$a")
      while IFS= read -r c; do own+=("$c"); done < <(git rev-list --no-merges "$a")
      ;;
    *)
      git cat-file -e "$a$COMMIT_PEEL" 2>/dev/null || { echo "issue-diff: not a commit: $a" >&2; exit "$EXIT_USAGE"; }
      last="$a"; own+=("$(git rev-parse "$a")")
      while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(git show --format= --name-only "$a")
      ;;
  esac
done
first="$1"
[ ${#files[@]} -gt 0 ] || { echo "issue-diff: those commits touch no files" >&2; exit "$EXIT_USAGE"; }
uniq_files=()
while IFS= read -r f; do uniq_files+=("$f"); done < <(printf '%s\n' "${files[@]}" | sort -u)
echo "issue-diff: $first$PARENT_SUFFIX..$last, ${#uniq_files[@]} files"
git diff "$first$PARENT_SUFFIX" "$last" -- "${uniq_files[@]}" >"$out"
others="$(git log --no-merges --format="$LOG_FORMAT" "$first$PARENT_SUFFIX..$last" -- "${uniq_files[@]}" | grep -v -F -f <(printf '%s\n' "${own[@]}") | cut -d' ' -f2- || true)"
if [ -n "$others" ]; then
  echo "issue-diff: also in the diff, from other commits on the same files:"
  while IFS= read -r l; do echo "  $l"; done <<<"$others"
fi
echo "issue-diff: wrote $out"
