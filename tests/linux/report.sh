#!/usr/bin/env bash
# The `report` job: one Markdown text from the reports of all jobs, written to the job summary and, when the branch has an
# open pull request, to one comment there. People who may not read Actions logs see the results only in that comment.
# Usage: tests/linux/report.sh REPORTS_DIR OUT_FILE
#   REPORTS_DIR holds the downloaded report folders (files name, status, log, notes, excerpt), at any depth.
#   COMMIT, BRANCH, BUILD_RESULT, INSTALL_RESULT, SUITES_RESULT: from the workflow. GH_TOKEN and GITHUB_REPOSITORY: to
#   comment; without GH_TOKEN nothing is posted.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly MAX_BYTES=60000 RESERVED_BYTES=8000 MIN_EXCERPT_BYTES=600 LOG_LINES=60 NOTE_BYTES=600 HALVES=2 SHORT_SHA=12
readonly SKIPPED=skipped FENCE='~~~~~~~~'
readonly TOKEN_RE='gh[pousr]_[A-Za-z0-9]{20,}'
reports="$1" out="$2"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# report_dir JOB: the folder whose name file says JOB; fails when that job left none.
report_dir() {
  local file
  while IFS= read -r file; do
    if [ "$(cat "$file")" = "$1" ]; then dirname "$file"; return 0; fi
  done < <(find "$reports" -type f -name name 2>/dev/null)
  return 1
}
# No terminal codes, and nothing that looks like a token.
clean() { sed -e $'s/\x1b\\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g' -E -e "s/$TOKEN_RE/[token removed]/g" "$@"; }
# cut_middle FILE BYTES: the file, without its middle when it is longer than BYTES.
cut_middle() {
  if [ "$(wc -c <"$1")" -le "$2" ]; then cat "$1"; return; fi
  head -c "$(($2 / HALVES))" "$1"
  printf '\n\n[... middle cut ...]\n\n'
  tail -c "$(($2 / HALVES))" "$1"
}

# the jobs this run should have, with the result of their group
jobs=("build ${BUILD_RESULT:-}")
for image in $IMAGES; do
  for arch in $ARCHES; do jobs+=("install-$(job_of "$image")-$arch ${INSTALL_RESULT:-}"); done
done
if [ "${SUITES_RESULT:-$SKIPPED}" != "$SKIPPED" ]; then
  for image in $SUITE_IMAGES; do
    for ((part = 1; part <= SUITE_PARTS; part++)); do jobs+=("suites-$(job_of "$image")-$SUITES_ARCH-$part $SUITES_RESULT"); done
  done
fi

passed=0 failed=0 failures=()
: >"$work/table"
for entry in "${jobs[@]}"; do
  job="${entry%% *}" group="${entry#* }" notes=""
  if dir="$(report_dir "$job")"; then
    result="$(cat "$dir/status" 2>/dev/null || echo fail)"
    [ ! -f "$dir/notes" ] || notes="$(clean "$dir/notes" | tr '\n|' ';/' | head -c "$NOTE_BYTES")"
  elif [ "$group" = "$SKIPPED" ]; then result="$SKIPPED"
  else result="no report"
  fi
  echo "| $job | $result | $notes |" >>"$work/table"
  case "$result" in
    pass) passed=$((passed + 1)) ;;
    "$SKIPPED") ;;
    *) failed=$((failed + 1)); [ "$result" = "no report" ] || failures+=("$job") ;;
  esac
done

share="$MIN_EXCERPT_BYTES"
if [ "${#failures[@]}" -gt 0 ]; then
  share=$(((MAX_BYTES - RESERVED_BYTES) / ${#failures[@]}))
  [ "$share" -ge "$MIN_EXCERPT_BYTES" ] || share="$MIN_EXCERPT_BYTES"
fi
{
  echo "Linux packages, commit ${COMMIT:0:$SHORT_SHA}: $passed passed, $failed failed."
  [ "${SUITES_RESULT:-$SKIPPED}" != "$SKIPPED" ] || echo "Suites not run (start by hand, or put [suites] in the commit message)."
  printf '\n| Job | Result | Notes |\n|---|---|---|\n'
  cat "$work/table"
  for job in ${failures[@]+"${failures[@]}"}; do
    dir="$(report_dir "$job")"
    if [ -s "$dir/excerpt" ]; then clean "$dir/excerpt" >"$work/excerpt"
    else tail -n "$LOG_LINES" "$dir/log" 2>/dev/null | clean >"$work/excerpt" || true; fi
    printf '\n### %s\n\n%s\n' "$job" "$FENCE"
    cut_middle "$work/excerpt" "$share"
    printf '\n%s\n' "$FENCE"
  done
} >"$work/full"
# iconv drops the halves of a character that a cut may leave.
cut_middle "$work/full" "$((MAX_BYTES - MIN_EXCERPT_BYTES))" | iconv -c -f UTF-8 -t UTF-8 >"$out" || true

[ -z "${GITHUB_STEP_SUMMARY:-}" ] || cat "$out" >>"$GITHUB_STEP_SUMMARY"
[ -n "${GH_TOKEN:-}" ] || { echo "report: no token, so no comment"; exit 0; }
number="$(gh pr list --repo "$GITHUB_REPOSITORY" --head "$BRANCH" --state open --json number --jq '.[0].number // empty')"
[ -n "$number" ] || { echo "report: no open pull request for $BRANCH; the job summary has the report"; exit 0; }
gh pr comment "$number" --repo "$GITHUB_REPOSITORY" --edit-last --create-if-none --body-file "$out"
