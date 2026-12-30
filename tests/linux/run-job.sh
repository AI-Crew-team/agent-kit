#!/usr/bin/env bash
# Runs the work of one job of .github/workflows/linux.yml and leaves its report: name, status, log and notes.
# Usage: tests/linux/run-job.sh JOB REPORT_DIR COMMAND...
# The status says `fail` until the command has ended well, so a job that is stopped halfway reads as failed.
set -euo pipefail
job="$1" dir="$2"; shift; shift
mkdir -p "$dir"
echo "$job" >"$dir/name"
echo fail >"$dir/status"
: >"$dir/notes"
export AGENT_KIT_CI_REPORT="$dir"
"$@" 2>&1 | tee "$dir/log"
echo pass >"$dir/status"
