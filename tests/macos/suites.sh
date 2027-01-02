#!/usr/bin/env bash
# The suites that run on GitHub's Mac computers (.github/workflows/macos.yml), split into PARTS parts of about the same time.
# They are every suite and every hook's tests, but for those that count from Linux (bin/linux-suites.tsv) and those that only
# the computer of the release can run (bin/laptop-suites.tsv). bin/github-passes reads PARTS here, and the jobs' names and
# result lines.
# seconds.tsv beside this file holds the seconds of each from an earlier run; one that is not there counts as NEW_SECONDS.
# Usage: tests/macos/suites.sh list PART          prints the suites of the part
#        tests/macos/suites.sh run TOOLS PART     runs them with the tools of setup.sh, as on a Mac of a person
set -euo pipefail
# SUITE_JOBS is the cores of the computer: with more, the guards refuse calls as "the machine was too slow".
readonly PARTS=5 NEW_SECONDS=10 SUITE_JOBS=3 EXIT_USAGE=2
readonly SECONDS_FILE=tests/macos/seconds.tsv LINUX_LIST=bin/linux-suites.tsv LAPTOP_LIST=bin/laptop-suites.tsv
readonly SUITE_FIELD=2   # in a line of SECONDS_FILE
readonly PIPE_SIGNAL_BACK='$SIG{PIPE} = "DEFAULT"; exec @ARGV or die'
readonly SYSTEM_PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/../.."

# part_list PART: longest first, each to the part with the least time so far
part_list() {
  git ls-files 'tests/*.test.sh' 'kit/hooks/*/test.sh' |
    awk -F '\t' -v new="$NEW_SECONDS" -v suite="$SUITE_FIELD" -v linux="$LINUX_LIST" -v laptop="$LAPTOP_LIST" -v times="$SECONDS_FILE" '
      FILENAME == linux || FILENAME == laptop { if (!/^#/) left[$1] = 1; next }
      FILENAME == times { if (!/^#/) { split($0, row, FS); seconds[row[suite]] = row[1] } next }
      !($1 in left) { print (($1 in seconds) ? seconds[$1] : new) "\t" $1 }' "$LINUX_LIST" "$LAPTOP_LIST" "$SECONDS_FILE" - |
    LC_ALL=C sort -t "$(printf '\t')" -k1,1nr |
    awk -F '\t' -v parts="$PARTS" -v part="$1" '
      { best = 1; for (i = 1; i <= parts; i++) if (sum[i] + 0 < sum[best] + 0) best = i
        sum[best] += $1; if (best == part) print $NF }'
}

case "${1:-}" in
list) part_list "$2" ;;
run)
  tools="$2" part="$3"
  suites="$(part_list "$part")"
  # without a name tests/run.sh would run every suite
  [ -n "$suites" ] || { echo "part $part of $PARTS has no suite to run" >&2; exit 1; }
  # A person's Mac has none of these, and some tools behave in another way with them.
  for name in $(env | sed -nE 's/=.*//;/^(CI$|GITHUB_|RUNNER_|HOMEBREW_|ACTIONS_)/p'); do unset "$name"; done
  export PATH="$tools/bin:$SYSTEM_PATH" PYTHONUSERBASE="$tools/python" AGENT_KIT_TEST_NODE_MODULES="$tools/node_modules" AGENT_KIT_SUITE_JOBS="$SUITE_JOBS"
  echo "macOS $(sw_vers -productVersion), $(bash --version | head -n 1), $(python3 --version), $(perl -e 'print "perl $^V"'), $(git --version), $(jq --version), node $(node --version)"
  # GitHub starts its jobs with SIGPIPE ignored, which a shell cannot undo: a writer whose reader is gone would print an error
  # shellcheck disable=SC2086  # one word per suite
  perl -e "$PIPE_SIGNAL_BACK" bash tests/run.sh $suites
  ;;
*) echo "usage: tests/macos/suites.sh list PART | run TOOLS PART" >&2; exit "$EXIT_USAGE" ;;
esac
